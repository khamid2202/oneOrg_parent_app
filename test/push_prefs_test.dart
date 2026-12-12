import 'package:flutter_test/flutter_test.dart';
import 'package:oneorg_parents/api/api_client.dart';
import 'package:oneorg_parents/api/parent_api.dart';
import 'package:oneorg_parents/api/storage.dart';
import 'package:oneorg_parents/state/push.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  Future<(Push, Storage)> make(Map<String, Object> saved) async {
    SharedPreferences.setMockInitialValues(saved);
    final storage = await Storage.open();
    return (Push(ParentApi(ApiClient(storage)), storage), storage);
  }

  test('everything but the daily "present" is on by default', () async {
    final (push, _) = await make({});
    expect(Push.kinds.where((k) => !push.isOn(k)), ['attendance_present']);
    expect(push.digest, 'weekly');
  });

  test('switches are saved on the device, unknown kinds are dropped', () async {
    final (push, storage) = await make({'push_muted': 'grade,old_kind'});
    expect(push.muted, {'grade'});

    await push.setOn('attendance_present', false);
    await push.setOn('grade', true);
    expect(storage.getString(Storage.pushMuted), 'attendance_present');
    expect(push.isOn('grade'), isTrue);

    await push.setOn('attendance_present', true);
    // All on is a choice too: it must not fall back to the defaults.
    final again = Push(ParentApi(ApiClient(storage)), storage);
    expect(again.muted, isEmpty);
  });

  test('the summary choice is saved, an unknown one is the default', () async {
    final (push, storage) = await make({'push_digest': 'hourly'});
    expect(push.digest, 'weekly');
    await push.setDigest('off');
    expect(storage.getString(Storage.pushDigest), 'off');
  });
}
