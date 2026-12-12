import 'package:flutter_test/flutter_test.dart';
import 'package:local_auth/local_auth.dart';
import 'package:oneorg_parents/api/storage.dart';
import 'package:oneorg_parents/state/app_lock.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Auth extends Fake implements LocalAuthentication {
  bool supported = true, answer = true;
  @override
  Future<bool> isDeviceSupported() async => supported;
  @override
  Future<bool> authenticate({
    required String localizedReason,
    Object? authMessages,
    bool biometricOnly = false,
    bool sensitiveTransaction = true,
    bool persistAcrossBackgrounding = false,
  }) async =>
      answer;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  var now = DateTime(2026, 12, 14, 9);
  final auth = _Auth();

  Future<AppLock> make({bool on = true}) async {
    SharedPreferences.setMockInitialValues({'app_lock': on});
    auth
      ..supported = true
      ..answer = true;
    return AppLock(await Storage.open(), auth: auth, now: () => now);
  }

  test('off: never locks', () async {
    final lock = await make(on: false);
    lock.left();
    now = now.add(const Duration(hours: 1));
    lock.cameBack();
    expect(lock.locked, isFalse);
  });

  test('on: locks at start and after a minute away, not after a glance', () async {
    final lock = await make();
    expect(lock.locked, isTrue);
    auth.answer = false;
    await lock.unlock('');
    expect(lock.locked, isTrue);
    auth.answer = true;
    await lock.unlock('');
    expect(lock.locked, isFalse);

    lock.left();
    now = now.add(const Duration(seconds: 20));
    lock.cameBack();
    expect(lock.locked, isFalse);
    lock.left();
    now = now.add(const Duration(minutes: 2));
    lock.cameBack();
    expect(lock.locked, isTrue);
  });

  test('turning it on or off needs the proof', () async {
    final lock = await make(on: false);
    auth.answer = false;
    await lock.setEnabled(true, '');
    expect(lock.enabled, isFalse);
    auth.answer = true;
    await lock.setEnabled(true, '');
    expect((lock.enabled, lock.locked), (true, false));
  });

  test('a phone whose screen lock was removed lets the parent in', () async {
    final lock = await make();
    auth.supported = false;
    await lock.unlock('');
    expect((lock.enabled, lock.locked), (false, false));
  });
}
