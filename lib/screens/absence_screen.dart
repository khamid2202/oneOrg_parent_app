import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../api/api_client.dart';
import '../api/parent_api.dart';
import '../l10n/l10n.dart';
import '../state/children.dart';
import '../util/dates.dart';
import '../widgets/common.dart';
import '../widgets/query.dart';
import '../widgets/states.dart';
import '../widgets/theme.dart';

typedef Json = Map<String, dynamic>;

List<Json> _list(Object? v) => (v as List? ?? const []).cast<Json>();

/// The longest absence the server takes in one report.
const _maxDays = 30;

const _reasons = ['sick', 'family', 'travel', 'other'];

/// "14 dek" or "14 dek – 16 dek".
String absenceSpan(Fmt f, String from, String to) => from == to ? f.day(from) : '${f.day(from)} – ${f.day(to)}';

/// Telling the school the child won't come, and what was told before.
class AbsenceScreen extends StatefulWidget {
  const AbsenceScreen({super.key});
  @override
  State<AbsenceScreen> createState() => _AbsenceScreenState();
}

class _AbsenceScreenState extends State<AbsenceScreen> {
  late DateTimeRange _days;
  String? _reason;
  final _note = TextEditingController();
  bool _busy = false;
  String? _errorKey;

  @override
  void initState() {
    super.initState();
    _days = _firstDays();
  }

  @override
  void dispose() {
    _note.dispose();
    super.dispose();
  }

