import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';

import '../api/parent_api.dart';
import '../l10n/l10n.dart';
import '../state/children.dart';
import '../state/payments.dart';
import '../state/query_cache.dart';
import '../util/dates.dart';
import '../widgets/common.dart';
import '../widgets/gate.dart';
import '../widgets/payment_lock.dart';
import '../widgets/query.dart';
import '../widgets/states.dart';
import '../widgets/theme.dart';
import 'attendance_screen.dart';
import 'dashboard.dart';
import 'gate_screen.dart';
import 'grades_screen.dart';
import 'homework_screen.dart';
import 'menu_screen.dart';
import 'more_screens.dart';
import 'tuition_screen.dart';
import '../widgets/charts.dart';

typedef Json = Map<String, dynamic>;

/// Tab indexes in [Shell].
const kTabGrades = 2;
const kTabMessages = 3;

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key, required this.onOpen});
  final ValueChanged<int> onOpen;

  @override
  Widget build(BuildContext context) {
    final children = context.watch<Children>();
    return RefreshIndicator(
      onRefresh: () async {
        // Every card loads again, keeping what it shows until the new answer
        // comes (emptying the cache instead left them as placeholders).
        final cache = context.read<QueryCache>();
        context.read<Payments>().refresh([for (final c in children.list) c.id]);
        await Future.wait([children.load(), cache.reloadAll()]);
      },
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        children: [
          PageTitle(Fmt(context.lang).dayLong(DateTime.now())),
          const SizedBox(height: 12),
          if (children.child case final c?) ChildSummary(key: ValueKey(c.id), child: c, onOpen: onOpen),
        ],
      ),
    );
  }
}

/// The selected child's day first: at school or not, what needs a look, the
/// day's grades. The week and the links to other pages come after.
class ChildSummary extends StatelessWidget {
  const ChildSummary({super.key, required this.child, required this.onOpen});
  final Child child;
  final ValueChanged<int> onOpen;

  @override
  Widget build(BuildContext context) {
    final api = context.read<ParentApi>();
    final day = today();
    final id = child.id;
    final now = DateTime.now();

    void push(Widget screen) => openPage(context, screen);

    // This week and last, in one request.
    final monday = WeekStats.mondayOf(now);
    return Query<Json>(
      cacheKey: 'attendance:$id:$day',
      load: () => api.attendance(id, {'date': day, 'limit': 5}),
      builder: (context, attendanceQ) => Query<Json>(
        cacheKey: 'grades:$id:dash:${iso(monday)}',
        load: () => api.grades(id, {
          'start_date': iso(monday.subtract(const Duration(days: 7))),
          'end_date': day,
          'limit': 200,
        }),
        builder: (context, gradesQ) {
          final attendance = (attendanceQ.data?['attendance'] as List?)?.cast<Json>().firstOrNull;
          final status = attendance?['status'] as String?;
          final rows = (gradesQ.data?['result'] as List?)?.cast<Json>();
          final stats = rows == null ? null : WeekStats.from(rows, monday);
          final latest = rows == null ? null : latestDay(rows);
          final away = status == 'absent' || status == 'excused';
          // Single lessons missed or late today. A whole day away is already
          // in the card above, so its lessons are not listed again.
          final watch = [
            if (!away && latest?.day == day)
              for (final r in latest!.rows)
                if (const ['absent', 'excused', 'late'].contains(r['attendance_status'])) r,
          ];
          void openSubject(Json r) =>
              push(GradesScreen(subjectId: asNum(r['subject_id'])?.toInt(), subjectName: '${r['subject'] ?? ''}'));

          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _TodayCard(child: child, attendanceQ: attendanceQ, status: status, reason: attendance?['reason']),
              if (watch.isNotEmpty) ...[
                const SizedBox(height: 12),
                _WatchCard(rows: watch, onTap: () => push(const AttendanceScreen())),
              ],
              // Payment after the day's attendance: this child's card, then
              // any brother or sister whose tuition is late.
              _TuitionCard(child: child),
              PaymentNotices(except: id, top: 12),
              _MenuCard(childId: id),
              _HomeworkCard(childId: id),
              const SizedBox(height: 20),
              if (gradesQ.loading)
                const LoadingState(padding: 0)
              else if (rows == null)
                ErrorState(error: gradesQ.error, onRetry: gradesQ.reload)
              else ...[
                if (latest != null) ...[
                  _Heading(
                    latest.day == day
                        ? context.t('home.todayGrades')
                        : context.t('home.lastGrades', {'day': Fmt(context.lang).day(latest.day)}),
                    onAll: () => onOpen(kTabGrades),
                  ),
                  PanelList(
                    children: [
                      for (final r in latest.rows)
                        _GradeLine(row: r, onTap: r['subject_id'] == null ? null : () => openSubject(r)),
                    ],
                  ),
                  const SizedBox(height: 20),
                ],
                WeekPanel(stats: stats!, onTap: () => onOpen(kTabGrades)),
                const SizedBox(height: 12),
                SubjectsPanel(
                  stats: stats,
                  onOpen: (subjectId, name) => push(GradesScreen(subjectId: subjectId, subjectName: name)),
                ),
              ],
              const SizedBox(height: 20),
              _Links(child: child, stats: stats, loading: gradesQ.loading, onOpen: onOpen, push: push),
            ],
          );
        },
      ),
    );
  }
}

