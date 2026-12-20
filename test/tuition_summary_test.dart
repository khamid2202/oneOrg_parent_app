import 'package:flutter_test/flutter_test.dart';
import 'package:oneorg_parents/screens/tuition_screen.dart';

Map<String, dynamic> invoice(int year, int month, num left) => {'year': year, 'month': month, 'left': left};

void main() {
  test('only this month counts, every fee billed for it', () {
    final month = TuitionMonth.of([
      invoice(2027, 1, 2500000),
      invoice(2026, 12, 1250000),
      invoice(2026, 12, 200000),
      invoice(2026, 11, 500000),
    ], DateTime(2026, 12, 3))!;
    expect(month.month, DateTime(2026, 12));
    expect(month.left, 1450000);
  });

  test('nothing billed for this month: no card', () {
    expect(TuitionMonth.of([invoice(2026, 11, 500000)], DateTime(2026, 12, 3)), isNull);
  });

  test('a reminder before the warning day, late from it, paid when nothing is left', () {
    final unpaid = TuitionMonth(month: DateTime(2026, 12), left: 1000);
    expect(unpaid.stage(DateTime(2026, 12, 14), 15), TuitionStage.reminder);
    expect(unpaid.stage(DateTime(2026, 12, 15), 15), TuitionStage.late);
    expect(unpaid.stage(DateTime(2026, 12, 28), 15), TuitionStage.late);
    expect(TuitionMonth(month: DateTime(2026, 12), left: 0).stage(DateTime(2026, 12, 28), 15), TuitionStage.paid);
  });
}
