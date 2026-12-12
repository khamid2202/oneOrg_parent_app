import 'package:flutter/widgets.dart';
import 'package:local_auth/local_auth.dart';

import '../api/storage.dart';

/// The optional lock: a fingerprint, face or the phone's own PIN before the
/// app shows a child's data. Off until the parent turns it on.
class AppLock extends ChangeNotifier {
  AppLock(this._storage, {LocalAuthentication? auth, DateTime Function()? now})
      : _auth = auth ?? LocalAuthentication(),
        _now = now ?? DateTime.now {
    enabled = _storage.getBool(Storage.appLock);
    locked = enabled;
  }

  final Storage _storage;
  final LocalAuthentication _auth;
  final DateTime Function() _now;

  /// Away for less than this (answering a call, the date picker of another
  /// app) doesn't lock.
  static const grace = Duration(minutes: 1);

  late bool enabled;
  late bool locked;
  DateTime? _leftAt;
  bool _asking = false;

  /// The phone's prompt is open.
  bool get asking => _asking;

  /// The phone has a fingerprint, a face or at least a PIN set up.
  Future<bool> get possible async {
    try {
      return await _auth.isDeviceSupported();
    } catch (_) {
      return false;
    }
  }

  /// The app went to the background.
  void left() {
    // The system's own prompt covers the app; that is not leaving it.
    if (!_asking) _leftAt ??= _now();
  }

  void cameBack() {
    final since = _leftAt;
    _leftAt = null;
    if (!enabled || locked || since == null) return;
    if (_now().difference(since) >= grace) {
      locked = true;
      notifyListeners();
    }
  }

  Future<void> unlock(String reason) async {
    if (!locked) return;
    // The phone's screen lock was removed since: there is nothing left to ask
    // with, and the parent must not be shut out.
    if (!await possible) {
      await _set(false);
      return;
    }
    if (await _ask(reason)) {
      locked = false;
      notifyListeners();
    }
  }

  /// Turning it on or off takes the same proof as opening the app.
  Future<void> setEnabled(bool on, String reason) async {
    if (on == enabled || !await _ask(reason)) return;
    await _set(on);
  }

  /// Logged out: the next person starts without a lock.
  Future<void> reset() => _set(false);

  Future<void> _set(bool on) async {
    enabled = on;
    locked = false;
    await _storage.setBool(Storage.appLock, on);
    notifyListeners();
  }

  Future<bool> _ask(String reason) async {
    if (_asking) return false;
    _asking = true;
    try {
      // Not across backgrounding: on Android that opens a second prompt over
      // the first and neither answers. The lock screen asks again itself.
      return await _auth.authenticate(localizedReason: reason);
    } catch (_) {
      // Cancelled, or too many tries: still locked.
      return false;
    } finally {
      _asking = false;
      _leftAt = null;
    }
  }
}