/// The card Home opens with: did the child come, and where the day is.
class _TodayCard extends StatelessWidget {
  const _TodayCard({required this.child, required this.attendanceQ, required this.status, required this.reason});
  final Child child;
  final Snap<Json> attendanceQ;
  final String? status;
  final Object? reason;

  @override
  Widget build(BuildContext context) {
    final api = context.read<ParentApi>();
    final day = today();
    return Query<Json>(
      cacheKey: 'schedule:${child.id}:$day',
      load: () => api.schedule(child.id, day),
      builder: (context, scheduleQ) {
        final lessons = ((scheduleQ.data?['result'] as Map?)?['lessons'] as List?)?.cast<Json>();
        final progress = lessons == null ? null : dayProgress(lessons, DateFormat('HH:mm').format(DateTime.now()));
        final free = progress?.key == 'home.noLessons';

        return GateQuery(
          childId: child.id,
          builder: (context, days) => _card(context, progress, free, days.where((d) => d['date'] == day).firstOrNull),
        );
      },
    );
  }

  Widget _card(BuildContext context, ({String key, Map<String, Object?> values})? progress, bool free, Json? gate) {
    const soft = Color(0xFFE2D8FB);
    // The turnstile saw them go: "came" would be out of date.
    final gone = gate?['left_at'] != null && status != 'absent' && status != 'excused';
    final String headline;
    // "At school now" only when that's known: the turnstile says inside, or
    // there is no turnstile record and lessons aren't over yet.
    final here = gate?['inside'] == true || (gate == null && progress != null && progress.key != 'home.lessonsOver');
    if (gone) {
      headline = context.t('home.left', {'name': child.shortName});
    } else if (status == 'present' && here) {
      headline = context.t('home.atSchool', {'name': child.shortName});
    } else if (status != null) {
      const known = {'present', 'late', 'absent', 'excused'};
      headline = known.contains(status)
          ? context.t('home.came.$status', {'name': child.shortName})
          : context.t('attendance.status.$status');
    } else if (free) {
      headline = context.t('home.noLessons');
    } else if (attendanceQ.loading) {
      headline = '…';
    } else {
      // A failed request is not "not marked": say so.
      headline = context.t(attendanceQ.data == null ? 'home.statusFailed' : 'home.notMarkedYet');
    }
    final about = [child.className, child.teacherName].where((s) => s.isNotEmpty).join(' · ');

    // Tapping it opens every day's in and out.
    return Material(
      color: kHeroFill,
      borderRadius: BorderRadius.circular(20),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => openPage(context, const GateScreen()),
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                about.isEmpty ? context.t('children.notEnrolled') : about,
                style: const TextStyle(fontSize: 13, color: soft),
              ),
              const SizedBox(height: 6),
              Text(
                headline,
                style: const TextStyle(fontSize: 24, height: 1.2, fontWeight: FontWeight.w700, color: Colors.white),
              ),
              if (reason != null && '$reason'.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text('$reason', style: const TextStyle(fontSize: 14, color: soft)),
              ],
              if (gate != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Row(
                    children: [
                      Flexible(
                        child: Text(
                          gateLine(context, gate),
                          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: Colors.white),
                        ),
                      ),
                      const Icon(Icons.chevron_right, size: 18, color: Colors.white),
                    ],
                  ),
                ),
              if (progress != null && !(free && status == null)) ...[
                const SizedBox(height: 6),
                Text(
                  context.t(progress.key, progress.values),
                  style: const TextStyle(fontSize: 14, color: Colors.white),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Today's lessons the child missed or came late to.
class _WatchCard extends StatelessWidget {
  const _WatchCard({required this.rows, required this.onTap});
  final List<Json> rows;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final missed = rows.any((r) => r['attendance_status'] == 'absent');
    final colors = attendanceColors(context, missed ? 'absent' : 'late');
    return Material(
      color: colors.bg,
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                context.t('home.watch'),
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: colors.fg),
              ),
              for (final r in rows)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text('${r['subject'] ?? '—'}', style: const TextStyle(fontWeight: FontWeight.w600)),
                      ),
                      const SizedBox(width: 8),
                      AttendanceBadge(status: '${r['attendance_status']}', minutesLate: r['minutes_late']),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

/// What is still to be done, the nearest first; nothing when there is none.
class _HomeworkCard extends StatelessWidget {
  const _HomeworkCard({required this.childId});
  final int childId;

  @override
  Widget build(BuildContext context) => HomeworkQuery(
    childId: childId,
    builder: (context, q) {
      final rows = splitHomework((q.data?['result'] as List? ?? const []).cast<Json>(), today()).ahead;
      if (rows.isEmpty) return const SizedBox.shrink();
      void open() => openPage(context, const HomeworkScreen());
      return Padding(
        padding: const EdgeInsets.only(top: 20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Heading(context.t('homework.title'), onAll: open),
            PanelList(
              children: [
                for (final r in rows.take(3))
                  HomeworkRow(row: r, day: homeworkDayLabel(context, homeworkDay(r)), onTap: open),
              ],
            ),
          ],
        ),
      );
    },
  );
}

/// Today's meals; nothing when the chef hasn't published today.
/// This month's tuition. Paid: a green line. Unpaid before the school's
/// warning day (the middle of the month): a quiet reminder with the amount.
/// Unpaid after it: "Toʻlash kerak …" in red. Only once the school has
/// switched tuition on.
class _TuitionCard extends StatelessWidget {
  const _TuitionCard({required this.child});
  final Child child;

