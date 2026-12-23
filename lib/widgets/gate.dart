import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../api/parent_api.dart';
import '../l10n/l10n.dart';
import '../screens/gate_screen.dart';
import '../util/dates.dart';
import 'common.dart';
import 'query.dart';
import 'theme.dart';

typedef Json = Map<String, dynamic>;

/// The turnstile's days of the last week, newest first; empty for a child
/// without a turnstile ID, or while the server doesn't have them.
class GateQuery extends StatelessWidget {
  const GateQuery({super.key, required this.childId, required this.builder});
  final int childId;
  final Widget Function(BuildContext context, List<Json> days) builder;
  @override
  Widget build(BuildContext context) => Query<Json>(
        cacheKey: 'gate:$childId:${today()}',
        load: () => context.read<ParentApi>().gate(childId, daysAgo(6), today()),
        builder: (context, q) => builder(context, (q.data?['result'] as List? ?? const []).cast<Json>()),
      );
}

/// "Keldi 08:21 · Ketdi 15:40"
String gateLine(BuildContext context, Json day) => [
      if (day['arrived_at'] != null) context.t('gate.arrived', {'time': day['arrived_at']}),
      if (day['left_at'] != null) context.t('gate.left', {'time': day['left_at']}),
    ].join(' · ');

/// The week's arrivals and departures; nothing when there are none.
class GatePanel extends StatelessWidget {
  const GatePanel({super.key, required this.childId});
  final int childId;
  @override
  Widget build(BuildContext context) => GateQuery(
        childId: childId,
        builder: (context, days) {
          if (days.isEmpty) return const SizedBox.shrink();
          final f = Fmt(context.lang);
          const figures = [FontFeature.tabularFigures()];
          Widget time(Object? value) => SizedBox(
                width: 64,
                child: Text('${value ?? '—'}',
                    textAlign: TextAlign.right,
                    style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, fontFeatures: figures)),
              );
          Widget head(String key) => SizedBox(
                width: 64,
                child: Text(context.t(key),
                    textAlign: TextAlign.right, style: TextStyle(fontSize: 12, color: context.c.muted)),
              );
          return Padding(
            padding: const EdgeInsets.only(top: 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SectionTitle(
                  context.t('gate.title'),
                  trailing: InkWell(
                    onTap: () => openPage(context, const GateScreen()),
                    child: Text(context.t('home.all'),
                        style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: context.c.accent)),
                  ),
                ),
                Panel(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                  child: Column(
                    children: [
                      Row(children: [const Spacer(), head('gate.in'), head('gate.out')]),
                      for (final d in days)
                        Padding(
                          padding: const EdgeInsets.only(top: 10),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  d['date'] == today() ? context.t('common.today') : f.dayLong(d['date'] as Object),
                                  style: const TextStyle(fontSize: 14),
                                ),
                              ),
                              time(d['arrived_at']),
                              time(d['left_at']),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      );
}
