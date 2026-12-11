import 'package:flutter_test/flutter_test.dart';
import 'package:oneorg_parents/screens/dashboard.dart';
import 'package:oneorg_parents/widgets/common.dart';

void main() {
  Map<String, dynamic> lesson(String subject, String from, String to, {String status = 'scheduled', String? type}) =>
      {'subject': subject, 'start_time': from, 'end_time': to, 'status': status, 'lesson_type': type};

  final day = [
    lesson('English', '09:25:00', '10:10:00'),
    lesson('Math', '08:30:00', '09:15:00'),
    lesson('Breakfast', '09:15:00', '09:25:00', type: 'text'),
    lesson('Art', '10:20:00', '11:05:00', status: 'cancelled'),
  ];

  test('the day line follows the clock and skips breaks and cancelled lessons', () {
    expect(dayProgress(day, '07:50').values, {'subject': 'Math', 'time': '08:30'});
    expect(dayProgress(day, '08:30').key, 'home.lessonNow');
    expect(dayProgress(day, '09:15').values, {'subject': 'English', 'time': '09:25'});
    expect(dayProgress(day, '10:10').key, 'home.lessonsOver');
    expect(dayProgress(day, '10:10').values, {'time': '10:10'});
    expect(dayProgress(const [], '10:00').key, 'home.noLessons');
    expect(dayProgress([day.last], '10:00').key, 'home.noLessons');
  });

  test('the newest day with lessons, whatever the order or date format', () {
    expect(latestDay(const []), isNull);
    final d = latestDay([
      {'date': '2026-12-10', 'score': 1},
      {'date': '2026-12-10T19:00:00.000Z', 'score': 2}, // 11 December at school
      {'date': '2026-12-11', 'score': 3},
    ])!;
    expect(d.day, '2026-12-11');
    expect(d.rows.map((r) => r['score']), [2, 3]);
  });

  test('only a 0 from a missed lesson counts as missed', () {
    expect(isMissed('absent', 0), isTrue);
    expect(isMissed('excused', null), isTrue);
    expect(isMissed('absent', 70), isFalse);
    expect(isMissed('present', 0), isFalse);
    expect(isMissed(null, 0), isFalse);
  });
}