  @override
  Widget build(BuildContext context) {
    final status = context.watch<Payments>().of(child.id);
    if (status.locked) return const SizedBox.shrink();
    return Query<Json>(
      cacheKey: TuitionScreen.cacheKey(child.id),
      load: () => context.read<ParentApi>().invoices(child.id),
      builder: (context, q) {
        final data = q.data;
        final rows = (data?['result'] as List?)?.cast<Json>() ?? const [];
        if (data?['enabled'] != true) return const SizedBox.shrink();
        final now = DateTime.now();
        final month = TuitionMonth.of(rows, now);
        // The server says it's late (this month or an older one): red, with
        // everything owed and when the app closes.
        final late = status.warned && (status.owed ?? 0) > 0;
        if (month == null && !late) return const SizedBox.shrink();
        final f = Fmt(context.lang);
        final c = context.c;
        final stage = late ? TuitionStage.late : month!.stage(now, status.warningDay);
        final color = switch (stage) {
          TuitionStage.paid => scoreColor(context, 100),
          TuitionStage.reminder => scoreColor(context, 50),
          TuitionStage.late => scoreColor(context, 0),
        };
        final name = f.month(DateTime(now.year, now.month));
        final amount = money(context, late ? status.owed : month!.left);
        final (String title, String note) = switch (stage) {
          TuitionStage.paid => (context.t('home.tuitionPaid', {'month': name}), ''),
          TuitionStage.reminder => (
            context.t('home.tuitionDue', {'month': name, 'amount': amount}),
            context.t('home.tuitionDueBy', {'date': f.day(DateTime(now.year, now.month, status.warningDay))}),
          ),
          TuitionStage.late => (
            context.t('home.tuitionLate', {'amount': amount}),
            switch (status.daysLeft) {
              _ when !status.warned => name,
              null || <= 0 => context.t('payment.anyTime'),
              1 => context.t('payment.tomorrow', {'date': f.day(status.lockDate!)}),
              final days => context.t('payment.inDays', {'days': days, 'date': f.day(status.lockDate!)}),
            },
          ),
        };
        void open() => openPage(context, const TuitionScreen());
        return Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Material(
            color: stage == TuitionStage.paid ? c.surface : Color.alphaBlend(color.withValues(alpha: 0.12), c.surface),
            borderRadius: BorderRadius.circular(16),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: open,
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Row(
                  children: [
                    Icon(
                      switch (stage) {
                        TuitionStage.paid => Icons.check_circle_outline,
                        TuitionStage.reminder => Icons.schedule,
                        TuitionStage.late => Icons.error_outline,
                      },
                      color: color,
                      size: 22,
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            title,
                            style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                              color: stage == TuitionStage.reminder ? c.ink : color,
                            ),
                          ),
                          if (note.isNotEmpty) ...[
                            const SizedBox(height: 2),
                            Text(note, style: TextStyle(fontSize: 13, height: 1.35, color: c.muted)),
                          ],
                        ],
                      ),
                    ),
                    Icon(Icons.chevron_right, size: 20, color: c.muted),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// One row after the payment: "Bugungi menyu", today's dishes, and a tap
/// to the week's menu. Hidden while the school has no menu this week.
class _MenuCard extends StatelessWidget {
  const _MenuCard({required this.childId});
  final int childId;

  @override
  Widget build(BuildContext context) => MenuQuery(
    childId: childId,
    builder: (context, q) {
      final data = q.data;
      if (data == null || !hasMenu(data)) return const SizedBox.shrink();
      final c = context.c;
      final meals = mealsOf(data, today());
      final note = meals.isEmpty
          ? context.t('menu.noneToday')
          : [
              for (final (meal, m) in meals)
                if (dishesOf(m, context.lang) case final d when d.isNotEmpty)
                  '${context.t('menu.meal.$meal')}: ${d.join(', ')}',
            ].join(' · ');
      return Padding(
        padding: const EdgeInsets.only(top: 12),
        child: Material(
          color: c.surface,
          borderRadius: BorderRadius.circular(16),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => openPage(context, const MenuScreen()),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  Icon(Icons.restaurant_outlined, color: c.accent, size: 22),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          context.t('menu.today'),
                          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                        ),
                        if (note.isNotEmpty) ...[
                          const SizedBox(height: 2),
                          Text(
                            note,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 13, height: 1.35, color: c.muted),
                          ),
                        ],
                      ],
                    ),
                  ),
                  Icon(Icons.chevron_right, size: 20, color: c.muted),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}

class _Heading extends StatelessWidget {
  const _Heading(this.text, {this.onAll});
  final String text;
  final VoidCallback? onAll;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(left: 4, bottom: 4),
    child: Row(
      children: [
        Expanded(
          child: Text(text, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
        ),
        if (onAll != null) TextButton(onPressed: onAll, child: Text(context.t('home.all'))),
      ],
    ),
  );
}

/// A lesson of the day: subject, the teacher's comment, the score.
class _GradeLine extends StatelessWidget {
  const _GradeLine({required this.row, required this.onTap});
  final Json row;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final score = asNum(row['score']);
    final missed = row['is_made_up'] != true && isMissed(row['attendance_status'], score);
    final comment = '${row['comment'] ?? ''}'.trim();
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('${row['subject'] ?? '—'}', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500)),
                    if (comment.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(comment, style: TextStyle(fontSize: 13, color: context.c.muted)),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 12),
              if (missed) ...[AttendanceBadge(status: '${row['attendance_status']}'), const SizedBox(width: 10)],
              ScoreText(score: score, missed: missed),
            ],
          ),
        ),
      ),
    );
  }
}

