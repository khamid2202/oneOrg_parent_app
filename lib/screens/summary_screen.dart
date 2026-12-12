import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../api/parent_api.dart';
import '../l10n/l10n.dart';
import '../state/children.dart';
import '../util/dates.dart';
import '../widgets/charts.dart';
import '../widgets/common.dart';
import '../widgets/query.dart';
import '../widgets/theme.dart';

typedef Json = Map<String, dynamic>;

/// A week of the child in numbers, what the Saturday push is about.
class SummaryScreen extends StatefulWidget {
  const SummaryScreen({super.key, this.day});

  /// Any day of the week to open with; this week when null.
  final DateTime? day;
  @override
  State<SummaryScreen> createState() => _SummaryScreenState();
}

class _SummaryScreenState extends State<SummaryScreen> {
  late DateTime _monday = mondayOf(widget.day ?? DateTime.now());

  void _move(int weeks) =>
      setState(() => _monday = DateTime(_monday.year, _monday.month, _monday.day + 7 * weeks));

  @override
  Widget build(BuildContext context) {
    final child = context.watch<Children>().child!;
    final api = context.read<ParentApi>();
    final f = Fmt(context.lang);
    final thisWeek = iso(_monday) == iso(mondayOf(DateTime.now()));
    final sunday = DateTime(_monday.year, _monday.month, _monday.day + 6);
    final from = iso(_monday), to = thisWeek ? today() : iso(sunday);

    return SubPage(
      title: context.t('summary.title'),
      subtitle: child.shortName,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '${f.day(_monday)} – ${f.day(sunday)}',
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
                ),
              ),
              IconButton(
                tooltip: context.t('common.previous'),
                onPressed: () => _move(-1),
                icon: const Icon(Icons.chevron_left),
              ),
              IconButton(
                tooltip: context.t('common.next'),
                onPressed: thisWeek ? null : () => _move(1),
                icon: const Icon(Icons.chevron_right),
              ),
            ],
          ),
          const SizedBox(height: 8),
          QueryView<Json>(
            cacheKey: 'summary:${child.id}:$from:$to',
            load: () => api.summary(child.id, from, to),
            builder: (context, data, _) => _Numbers(data: (data['result'] as Map).cast<String, dynamic>()),
          ),
        ],
      ),
    );
  }
}

class _Numbers extends StatelessWidget {
  const _Numbers({required this.data});
  final Json data;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final average = asNum(data['average_score']);
    final before = asNum(data['previous_average']);
    final attendance = data['attendance'] as Map? ?? const {};
    final behavior = data['behavior'] as Map? ?? const {};
    final points = asNum(data['points']) ?? 0;
    final good = asNum(behavior['positive']) ?? 0, bad = asNum(behavior['negative']) ?? 0;

    Widget row(IconData icon, String label, Widget value) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            children: [
              Icon(icon, size: 22, color: c.muted),
              const SizedBox(width: 14),
              Expanded(child: Text(label, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500))),
              const SizedBox(width: 8),
              value,
            ],
          ),
        );
    Text number(String text, {Color? color}) =>
        Text(text, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: color));
    Widget subject(Map s) => Expanded(
          child: Text(
            '${s['subject']} · ${fmtNum(asNum(s['average'])?.round())}',
            textAlign: TextAlign.right,
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: scoreColor(context, asNum(s['average']))),
          ),
        );
    final days = [
      for (final s in ['present', 'late', 'absent', 'excused'])
        if ((asNum(attendance[s]) ?? 0) > 0)
          Badge2(
            text: '${context.t('attendance.status.$s')}: ${attendance[s]}',
            bg: attendanceColors(context, s).bg,
            fg: attendanceColors(context, s).fg,
          ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Panel(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(context.t('grades.average'), style: TextStyle(fontSize: 13, color: c.muted)),
              const SizedBox(height: 2),
              if (average == null)
                Text(context.t('summary.noGrades'), style: const TextStyle(fontSize: 16))
              else
                Wrap(
                  spacing: 10,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text.rich(TextSpan(children: [
                      TextSpan(
                        text: '${average.round()}',
                        style: TextStyle(
                            fontSize: 34, fontWeight: FontWeight.w700, color: scoreColor(context, average)),
                      ),
                      TextSpan(text: ' / 100', style: TextStyle(fontSize: 16, color: c.muted)),
                    ])),
                    if (before != null)
                      DeltaText(now: average.toDouble(), before: before.toDouble(), level: context.t('dash.same')),
                  ],
                ),
              Text(context.t('grades.lessons', {'count': data['lessons'] ?? 0}),
                  style: TextStyle(fontSize: 13, color: c.muted)),
            ],
          ),
        ),
        const SizedBox(height: 16),
        SectionTitle(context.t('summary.days')),
        Panel(
          padding: const EdgeInsets.all(16),
          child: days.isEmpty
              ? Text(context.t('summary.noDays'), style: TextStyle(color: c.muted))
              : Wrap(spacing: 8, runSpacing: 8, children: days),
        ),
        const SizedBox(height: 16),
        PanelList(
          children: [
            if (data['best_subject'] case final Map s)
              row(Icons.trending_up, context.t('summary.best'), subject(s)),
            if (data['weakest_subject'] case final Map s)
              row(Icons.trending_down, context.t('summary.weakest'), subject(s)),
            row(Icons.emoji_events_outlined, context.t('nav.points'),
                number(points > 0 ? '+${fmtNum(points)}' : fmtNum(points), color: points < 0 ? scoreColor(context, 0) : null)),
            row(Icons.sentiment_satisfied_alt_outlined, context.t('summary.behavior'),
                number(good + bad == 0 ? '—' : '+${fmtNum(good)}  −${fmtNum(bad)}')),
            row(Icons.menu_book_outlined, context.t('homework.title'), number('${data['homework'] ?? 0}')),
          ],
        ),
      ],
    );
  }
}