  static DateTime _day(int ahead) {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day + ahead);
  }

  /// Today in the morning, tomorrow once the school day is under way.
  static DateTimeRange _firstDays() {
    final day = _day(DateTime.now().hour < 10 ? 0 : 1);
    return DateTimeRange(start: day, end: day);
  }

  Future<void> _pickDays() async {
    final picked = await showDateRangePicker(
      context: context,
      firstDate: _day(0),
      lastDate: _day(60 + _maxDays),
      initialDateRange: _days.start.isBefore(_day(0)) ? null : _days,
    );
    if (picked == null || !mounted) return;
    setState(() {
      _days = picked;
      _errorKey = picked.duration.inDays >= _maxDays
          ? 'absence.tooLong'
          : picked.start.isAfter(_day(60))
              ? 'absence.tooFar'
              : null;
    });
  }

  Future<void> _send(int childId, Future<void> Function() reload) async {
    if (_reason == null) {
      setState(() => _errorKey = 'absence.pickReason');
      return;
    }
    if (_days.duration.inDays >= _maxDays || _days.start.isAfter(_day(60))) return;
    setState(() {
      _busy = true;
      _errorKey = null;
    });
    final messenger = ScaffoldMessenger.of(context);
    final sent = tr(_lang, 'absence.sent');
    try {
      final note = _note.text.trim();
      await context.read<ParentApi>().reportAbsence(childId, {
        'start_date': iso(_days.start),
        'end_date': iso(_days.end),
        'reason': _reason,
        if (note.isNotEmpty) 'note': note,
      });
      _note.clear();
      _reason = null;
      _days = _firstDays();
      messenger.showSnackBar(SnackBar(content: Text(sent)));
      await reload();
    } catch (e) {
      _errorKey = switch (statusOf(e)) {
        409 => 'absence.already',
        403 => 'absence.parentsOnly',
        _ => errorKey(e),
      };
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _cancel(int childId, Json row, Future<void> Function() reload) async {
    final api = context.read<ParentApi>();
    final messenger = ScaffoldMessenger.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        content: Text(d.t('absence.cancelConfirm')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: Text(d.t('common.back'))),
          TextButton(onPressed: () => Navigator.pop(d, true), child: Text(d.t('absence.cancel'))),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await api.cancelAbsence(childId, (row['id'] as num).toInt());
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(tr(_lang, errorKey(e)))));
    }
    await reload();
  }

  String _lang = 'uz';

  @override
  Widget build(BuildContext context) {
    _lang = context.lang;
    final child = context.watch<Children>().child!;
    final api = context.read<ParentApi>();
    final c = context.c;
    final f = Fmt(_lang);
    return SubPage(
      title: context.t('absence.title'),
      subtitle: child.shortName,
      child: Query<Json>(
        cacheKey: 'absences:${child.id}',
        load: () => api.absences(child.id),
        builder: (context, q) {
          if (isNotOnServer(q.error)) return ErrorState(error: q.error);
          final rows = _list(q.data?['result']);
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
            children: [
              Panel(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(context.t('absence.which', {'name': child.shortName}),
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
                    const SizedBox(height: 10),
                    OutlinedButton.icon(
                      onPressed: _busy ? null : _pickDays,
                      icon: const Icon(Icons.calendar_today_outlined, size: 18),
                      label: Text(_days.start == _days.end
                          ? f.dayLong(_days.start)
                          : absenceSpan(f, iso(_days.start), iso(_days.end))),
                    ),
                    const SizedBox(height: 16),
                    Text(context.t('absence.why'), style: TextStyle(fontSize: 13, color: c.muted)),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final r in _reasons)
                          ChoiceChip(
                            label: Text(context.t('absence.reason.$r')),
                            selected: _reason == r,
                            onSelected: _busy
                                ? null
                                : (_) => setState(() {
                                      _reason = r;
                                      if (_errorKey == 'absence.pickReason') _errorKey = null;
                                    }),
                          ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: _note,
                      enabled: !_busy,
                      minLines: 2,
                      maxLines: 4,
                      maxLength: 500,
                      textCapitalization: TextCapitalization.sentences,
                      decoration: InputDecoration(hintText: context.t('absence.note'), counterText: ''),
                    ),
                    if (_errorKey != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 12),
                        child: Text(context.t(_errorKey!), style: TextStyle(color: scoreColor(context, 0))),
                      ),
                    const SizedBox(height: 16),
                    FilledButton(
                      onPressed: _busy ? null : () => _send(child.id, q.reload),
                      child: _busy
                          ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                          : Text(context.t('absence.send')),
                    ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(top: 8, bottom: 20),
                child: Text(context.t('absence.hint'), style: TextStyle(fontSize: 12, color: c.muted)),
              ),
              if (q.data == null && q.error != null)
                ErrorState(error: q.error, onRetry: q.reload)
              else if (rows.isNotEmpty) ...[
                SectionTitle(context.t('absence.sentBefore')),
                PanelList(children: [
                  for (final r in rows)
                    _Report(
                      row: r,
                      // The server takes it back only while it isn't over.
                      onCancel: dayOf(r['end_date']).compareTo(today()) >= 0
                          ? () => _cancel(child.id, r, q.reload)
                          : null,
                    ),
                ]),
              ],
            ],
          );
        },
      ),
    );
  }
}

class _Report extends StatelessWidget {
  const _Report({required this.row, required this.onCancel});
  final Json row;
  final VoidCallback? onCancel;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final seen = row['seen_at'] != null;
    final note = '${row['note'] ?? ''}'.trim();
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 4, 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${absenceSpan(Fmt(context.lang), dayOf(row['start_date']), dayOf(row['end_date']))} · '
                  '${context.t('absence.reason.${row['reason']}')}',
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500),
                ),
                if (note.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: Text(note, style: TextStyle(fontSize: 13, color: c.muted)),
                  ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Icon(seen ? Icons.done_all : Icons.done, size: 16, color: seen ? scoreColor(context, 100) : c.muted),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(context.t(seen ? 'absence.seen' : 'absence.notSeen'),
                          style: TextStyle(fontSize: 12, color: c.muted)),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (onCancel != null)
            IconButton(
              tooltip: context.t('absence.cancel'),
              onPressed: onCancel,
              icon: Icon(Icons.close, size: 20, color: c.muted),
            ),
        ],
      ),
    );
  }
}
