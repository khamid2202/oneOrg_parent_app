import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../util/dates.dart';

/// Sample data for working on screens without the API
/// (`--dart-define=MOCK=true`). Shapes follow oneorg-backend/docs/parent/*.md.
/// Any login works. Ported from the web app's src/api/mock.js.
class MockAdapter implements HttpClientAdapter {
  /// `ok`, `warned` or `locked` per child.
  static final paymentStates = {100: 'warned'};

  /// When today's turnstile saw the children leave; still inside if null.
  static String? leftToday;

  /// Good news only, in Uzbek, for store screenshots: every lesson attended,
  /// high grades, no lesson changes, points only earned, tuition paid.
  static bool showcase = false;

  static const _openWhenLocked = [
    '/parent/auth/', '/parent/persons/accessible', '/parent/payment-status', '/parent/invoices', //
    '/parent/absences', '/parent/chat/', '/parent/notifications/device-token',
  ];

  @override
  Future<ResponseBody> fetch(RequestOptions options, Stream<Uint8List>? requestStream, Future<void>? cancelFuture) async {
    await Future<void>.delayed(const Duration(milliseconds: 250));
    final photo = RegExp(r'/parent/chat/photos/(\d+)').firstMatch(options.path);
    if (photo != null) return ResponseBody.fromBytes(_photoBytes, 200);
    final form = options.data;
    if (form is FormData) options.data = {for (final f in form.fields) f.key: f.value, 'photo': true};
    final body = options.data is Map ? (options.data as Map).cast<String, dynamic>() : <String, dynamic>{};
    final child = int.tryParse('${options.queryParameters['person_id'] ?? ''}');
    if (paymentStates[child] == 'locked' && !_openWhenLocked.any(options.path.startsWith)) {
      return ResponseBody.fromString(
        jsonEncode({'ok': false, 'code': 'PAYMENT_LOCKED', 'message': 'Locked'}),
        403,
        headers: {
          Headers.contentTypeHeader: [Headers.jsonContentType],
        },
      );
    }
    final data = _route(options.method.toLowerCase(), options.path, options.queryParameters, body);
    return ResponseBody.fromString(
      jsonEncode(data ?? {'message': 'No mock for ${options.method} ${options.path}'}),
      data == null ? 404 : 200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

String _d(int offset) => daysAhead(offset);
int _weekday(String date) => DateTime.parse(date).weekday % 7; // Sunday = 0, like JS

List<(int, String, String)> get _subjects => MockAdapter.showcase ? _showcaseSubjects : _sampleSubjects;

const _showcaseSubjects = [
  (1, 'Matematika', 'Malika Karimova'),
  (2, 'Fizika', 'Rustam Karimov'),
  (3, 'Ingliz tili', 'Gulnora Tosheva'),
  (4, 'Tarix', 'Dilnoza Yusupova'),
  (5, 'Biologiya', 'Aziz Rahimov'),
  (6, 'Adabiyot', 'Nodira Saidova'),
];

const _sampleSubjects = [
  (1, 'Mathematics', 'Jane Doe'),
  (2, 'Physics', 'Rustam Karimov'),
  (3, 'English', 'Emily Stone'),
  (4, 'History', 'Dilnoza Yusupova'),
  (5, 'Biology', 'Aziz Rahimov'),
  (6, 'Literature', 'Nodira Saidova'),
];
const _times = ['08:30', '09:25', '10:20', '11:25', '12:20', '13:40'];

List<Map<String, dynamic>> get _persons => [
  {
    'id': 100,
    'la_id': 'DIS260001',
    'full_name': 'Valiyev Ali Olimovich',
    'picture': null,
    'groups': [
      {'student_id': 77, 'id': 14, 'join_date': '2026-09-01', 'leave_date': null, 'status': 'studying',
        'name': MockAdapter.showcase ? '7-A sinf' : 'Grade 7 - A', 'class_pair_compact': '7A',
        'teacher_name': MockAdapter.showcase ? 'Malika Karimova' : 'Jane Doe'},
    ],
  },
  {
    'id': 101,
    'la_id': 'DIS260002',
    'full_name': 'Valiyeva Madina Olimovna',
    'picture': null,
    'groups': [
      {'student_id': 91, 'id': 5, 'join_date': '2026-09-01', 'leave_date': null, 'status': 'studying',
        'name': MockAdapter.showcase ? '3-B sinf' : 'Grade 3 - B', 'class_pair_compact': '3B', 'teacher_name': 'Nodira Saidova'},
    ],
  },
];

List<Map<String, dynamic>> _lessons(int personId, String date) {
  final day = _weekday(date);
  if (day == 0) return [];
  final count = personId == 101 ? 4 : 6;
  return [
    for (var i = 0; i < count; i++)
      () {
        final s = _subjects[(i + day + personId) % _subjects.length];
        final parts = _times[i].split(':').map(int.parse).toList();
        final endMin = parts[0] * 60 + parts[1] + 45;
        final end = '${(endMin ~/ 60).toString().padLeft(2, '0')}:${(endMin % 60).toString().padLeft(2, '0')}';
        final lesson = <String, dynamic>{
          'id': day * 10 + i, 'lesson_type': 'structured', 'text': null, 'room': '${201 + i}',
          'start_time': '${_times[i]}:00', 'end_time': '$end:00',
          'subject_id': s.$1, 'subject': s.$2, 'teacher': s.$3, 'status': 'scheduled', 'substitution': null,
        };
        if (MockAdapter.showcase) return lesson;
        if (personId == 100 && i == 2 && date == _d(0)) {
          lesson['status'] = 'substituted';
          lesson['substitution'] = {'type': 'cover', 'substitute_teacher': 'Aziz Rahimov', 'note': null};
        }
        if (personId == 100 && i == 5 && date == _d(0)) {
          lesson['status'] = 'cancelled';
          lesson['substitution'] = {'type': 'cancel', 'substitute_teacher': null, 'note': 'Teacher is at a seminar'};
        }
        return lesson;
      }(),
  ];
}

bool _inRange(String date, Map<String, dynamic> q) =>
    (q['start_date'] == null || date.compareTo('${q['start_date']}') >= 0) &&
    (q['end_date'] == null || date.compareTo('${q['end_date']}') <= 0);

int _limit(Map<String, dynamic> q, int fallback) => int.tryParse('${q['limit'] ?? ''}') ?? fallback;

Map<String, dynamic> _attendance(int personId, Map<String, dynamic> q) {
  final rows = <Map<String, dynamic>>[];
  for (var offset = 0; offset > -70; offset--) {
    final date = _d(offset);
    if (_weekday(date) == 0) continue;
    var status = 'present';
    String? reason;
    final n = MockAdapter.showcase ? 0 : (-offset + personId) % 17;
    if (n == 5) (status, reason) = ('late', 'Came after first period');
    if (n == 11) status = 'absent';
    if (n == 14) (status, reason) = ('excused', "Doctor's appointment");
    rows.add({'id': 4000 - offset + personId, 'person_id': personId, 'status': status, 'reason': reason, 'date': date});
  }
  final filtered = rows.where((r) => (q['date'] == null || r['date'] == q['date']) && _inRange(r['date'], q)).toList();
  return {'ok': true, 'meta': {'total': filtered.length}, 'attendance': filtered.take(_limit(q, 20)).toList()};
}

Map<String, dynamic> _grades(int personId, Map<String, dynamic> q) {
  final rows = <Map<String, dynamic>>[];
  for (var offset = 0; offset > -90; offset--) {
    final date = _d(offset);
    final ls = _lessons(personId, date).take(3).toList();
    for (var i = 0; i < ls.length; i++) {
      final seed = (-offset * 7 + i * 13 + personId) % 23;
      // Grading v2: late deducts, five categories 20/10/30/20/20.
      final good = MockAdapter.showcase;
      final parts = good
          ? <int?>[0, 20, 10, 24 + seed % 7, 16 + seed % 5, 15 + seed % 6]
          : <int?>[0, seed % 4 == 0 ? 10 : 20, seed % 6 != 0 ? 10 : 5, 15 + seed % 16, 8 + seed % 13, seed % 5 != 0 ? 15 : null];
      final low = !good && seed == 9;
      final status = good ? 'present' : switch (seed) { 4 || 15 => 'late', 11 => 'absent', 19 => 'excused', _ => 'present' };
      final away = status == 'absent' || status == 'excused';
      // Lessons over two weeks old were graded before v2: attendance is a
      // category of 20 (16 when late), homework one number out of 20.
      final v1 = offset < -14;
      final late = v1 ? (away ? 0 : status == 'late' ? 16 : 20) : (status == 'late' ? -4 : 0);
      if (v1) {
        parts[2] = null;
        parts[3] = parts[3]! * 2 ~/ 3;
      }
      final total = away ? 0 : low ? 30 : (parts.fold<int>(late, (s, v) => s + (v ?? 0))).clamp(0, 100);
      final madeUp = low && offset < -3;
      rows.add({
        'lesson_instance_id': 50000 - offset * 10 + i, 'date': date, 'subject_id': ls[i]['subject_id'],
        'start_time': ls[i]['start_time'],
        'subject': ls[i]['subject'], 'attendance_status': status,
        'minutes_late': status == 'late' ? 4 + seed % 12 : null,
        'attendance_score': late, 'grading_version': v1 ? 1 : 2,
        'materials_score': parts[1], 'homework_done_score': parts[2], 'homework_score': parts[3],
        'activity_score': parts[4], 'notes_score': parts[5], 'total': total, 'makeup_score': madeUp ? 72 : null,
        'makeup_at': madeUp ? '${_d(offset + 3)}T10:00:00.000Z' : null, 'is_made_up': madeUp,
        'score': madeUp ? 72 : total, 'comment': low ? 'Did not bring homework, was distracted.' : null,
      });
    }
  }
  final subject = int.tryParse('${q['subject_id'] ?? ''}');
  final filtered = rows.where((r) => _inRange(r['date'], q) && (subject == null || r['subject_id'] == subject)).toList();
  double avg(String key) =>
      filtered.fold<num>(0, (s, r) => s + ((r[key] as num?) ?? 0)) / (filtered.isEmpty ? 1 : filtered.length);
  // Category averages count v2 lessons only, null when there are none (as the API does).
  final v2 = filtered.where((r) => r['grading_version'] == 2).toList();
  double? catAvg(String key) =>
      v2.isEmpty ? null : v2.fold<num>(0, (s, r) => s + ((r[key] as num?) ?? 0)) / v2.length;
  return {
    'ok': true,
    'meta': {
      'total': filtered.length,
      'summary': {
        'lessons': filtered.length, 'average_score': avg('score'), 'average_total': avg('total'),
        'average_attendance': catAvg('attendance_score'), 'average_materials': catAvg('materials_score'),
        'average_homework_done': catAvg('homework_done_score'), 'average_homework': catAvg('homework_score'),
        'average_activity': catAvg('activity_score'), 'average_notes': catAvg('notes_score'), 'made_up': filtered.where((r) => r['is_made_up'] == true).length,
      },
    },
    'result': filtered.take(_limit(q, 50)).toList(),
  };
}

List<Map<String, dynamic>> _pointRows(int personId) => [
      for (var i = 0; i < 42; i++)
        {
          'id': 900 + i, 'person_id': personId, 'subject_id': _subjects[i % 6].$1,
          'subject_name': _subjects[i % 6].$2, 'teacher_name': _subjects[i % 6].$3,
          'points': i % 9 == 4 && !MockAdapter.showcase ? -2 : 1 + i % 5,
          'reason': (MockAdapter.showcase
              ? ['Uy vazifasi', 'Darsda faol', 'Olimpiada', null]
              : ['Homework', 'Active in class', 'Olympiad', null])[i % 4],
          'date': _d(-i * 2),
        },
    ];

const _sampleDollars = [
  ('spent', -5, 'Daftar'),
  ('behavior', 2, 'Boshqalarga yordam berdi'),
  ('grades', 4.2, null),
  ('behavior', -2, 'Maktab qoidasini buzdi'),
  ('point', 0.5, 'Mathematics · Olympiad'),
  ('grades', 36.84, '02.09–07.10'),
];

const _showcaseDollars = [
  ('grades', 4.2, null),
  ('behavior', 2, 'Boshqalarga yordam berdi'),
  ('point', 1.5, 'Matematika · Olimpiada'),
  ('behavior', 1, 'Sinf tadbirini tashkil qildi'),
  ('grades', 3.8, null),
  ('grades', 24.04, '02.09–07.10'),
];

const _classmates = ['Akmal Ergashev', 'Vali Aliyev', 'Zarina Tosheva', 'Bobur Nazarov', 'Sevara Islomova'];

final _examList = () {
  final periods = [('Term 1 Finals', _d(-20), [1, 2, 3, 4]), ('October monthly', _d(-45), [1, 3]), ('Term 2 Finals', _d(25), [1, 2])];
  return [
    for (var p = 0; p < periods.length; p++)
      for (var i = 0; i < periods[p].$3.length; i++)
        () {
          final sid = periods[p].$3[i];
          final past = periods[p].$2.compareTo(_d(0)) < 0;
          final score = past ? 62 + (sid * 11 + p * 7) % 35 : null;
          return <String, dynamic>{
            'id': p * 10 + i + 1, 'exam_period_id': p + 1, 'exam_period_name': periods[p].$1,
            'exam_period_date': periods[p].$2, 'subject_id': sid, 'subject_name': _subjects[sid - 1].$2,
            'max_score': 100, 'current_result_id': past ? 300 + i : null, 'current_score': score,
            'current_percentage': score,
          };
        }(),
  ];
}();

var _notifications = <Map<String, dynamic>>[
  {'id': 3, 'title': 'Exam results published', 'body': 'Term 1 Finals results are now available.', 'is_read': false,
    'created_at': DateTime.now().toUtc().toIso8601String()},
  {'id': 2, 'title': 'Parent meeting', 'body': 'Friday at 17:00 in room 204.', 'is_read': false,
    'created_at': '${_d(-1)}T09:00:00.000Z'},
  {'id': 1, 'title': 'Welcome', 'body': "You can now follow your child's school day here.", 'is_read': true,
    'created_at': '${_d(-9)}T09:00:00.000Z'},
];

final _chats = <int, List<Map<String, dynamic>>>{
  100: [
    for (var i = 1; i <= 70; i++)
      _chat(i, teacher: i % 3 != 0, body: i == 70 ? 'Ertaga sport formasini olib kelsin.' : 'Xabar $i',
          at: DateTime.now().subtract(Duration(hours: (70 - i) * 5, minutes: 7))),
  ],
  101: [],
};
final _chatRead = <int, int>{100: 68, 101: 0};
final _chatMuted = <int>{};

Map<String, dynamic> _chat(int id, {required bool teacher, required String body, bool photo = false, DateTime? at, String? clientId}) => {
      'id': id, 'client_id': clientId ?? 'mock-$id', 'mine': !teacher, 'sender_side': teacher ? 'teacher' : 'parent',
      'sender_name': teacher ? 'Nodira Saidova' : 'Olim Valiyev', 'sender_relation': teacher ? null : 'father',
      'body': body, 'has_photo': photo, 'created_at': (at ?? DateTime.now()).toUtc().toIso8601String(),
    };

/// A 1×1 PNG.
final _photoBytes = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==');

Map<String, dynamic>? _chatRoute(String method, String url, int personId, Map<String, dynamic> q, Map<String, dynamic> body) {
  if (url == '/parent/chat/threads') {
    return {
      'ok': true,
      'result': [
        for (final p in _persons)
          () {
            final id = p['id'] as int;
            final rows = _chats[id]!;
            return {
              'person_id': id, 'full_name': p['full_name'], 'picture': null,
              'class_name': ((p['groups'] as List).first as Map)['class_pair_compact'],
              'can_write': true, 'blocked_reason': null,
              'teachers': [{'user_id': 1, 'full_name': 'Nodira Saidova', 'main': true}],
              'unread_count': rows.where((m) => m['mine'] != true && (m['id'] as int) > _chatRead[id]!).length,
              'muted': _chatMuted.contains(id), 'last_message': rows.lastOrNull,
            };
          }(),
      ],
    };
  }
  final rows = _chats[personId];
  if (rows == null) return null;
  if (url == '/parent/chat/read') {
    _chatRead[personId] = body['last_message_id'] as int;
    return {'ok': true};
  }
  if (url == '/parent/chat/mute') {
    body['muted'] == true ? _chatMuted.add(personId) : _chatMuted.remove(personId);
    return {'ok': true};
  }
  if (url == '/parent/chat/photos') {
    final row = _chat(rows.length + 1, teacher: false, body: '', photo: true, clientId: '${body['client_id']}');
    rows.add(row);
    return {'ok': true, 'result': row};
  }
  if (url != '/parent/chat/messages') return null;
  if (method == 'post') {
    final row = _chat(rows.length + 1, teacher: false, body: '${body['body']}', clientId: '${body['client_id']}');
    rows.add(row);
    // The teacher answers, to see the open chat pick it up.
    Future.delayed(const Duration(seconds: 5), () => rows.add(_chat(rows.length + 1, teacher: true, body: 'Rahmat, tushundim.')));
    return {'ok': true, 'result': row};
  }
  final before = q['before_id'] as int?, after = q['after_id'] as int?;
  final match = rows.where((m) => (before == null || (m['id'] as int) < before) && (after == null || (m['id'] as int) > after)).toList();
  final limit = _limit(q, 50);
  final more = match.length > limit;
  return {
    'ok': true,
    'meta': {'has_more': more, 'seen_message_id': rows.where((m) => m['mine'] != true).lastOrNull?['id']},
    'result': after != null ? match.take(limit).toList() : match.skip(more ? match.length - limit : 0).toList(),
  };
}

/// The chef's week: Monday to Saturday this week and the 3 before, nothing later.
Map<String, dynamic> _menu(Map<String, dynamic> q) {
  final now = DateTime.now();
  final thisMonday = iso(DateTime(now.year, now.month, now.day - (now.weekday - 1)));
  final asked = '${q['week'] ?? thisMonday}';
  final monday = DateTime.parse(asked);
  final ago = DateTime.parse(thisMonday).difference(monday).inDays ~/ 7;
  final published = ago >= 0 && ago <= 3;
  String day(int i) => iso(monday.add(Duration(days: i)));
  Map<String, String?> dish(String uz, [String? ru, String? en]) => {'uz': uz, 'ru': ru, 'en': en};
  final breakfasts = [
    [dish('Sutli boʻtqa', 'Молочная каша', 'Milk porridge'), dish('Non va sariyogʻ', 'Хлеб с маслом', 'Bread and butter'), dish('Choy', 'Чай', 'Tea')],
    [dish('Omlet', 'Омлет', 'Omelette'), dish('Pishloq', 'Сыр', 'Cheese'), dish('Kakao', 'Какао', 'Cocoa')],
  ];
  final lunches = [
    [dish('Mastava', 'Мастава', 'Mastava soup'), dish('Osh', 'Плов', 'Plov'), dish('Achchiq-chuchuk salat', 'Салат ачик-чучук', 'Tomato and onion salad')],
    [dish('Moshxoʻrda', 'Машхурда', 'Mung bean soup'), dish('Tovuq kotleti va kartoshka pyuresi', 'Куриная котлета с пюре', 'Chicken cutlet with mashed potatoes'), dish('Kompot')],
  ];
  final snacks = [[dish('Olma', 'Яблоко', 'Apple'), dish('Pechenye', 'Печенье', 'Biscuits')], [dish('Qatiq', 'Катык', 'Yoghurt'), dish('Somsa')]];
  final dinners = [[dish('Manti', 'Манты', 'Manti'), dish('Choy', 'Чай', 'Tea')], [dish('Lagʻmon', 'Лагман', 'Lagman'), dish('Mevali salat', 'Фруктовый салат', 'Fruit salad')]];
  return {
    'week_start': asked,
    'published_at': published ? '${day(-2)}T10:00:00Z' : null,
    'days': [
      if (published)
        for (var i = 0; i < 6; i++)
          {
            'date': day(i),
            'meals': {
              'breakfast': {'dishes': breakfasts[i % 2], 'photo_url': null},
              'lunch': {'dishes': lunches[i % 2], 'photo_url': null},
              'snack': {'dishes': snacks[i % 2], 'photo_url': null},
              // No dinner on Saturday.
              if (i < 5) 'dinner': {'dishes': dinners[i % 2], 'photo_url': null},
            },
          },
    ],
    'file': ago == 0 ? {'url': 'https://oneorg.uz/menu.pdf', 'type': 'application/pdf', 'name': 'menyu.pdf'} : null,
    'previous_week': ago >= 0 && ago < 3 ? iso(monday.subtract(const Duration(days: 7))) : null,
    'next_week': ago > 0 ? iso(monday.add(const Duration(days: 7))) : null,
  };
}

List<Map<String, dynamic>> _homework(int personId, Map<String, dynamic> q) => [
      for (final (i, (set, due, title, text)) in [
        (-1, 1, '24-mashq, 3–8 misollar', 'Yechimni daftarga toʻliq yozing.'),
        (0, 2, 'Nyutonning ikkinchi qonuni boʻyicha referat', 'Kamida 2 bet. Manbalarni koʻrsating.'),
        (0, 1, 'Unit 5 vocabulary', ''),
        (-1, 4, 'Temuriylar davri: savollarga javob', '112-bet, 1–6 savollar.'),
        (-6, -4, '17-mashq', 'Hammasi.'),
        (-8, -5, 'Hujayra tuzilishi rasmi', ''),
      ].indexed)
        {
          'id': i + 1, 'lesson_instance_id': 50000 + i, 'subject_id': _subjects[i % 6].$1, 'subject': _subjects[i % 6].$2,
          'teacher': _subjects[i % 6].$3, 'date': _d(set), 'due_date': _d(due), 'title': title,
          'description': text.isEmpty ? null : text,
          'attachments': i == 1 ? [{'name': 'namuna.pdf', 'url': 'https://example.com/namuna.pdf'}] : <Object>[],
        },
    ];

/// School days from `from` to `to`, newest first. Today Ali may still be
/// inside; on Wednesdays he goes out at lunch and comes back.
List<Map<String, dynamic>> _gate(Map<String, dynamic> q) {
  final from = DateTime.parse('${q['from'] ?? _d(-6)}');
  final to = DateTime.parse('${q['to'] ?? _d(0)}');
  final days = <Map<String, dynamic>>[];
  for (var d = to; !d.isBefore(from); d = d.subtract(const Duration(days: 1))) {
    final date = iso(d);
    final o = d.difference(DateTime.parse(_d(0))).inDays;
    if (_weekday(date) == 0 || date.compareTo(_d(0)) > 0) continue;
    final arrived = '08:${(12 + (o.abs() * 3) % 40).toString().padLeft(2, '0')}';
    final left = o == 0 ? MockAdapter.leftToday : '15:${(40 + o.abs() % 19).toString()}';
    days.add({
      'date': date, 'arrived_at': arrived, 'left_at': left, 'inside': left == null,
      'passes': [
        {'door': 'entrance', 'time': arrived},
        if (d.weekday == DateTime.wednesday) ...[{'door': 'exit', 'time': '12:35'}, {'door': 'entrance', 'time': '13:10'}],
        if (left != null) {'door': 'exit', 'time': left},
      ],
    });
  }
  return days;
}

final _absences = <Map<String, dynamic>>[
  {'id': 1, 'start_date': _d(-12), 'end_date': _d(-11), 'reason': 'sick', 'note': 'Isitmasi bor', 'reporter_name': 'Olim Valiyev',
    'reporter_relation': 'father', 'created_at': '${_d(-12)}T03:00:00.000Z', 'cancelled_at': null, 'seen_at': '${_d(-12)}T04:00:00.000Z'},
];

List<Map<String, dynamic>> _ranked(List<Map<String, dynamic>> rows, String by) {
  rows.sort((a, b) => (b[by] as num).compareTo(a[by] as num));
  return [for (var i = 0; i < rows.length; i++) {'is_current_student': false, 'picture': null, ...rows[i], 'rank': i + 1}];
}

Map<String, dynamic>? _route(String method, String url, Map<String, dynamic> q, Map<String, dynamic> body) {
  final personId = int.tryParse('${q['person_id'] ?? ''}') ?? 0;
  final me = _persons.where((p) => p['id'] == personId).firstOrNull;
  if (url.startsWith('/parent/auth/login/')) {
    return {'ok': true, 'result': {'token': 'mock-token'}};
  }
  if (url.startsWith('/parent/auth/')) return {'ok': true};
  if (url == '/parent/persons/accessible') return {'ok': true, 'result': {'persons': _persons}};
  if (url == '/parent/schedule/today-lessons') return {'ok': true, 'result': {'date': _d(0), 'lessons': _lessons(personId, _d(0))}};
  if (url == '/parent/schedule') return {'ok': true, 'result': {'date': q['date'], 'lessons': _lessons(personId, '${q['date']}')}};
  if (url == '/parent/attendance') return _attendance(personId, q);
  if (url == '/parent/grades') return _grades(personId, q);
  if (url == '/parent/points/dollars') {
    return {
      'ok': true,
      'meta': {'balance_dollars': 36.54, 'total': 6},
      'result': [
        for (final (i, (kind, dollars, text)) in (MockAdapter.showcase ? _showcaseDollars : _sampleDollars).indexed)
          {'id': i, 'kind': kind, 'dollars': dollars, 'date': _d(-i * 3), 'text': text},
      ],
    };
  }
  if (url == '/parent/points/progress') {
    final rows = _pointRows(personId).reversed.toList();
    return {
      'ok': true,
      'meta': {'total_points': rows.fold<num>(0, (s, r) => s + (r['points'] as num))},
      'progress': [for (final r in rows) {'date': r['date'], 'total_points': r['points'], 'point_records': 1}],
    };
  }
  if (url == '/parent/points') {
    final rows = _pointRows(personId);
    return {'ok': true, 'meta': {'total': rows.length, 'total_points': rows.fold<num>(0, (s, r) => s + (r['points'] as num))}, 'points': rows.take(_limit(q, 20)).toList()};
  }
  if (url == '/parent/ranking') {
    final all = _ranked([
      for (var i = 0; i < _classmates.length; i++) {'person_id': 500 + i, 'la_id': 'DIS26010$i', 'full_name': _classmates[i], 'total_points': 31 - i * 6},
      {'person_id': personId, 'full_name': me?['full_name'], 'total_points': MockAdapter.showcase ? 38 : 22, 'is_current_student': true},
    ], 'total_points');
    final mine = all.firstWhere((r) => r['is_current_student'] == true);
    return {
      'ok': true,
      'meta': {'total_students': all.length, 'current_student_rank': mine['rank'], 'current_student_points': mine['total_points']},
      'ranking': all,
    };
  }
  if (url == '/parent/exams/ranking') {
    final exam = _examList.firstWhere((e) => '${e['id']}' == '${q['exam_id']}');
    final all = _ranked([
      for (var i = 0; i < _classmates.length; i++) {'exam_result_id': 700 + i, 'la_id': 'DIS26010$i', 'full_name': _classmates[i], 'score': 95 - i * 8},
      {'exam_result_id': 799, 'full_name': me?['full_name'], 'score': exam['current_score'], 'is_current_student': true},
    ], 'score');
    return {
      'ok': true,
      'meta': {'total_students': all.length, 'current_student_rank': all.firstWhere((r) => r['is_current_student'] == true)['rank']},
      'ranking': all,
    };
  }
  if (url == '/parent/exams') return {'ok': true, 'result': _examList};
  if (url == '/parent/calendar') {
    final items = [
      {'key': 'event:1', 'source': 'event', 'title': 'Parent meeting', 'status': 'published', 'all_day': false,
        'start_date': _d(2), 'end_date': _d(2), 'start_time': '17:00', 'end_time': '18:00', 'location': 'Room 204'},
      {'key': 'event:2', 'source': 'event', 'title': 'Sports day', 'status': 'published', 'all_day': true,
        'start_date': _d(6), 'end_date': _d(6), 'location': 'Stadium'},
      {'key': 'holiday:1', 'source': 'holiday', 'title': 'Autumn break', 'all_day': true, 'start_date': _d(9), 'end_date': _d(13)},
      {'key': 'exam_period:3', 'source': 'exam_period', 'title': 'Term 2 Finals', 'all_day': true, 'start_date': _d(25), 'end_date': _d(25)},
    ];
    return {
      'ok': true,
      'result': items
          .where((i) => '${i['end_date']}'.compareTo('${q['from']}') >= 0 && '${i['start_date']}'.compareTo('${q['to']}') <= 0)
          .toList(),
    };
  }
  if (url.startsWith('/parent/chat/')) return _chatRoute(method, url, personId, q, body);
  if (url == '/parent/homework') return {'ok': true, 'result': _homework(personId, q)};
  if (url == '/parent/menu') return _menu(q);
  if (url == '/parent/gate') return {'ok': true, 'result': personId == 100 ? _gate(q) : <Object>[]};
  if (url == '/parent/summary') {
    final past = '${q['from']}'.compareTo(_d(-7)) < 0;
    return {
      'ok': true,
      'meta': {'from': q['from'], 'to': q['to']},
      'result': {
        'attendance': {'present': past ? 5 : 4, 'late': past ? 0 : 1, 'absent': past ? 1 : 0, 'excused': 0},
        'lessons': 18, 'average_score': past ? 71.4 : 78.2, 'previous_average': past ? 74.0 : 71.4,
        'best_subject': {'subject': 'Physics', 'average': 91.5}, 'weakest_subject': {'subject': 'Mathematics', 'average': 58.0},
        'points': 12, 'behavior': {'positive': 3, 'negative': 1}, 'homework': 7,
      },
    };
  }
  if (url == '/parent/payment-status') {
    final state = MockAdapter.paymentStates[personId] ?? 'ok';
    final owes = state != 'ok';
    final now = DateTime.now();
    return {
      'ok': true,
      'result': {
        'state': state, 'warning_day': 15, 'lock_day': 21,
        'lock_date': state == 'warned' ? _d(6) : null, 'days_left': state == 'warned' ? 6 : null,
        'extra_time_until': null, 'owed': owes ? 1250000 : 0,
        'months': [if (owes) {'year': now.year, 'month': now.month, 'left': 1250000}],
      },
    };
  }
  if (url == '/parent/invoices') {
    final now = DateTime.now();
    Map<String, dynamic> invoice(int ago, Map<String, dynamic> rest) {
      final month = DateTime(now.year, now.month - ago);
      return {
        'id': 50 - ago, 'year': month.year, 'month': month.month, 'description': 'Tuition', 'category': 'tuition_fee',
        'subtotal': 2500000, 'required': 2500000, 'discount_percent': 0, 'paid': 2500000, 'left': 0, 'status': 'Paid',
        'payments': <Object>[], ...rest,
      };
    }

    Map<String, dynamic> payment(int id, int day, int amount, String method) => {
          'id': id, 'date': _d(day), 'amount': amount, 'method': method, 'is_refund': amount < 0,
          'received_at': '${_d(day)}T05:14:09.000Z', 'received_by': 'Karimova Dilnoza',
          'comment': id == 3002 ? 'Oʻqish uchun, karta orqali' : null,
        };
    if (MockAdapter.showcase) {
      return {
        'ok': true, 'enabled': true, 'meta': {'total': 3, 'left': 0},
        'result': [
          invoice(0, {'payments': [payment(3005, -18, 2500000, 'card')]}),
          invoice(1, {'payments': [payment(3002, -48, 2500000, 'card')]}),
          invoice(2, {'payments': [payment(3001, -78, 2500000, 'card')]}),
        ],
      };
    }
    return {
      'ok': true, 'enabled': true, 'meta': {'total': 5, 'left': 3750000},
      'result': [
        invoice(-1, {'paid': 0, 'left': 2500000, 'status': 'Not Paid'}),
        invoice(0, {'paid': 1250000, 'left': 1250000, 'status': 'Partially Paid', 'payments': [payment(3004, -3, 1250000, 'cash')]}),
        invoice(1, {'required': 2250000, 'discount_percent': 10, 'paid': 2250000, 'payments': [
          payment(3002, -36, 2500000, 'card'), payment(3003, -35, -250000, 'cash'),
        ]}),
        invoice(1, {'id': 60, 'category': 'dorm_fee', 'description': 'Dormitory', 'subtotal': 800000, 'required': 800000,
          'paid': 800000, 'payments': [payment(3001, -36, 800000, 'E-xazna')]}),
        invoice(2, {'required': 0, 'discount_percent': 100, 'paid': 0}),
      ],
    };
  }
  if (url == '/parent/absences') {
    if (method == 'post') {
      _absences.insert(0, {
        'id': _absences.length + 1, 'reporter_name': 'Olim Valiyev', 'reporter_relation': 'father', 'note': null,
        'created_at': DateTime.now().toUtc().toIso8601String(), 'cancelled_at': null, 'seen_at': null, ...body,
      });
      return {'ok': true, 'result': _absences.first};
    }
    return {'ok': true, 'result': _absences};
  }
  if (url.startsWith('/parent/absences/')) {
    _absences.removeWhere((a) => url.endsWith('/${a['id']}'));
    return {'ok': true};
  }
  if (url == '/parent/notifications/unread-count') {
    return {'unread_count': personId == 100 ? _notifications.where((n) => n['is_read'] != true).length : 0};
  }
  if (url == '/parent/notifications/read-all') {
    _notifications = [for (final n in _notifications) {...n, 'is_read': true}];
    return {};
  }
  if (url.startsWith('/parent/notifications/') && method == 'patch') {
    final id = int.parse(url.split('/')[3]);
    _notifications = [for (final n in _notifications) n['id'] == id ? {...n, 'is_read': true} : n];
    return {};
  }
  if (url == '/parent/notifications') return {'items': personId == 100 ? _notifications : [], 'total': 3};
  return null;
}
