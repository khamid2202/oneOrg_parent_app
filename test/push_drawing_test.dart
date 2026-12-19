import 'package:flutter_test/flutter_test.dart';
import 'package:oneorg_parents/state/push_drawing.dart';

void main() {
  test('a data-only push becomes a notification with the kind and the photo', () {
    final push = DrawnPush.fromData({
      'title': 'Abduvaliyev Yahyo',
      'body': 'Yaxshi xulq · Boshqalarga yordam berdi',
      'category': 'Xulq',
      'picture': 'https://cdn.example/yahyo.jpg',
      'person_id': '42',
      'type': 'behavior',
    }, 'msg-1')!;
    expect(push.title, 'Abduvaliyev Yahyo');
    expect(push.body, 'Yaxshi xulq · Boshqalarga yordam berdi');
    expect(push.category, 'Xulq');
    expect(push.picture.toString(), 'https://cdn.example/yahyo.jpg');
    expect(push.payload, '42|behavior');
    expect(DrawnPush.fromData({'title': 'x'}, 'msg-1')!.id, push.id, reason: 'same message, same id');
  });

  test('only https photos are fetched, and a missing kind is left out', () {
    final push = DrawnPush.fromData({'title': 'Ali', 'body': 'Keldi', 'picture': 'http://cdn.example/a.jpg', 'category': ''})!;
    expect(push.picture, isNull);
    expect(push.category, isNull);
    expect(push.payload, '|');
  });

  test('a push with no text is not drawn', () {
    expect(DrawnPush.fromData({'type': 'chat', 'person_id': '1'}), isNull);
  });
}
