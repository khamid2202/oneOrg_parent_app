import 'dart:async';

import 'package:flutter/foundation.dart';

/// Last answer per key, so a screen opened again shows its data at once and
/// refreshes in the background. Two widgets asking for the same key at the
/// same time share one request.
class QueryCache {
  final _data = <String, Object?>{};
  final _inflight = <String, Future<Object?>>{};

  final _stale = _Signal();

  /// Fires when every answer on screen should be asked for again.
  Listenable get stale => _stale;

  /// Something changed on the server (a push, a new notification, coming back
  /// to the app): reload what is on screen, showing the old data meanwhile.
  void refresh() => _stale.fire();

  /// [refresh], then wait until what is on screen has loaded again (for
  /// pull-to-refresh). A failed load shows on its own card, not here.
  Future<void> reloadAll() async {
    _stale.fire();
    // The pages start their loads after the signal.
    await Future<void>.delayed(Duration.zero);
    await Future.wait([for (final f in _inflight.values) f.then((_) {}, onError: (_) {})]);
  }

  bool has(String key) => _data.containsKey(key);
  T? peek<T>(String key) => _data[key] as T?;

  Future<T> fetch<T>(String key, Future<T> Function() load) {
    final running = _inflight[key];
    if (running != null) return running.then((value) => value as T);
    final future = load().then((value) {
      _data[key] = value;
      return value;
    });
    _inflight[key] = future;
    future.whenComplete(() => _inflight.remove(key)).ignore();
    return future;
  }

  void put(String key, Object? value) => _data[key] = value;
  void remove(String key) => _data.remove(key);
  void clear() {
    _data.clear();
    _inflight.clear();
  }
}

class _Signal extends ChangeNotifier {
  void fire() => notifyListeners();
}
