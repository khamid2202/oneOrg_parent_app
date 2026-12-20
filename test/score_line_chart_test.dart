import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:oneorg_parents/api/storage.dart';
import 'package:oneorg_parents/state/settings.dart';
import 'package:oneorg_parents/widgets/charts.dart';
import 'package:oneorg_parents/widgets/theme.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('tapping the line picks the nearest day', (tester) async {
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    final storage = (await tester.runAsync(Storage.open))!;
    await tester.pumpWidget(
      ChangeNotifierProvider(
        create: (_) => Settings(storage),
        child: MaterialApp(
          theme: buildTheme(Brightness.dark),
          home: Scaffold(
            body: ListView(
              children: [
                ScoreLineChart(
                  points: [(DateTime(2026, 12, 1), 40), (DateTime(2026, 12, 10), 90)],
                  start: DateTime(2026, 12, 1),
                  end: DateTime(2026, 12, 10),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    final box = tester.getRect(find.byType(ScoreLineChart));
    await tester.tapAt(Offset(box.right - 12, box.center.dy));
    await tester.pump();
    final paint = tester.widget<CustomPaint>(
      find.descendant(of: find.byType(ScoreLineChart), matching: find.byType(CustomPaint)),
    );
    expect((paint.painter as dynamic).selected, 1);
  });

  test('the smooth curve stays between its points', () {
    final path = smoothPath(const [Offset(0, 100), Offset(10, 20), Offset(20, 80), Offset(30, 80), Offset(40, 0)]);
    final b = path.getBounds();
    expect(b.top, greaterThanOrEqualTo(-0.01));
    expect(b.bottom, lessThanOrEqualTo(100.01));
  });

  test('the line is each day averaged with the days either side', () {
    expect(threeDayAverage([60, 90, 30, 60]), [75, 60, 60, 45]);
    expect(threeDayAverage([50]), [50]);
  });
}
