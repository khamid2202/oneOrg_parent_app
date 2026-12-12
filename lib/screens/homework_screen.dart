import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api/parent_api.dart';
import '../l10n/l10n.dart';
import '../state/children.dart';
import '../util/dates.dart';
import '../widgets/common.dart';
import '../widgets/query.dart';
import '../widgets/theme.dart';

typedef Json = Map<String, dynamic>;

List<Json> _list(Object? v) => (v as List? ?? const []).cast<Json>();

/// The day the homework is for: its due date, else the lesson it was set in.
String homeworkDay(Json hw) {
  final due = dayOf(hw['due_date']);
  return due.isEmpty ? dayOf(hw['date']) : due;
}

/// Still to do: the nearest first. The rest is past, the newest first.
({List<Json> ahead, List<Json> past}) splitHomework(List<Json> rows, String today) {
  final ahead = [for (final r in rows) if (homeworkDay(r).compareTo(today) >= 0) r]
    ..sort((a, b) => homeworkDay(a).compareTo(homeworkDay(b)));
  final past = [for (final r in rows) if (homeworkDay(r).compareTo(today) < 0) r]
    ..sort((a, b) => homeworkDay(b).compareTo(homeworkDay(a)));
  return (ahead: ahead, past: past);
}

/// One request for Home and the page, so opening the page is instant.
class HomeworkQuery extends StatelessWidget {
  const HomeworkQuery({super.key, required this.childId, required this.builder});
  final int childId;
  final Widget Function(BuildContext context, Snap<Json> q) builder;
  @override
  Widget build(BuildContext context) => Query<Json>(
        cacheKey: 'homework:$childId:${today()}',
        load: () => context.read<ParentApi>().homework(childId, daysAgo(30), daysAhead(30)),
        builder: builder,
      );
}

class HomeworkScreen extends StatelessWidget {
  const HomeworkScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final child = context.watch<Children>().child!;
    return SubPage(
      title: context.t('homework.title'),
      subtitle: child.shortName,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
        children: [
          QueryView<Json>(
            cacheKey: 'homework:${child.id}:${today()}',
            load: () => context.read<ParentApi>().homework(child.id, daysAgo(30), daysAhead(30)),
            isEmpty: (d) => _list(d['result']).isEmpty,
            emptyText: context.t('homework.empty'),
            builder: (context, data, _) {
              final (:ahead, :past) = splitHomework(_list(data['result']), today());
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (ahead.isEmpty)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 20),
                      child: Text(context.t('homework.none'), style: TextStyle(color: context.c.muted)),
                    ),
                  for (final (day, rows) in _byDay(ahead)) ..._section(context, day, rows),
                  if (past.isNotEmpty) ...[
                    Padding(
                      padding: const EdgeInsets.only(top: 4, bottom: 12),
                      child: Text(context.t('homework.past'),
                          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                    ),
                    for (final (day, rows) in _byDay(past)) ..._section(context, day, rows),
                  ],
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  static List<(String, List<Json>)> _byDay(List<Json> rows) {
    final days = <String, List<Json>>{};
    for (final r in rows) {
      days.putIfAbsent(homeworkDay(r), () => []).add(r);
    }
    return [for (final e in days.entries) (e.key, e.value)];
  }

  static List<Widget> _section(BuildContext context, String day, List<Json> rows) => [
        SectionTitle(homeworkDayLabel(context, day)),
        PanelList(children: [for (final r in rows) HomeworkRow(row: r)]),
        const SizedBox(height: 16),
      ];
}

/// "Bugun", "Ertaga", or the date.
String homeworkDayLabel(BuildContext context, String day) {
  if (day == today()) return context.t('common.today');
  if (day == daysAhead(1)) return context.t('common.tomorrow');
  return Fmt(context.lang).dayLong(day);
}

class HomeworkRow extends StatelessWidget {
  const HomeworkRow({super.key, required this.row, this.day, this.onTap});
  final Json row;

  /// The day, where it isn't in a heading above.
  final String? day;

  /// Short form (Home): one line of text and no files.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final short = onTap != null;
    final description = '${row['description'] ?? ''}'.trim();
    final files = _list(row['attachments']);
    final teacher = '${row['teacher'] ?? ''}';
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text('${row['subject'] ?? '—'}',
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: c.accentInk)),
                  ),
                  if (day != null) Text(day!, style: TextStyle(fontSize: 13, color: c.muted)),
                ],
              ),
              const SizedBox(height: 2),
              Text(
                '${row['title'] ?? ''}',
                maxLines: short ? 1 : null,
                overflow: short ? TextOverflow.ellipsis : null,
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500),
              ),
              if (!short && description.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(description, style: const TextStyle(fontSize: 14, height: 1.4)),
                ),
              if (!short)
                for (final file in files) _FileLink(file: file),
              if (!short && teacher.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    context.t('homework.setOn', {'teacher': teacher, 'day': Fmt(context.lang).day(dayOf(row['date']))}),
                    style: TextStyle(fontSize: 12, color: c.muted),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _FileLink extends StatelessWidget {
  const _FileLink({required this.file});
  final Json file;
  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final uri = Uri.tryParse('${file['url'] ?? ''}');
    // Only web addresses: the link was typed by someone.
    if (uri == null || !(uri.isScheme('https') || uri.isScheme('http'))) return const SizedBox.shrink();
    final failed = context.t('homework.fileFailed');
    return InkWell(
      onTap: () async {
        final messenger = ScaffoldMessenger.of(context);
        final ok = await launchUrl(uri, mode: LaunchMode.externalApplication).catchError((_) => false);
        if (!ok) messenger.showSnackBar(SnackBar(content: Text(failed)));
      },
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            Icon(Icons.attach_file, size: 18, color: c.accent),
            const SizedBox(width: 6),
            Expanded(
              child: Text('${file['name'] ?? uri.host}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: c.accentInk)),
            ),
          ],
        ),
      ),
    );
  }
}
