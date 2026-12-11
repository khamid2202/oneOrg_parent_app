import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oneorg_parents/state/query_cache.dart';
import 'package:oneorg_parents/widgets/query.dart';
import 'package:provider/provider.dart';

void main() {
  testWidgets('a tab reloads when shown again, and on refresh only while shown', (tester) async {
    final cache = QueryCache();
    final loads = [0, 0];
    late void Function(int) goTo;
    var tab = 0;
    await tester.pumpWidget(Provider.value(
      value: cache,
      child: MaterialApp(
        home: StatefulBuilder(builder: (context, setState) {
          goTo = (i) => setState(() => tab = i);
          return IndexedStack(
            index: tab,
            children: [
              for (var i = 0; i < 2; i++)
                TabShown(
                  shown: i == tab,
                  child: Query<int>(
                    cacheKey: 'q$i',
                    load: () async => ++loads[i],
                    builder: (_, s) => Text('tab$i: ${s.data}'),
                  ),
                ),
            ],
          );
        }),
      ),
    ));
    await tester.pumpAndSettle();
    expect(loads, [1, 1]);

    cache.refresh();
    await tester.pumpAndSettle();
    expect(loads, [2, 1]);
    expect(find.text('tab0: 2'), findsOneWidget);

    goTo(1);
    await tester.pumpAndSettle();
    expect(loads, [2, 2]);
    expect(find.text('tab1: 2'), findsOneWidget);

    goTo(0);
    await tester.pumpAndSettle();
    expect(loads, [3, 2]);

    // Gone from the screen: a late refresh must not reach it.
    await tester.pumpWidget(const SizedBox());
    cache.refresh();
    await tester.pumpAndSettle();
    expect(loads, [3, 2]);
  });
}