/// The other pages, each with its one current number.
class _Links extends StatelessWidget {
  const _Links({
    required this.child,
    required this.stats,
    required this.loading,
    required this.onOpen,
    required this.push,
  });
  final Child child;
  final WeekStats? stats;
  final bool loading;
  final ValueChanged<int> onOpen;
  final void Function(Widget screen) push;

  @override
  Widget build(BuildContext context) {
    final api = context.read<ParentApi>();
    final id = child.id;
    final day = today();
    final now = DateTime.now();
    final f = Fmt(context.lang);
    String pending(Snap<Json> s) => s.loading ? '…' : '—';
    final attend = stats?.attendNow;

    return PanelList(
      children: [
        _LinkRow(
          icon: Icons.event_available_outlined,
          label: context.t('dash.attendance'),
          value: attend == null ? (loading ? '…' : '—') : '${attend.round()}%',
          hintWidget: attend == null || stats?.attendBefore == null
              ? null
              : DeltaText(now: attend, before: stats?.attendBefore, suffix: '%', level: context.t('dash.same')),
          onTap: () => push(const AttendanceScreen()),
        ),
        Query<Json>(
          cacheKey: 'ranking:$id:${day.substring(0, 7)}',
          load: () => api.ranking(id, iso(DateTime(now.year, now.month)), day),
          builder: (context, q) {
            final meta = q.data?['meta'] as Map?;
            final points = asNum(meta?['current_student_points']) ?? 0;
            final rank = meta?['current_student_rank'];
            return _LinkRow(
              icon: Icons.emoji_events_outlined,
              label: context.t('home.pointsMonth'),
              value: meta != null ? fmtNum(points) : pending(q),
              // With no points the whole class ties for 1st; say nothing.
              hint: rank != null && points > 0
                  ? context.t('home.rank', {'rank': rank, 'total': meta?['total_students']})
                  : null,
              onTap: () => push(const PointsScreen()),
            );
          },
        ),
        Query<Json>(
          // Same data as the Exams page, so opening it is instant.
          cacheKey: 'exams:$id',
          load: () => api.exams(id),
          builder: (context, q) {
            final exams = (q.data?['result'] as List? ?? const []).cast<Json>();
            // The newest exam period: its date and name.
            final latest = exams.isEmpty
                ? null
                : exams.reduce(
                    (a, b) => dayOf(a['exam_period_date']).compareTo(dayOf(b['exam_period_date'])) >= 0 ? a : b,
                  );
            final date = dayOf(latest?['exam_period_date']);
            return _LinkRow(
              icon: Icons.school_outlined,
              label: context.t('nav.exams'),
              value: latest == null ? pending(q) : (date.isEmpty ? '${exams.length}' : f.day(date)),
              hint: latest?['exam_period_name'] as String? ?? (q.data != null ? context.t('exams.empty') : null),
              onTap: () => push(const ExamsScreen()),
            );
          },
        ),
        Query<Json>(
          cacheKey: 'calendar:$id:next:$day',
          load: () => api.calendar(id, day, daysAhead(14)),
          builder: (context, q) {
            final event = (q.data?['result'] as List?)?.firstOrNull as Map?;
            return _LinkRow(
              icon: Icons.event_outlined,
              label: context.t('home.nextEvent'),
              value: event != null ? f.day(event['start_date'] as Object) : pending(q),
              hint: event?['title'] as String? ?? (q.data != null ? context.t('home.noEvents') : null),
              onTap: () => push(const CalendarScreen()),
            );
          },
        ),
      ],
    );
  }
}

class _LinkRow extends StatelessWidget {
  const _LinkRow({
    required this.icon,
    required this.label,
    required this.value,
    this.hint,
    this.hintWidget,
    required this.onTap,
  });
  final IconData icon;
  final String label, value;
  final String? hint;
  final Widget? hintWidget;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 10, 12),
          child: Row(
            children: [
              Icon(icon, size: 22, color: c.muted),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500)),
                    if (hintWidget != null)
                      hintWidget!
                    else if (hint != null)
                      Text(
                        hint!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 13, color: c.muted),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(value, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
              const SizedBox(width: 4),
              Icon(Icons.chevron_right, size: 20, color: c.muted),
            ],
          ),
        ),
      ),
    );
  }
}
