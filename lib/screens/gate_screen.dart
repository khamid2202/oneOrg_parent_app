import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../api/parent_api.dart';
import '../l10n/l10n.dart';
import '../state/children.dart';
import '../util/dates.dart';
import '../widgets/common.dart';
import '../widgets/query.dart';
import '../widgets/theme.dart';

typedef Json = Map<String, dynamic>;

/// Every time the child came in through the school's gate and went out, a
/// month at a time, newest day first.
class GateScreen extends StatefulWidget {
  const GateScreen({super.key});

  static String cacheKey(int childId, DateTime month) => 'gate-month:$childId:${iso(month).substring(0, 7)}';

  @override
  State<GateScreen> createState() => _GateScreenState();
}

class _GateScreenState extends State<GateScreen> {
  final _thisMonth = DateTime(DateTime.now().year, DateTime.now().month);
  late DateTime _month = _thisMonth;

  @override
  Widget build(BuildContext context) {
    final child = context.watch<Children>().child!;
    final api = context.read<ParentApi>();
    final from = iso(_month);
    final end = iso(DateTime(_month.year, _month.month + 1, 0));
    final to = end.compareTo(today()) > 0 ? today() : end;
    return SubPage(
      title: context.t('gate.title'),
      subtitle: child.shortName,
      child: ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          MonthNav(month: _month, max: _thisMonth, onChange: (m) => setState(() => _month = m)),
          const SizedBox(height: 8),
          QueryView<Json>(
            cacheKey: GateScreen.cacheKey(child.id, _month),
            load: () => api.gate(child.id, from, to),
            isEmpty: (d) => _days(d).isEmpty,
            emptyText: context.t('gate.empty'),
            builder: (context, data, _) => PanelList(children: [for (final d in _days(data)) GateDayRow(day: d)]),
          ),
        ],
      ),
    );
  }

  static List<Json> _days(Json data) => (data['result'] as List? ?? const []).cast<Json>();
}

/// One day: its date, the first in and last out, and every pass between.
class GateDayRow extends StatelessWidget {
  const GateDayRow({super.key, required this.day});
  final Json day;

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final date = '${day['date']}';
    final passes = (day['passes'] as List? ?? const []).cast<Json>();
    final inside = day['inside'] == true && date == today();
    const figures = [FontFeature.tabularFigures()];
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  date == today() ? context.t('common.today') : Fmt(context.lang).dayLong(date),
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                ),
              ),
              if (inside)
                Text(context.t('gate.inside'), style: TextStyle(fontSize: 13, color: scoreColor(context, 100))),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 14,
            runSpacing: 6,
            children: [
              for (final p in passes)
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      p['door'] == 'entrance' ? Icons.login : Icons.logout,
                      size: 18,
                      color: p['door'] == 'entrance' ? scoreColor(context, 100) : c.muted,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      context.t(p['door'] == 'entrance' ? 'gate.in' : 'gate.out'),
                      style: TextStyle(fontSize: 13, color: c.muted),
                    ),
                    const SizedBox(width: 4),
                    Text(
                      '${p['time']}',
                      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, fontFeatures: figures),
                    ),
                  ],
                ),
            ],
          ),
        ],
      ),
    );
  }
}
