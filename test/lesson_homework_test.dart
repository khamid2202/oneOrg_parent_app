import 'package:flutter_test/flutter_test.dart';
import 'package:oneorg_parents/screens/schedule_screen.dart';

void main() {
  const math = {'subject_id': 3, 'lesson_type': 'structured'};
  final homework = [
    {'subject_id': 3, 'date': '2026-12-18', 'due_date': '2026-12-21', 'title': '17-mashq'},
    {'subject_id': 3, 'date': '2026-12-16', 'due_date': '2026-12-18', 'title': '12-mashq'},
    {'subject_id': 5, 'date': '2026-12-18', 'due_date': '2026-12-19', 'title': 'Essay'},
  ];

  test('a lesson shows the homework set in that day\'s lesson', () {
    expect(lessonHomework('2026-12-18', math, homework), '17-mashq');
    expect(lessonHomework('2026-12-16', math, homework), '12-mashq');
  });

  test('not homework that is only due that day', () {
    expect(lessonHomework('2026-12-21', math, homework), isNull);
  });

  test('nothing for another subject, a break, or a day without homework', () {
    expect(lessonHomework('2026-12-19', math, homework), isNull);
    expect(lessonHomework('2026-12-18', {'subject_id': 9}, homework), isNull);
    expect(lessonHomework('2026-12-18', {'subject_id': 3, 'lesson_type': 'text'}, homework), isNull);
  });
}
