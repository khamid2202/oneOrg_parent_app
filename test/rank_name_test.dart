import 'package:flutter_test/flutter_test.dart';
import 'package:oneorg_parents/screens/more_screens.dart';

void main() {
  test('classmates show only their code, the own child shows the name', () {
    final row = {'full_name': 'Vali Aliyev', 'la_id': 'DIS260101'};
    expect(rankName({...row, 'is_current_student': true}), 'Vali Aliyev');
    expect(rankName({...row, 'is_current_student': false}), 'DIS260101');
    expect(rankName(row), 'DIS260101');
    // Without a code the name still stays hidden.
    expect(rankName({'full_name': 'Vali Aliyev'}), '—');
    expect(rankName({'full_name': 'Vali Aliyev', 'la_id': ' '}), '—');
  });
}
