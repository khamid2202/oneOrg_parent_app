import 'dart:async';

import 'package:flutter/widgets.dart';

import '../api/parent_api.dart';
import '../widgets/common.dart' show asNum;
import 'query_cache.dart';

/// Where one child stands with the tuition (GET /parent/payment-status).
class PaymentStatus {
  const PaymentStatus({this.state = 'ok', this.warningDay = 15, this.lockDate, this.daysLeft, this.extraTimeUntil, this.owed, this.months = const []});

  factory PaymentStatus.fromJson(Map<String, dynamic> json) => PaymentStatus(
        state: '${json['state'] ?? 'ok'}',
        warningDay: asNum(json['warning_day'])?.toInt() ?? 15,
        lockDate: json['lock_date'] as String?,
        daysLeft: asNum(json['days_left'])?.toInt(),
        extraTimeUntil: json['extra_time_until'] as String?,
        owed: asNum(json['owed']),
        months: [
          for (final m in (json['months'] as List? ?? const []).cast<Map<String, dynamic>>())
            (month: DateTime((m['year'] as num).toInt(), (m['month'] as num).toInt()), left: asNum(m['left']) ?? 0),
        ],
      );

  final String state;

  /// The day of the month from which unpaid tuition is late (the school's
  /// setting; the 15th unless changed).
  final int warningDay;
  final String? lockDate;
  final int? daysLeft;
  final String? extraTimeUntil;

  /// Null for the student's own login, which never sees amounts.
  final num? owed;
  final List<({DateTime month, num left})> months;

  bool get locked => state == 'locked';
  bool get warned => state == 'warned';
}

/// Every child's [PaymentStatus]. The server enforces the lock by answering
/// 403; this only decides what to show instead.
class Payments extends ChangeNotifier {
  Payments(this._api, this._cache) {
    _api.client.onPaymentLocked = (id) {
      // Asked rather than assumed: the status endpoint has the last word.
      if (!of(id).locked) unawaited(refresh([id]));
    };
  }

  final ParentApi _api;
  final QueryCache _cache;
  Map<int, PaymentStatus> _byChild = const {};
  final _asking = <int, Future<void>>{};
  Timer? _timer;

  PaymentStatus of(int childId) => _byChild[childId] ?? const PaymentStatus();

  void start(List<int> childIds) {
    _timer?.cancel();
    refresh(childIds);
    // So the app opens by itself soon after staff record the payment.
    _timer = Timer.periodic(const Duration(minutes: 1), (_) {
      final waiting = [for (final id in childIds) if (of(id).state != 'ok') id];
      if (waiting.isNotEmpty) refresh(waiting);
    });
  }

  Future<void> refresh(Iterable<int> childIds) => Future.wait([
        for (final id in childIds)
          _asking[id] ??= _ask(id).whenComplete(() {
            // Not an arrow: returning the removed future would wait for itself.
            _asking.remove(id);
          }),
      ]);

  Future<void> _ask(int id) async {
    final family = _generation;
    final PaymentStatus next;
    try {
      final result = (await _api.paymentStatus(id))['result'];
      if (result is! Map<String, dynamic>) return;
      next = PaymentStatus.fromJson(result);
    } catch (e) {
      // Offline, or a server without payment locks: what was known stays.
      return;
    }
    if (family != _generation) return;
    final before = of(id);
    _byChild = {..._byChild, id: next};
    notifyListeners();
    if (before.locked == next.locked) return;
    // What was loaded before the lock must not stay readable.
    if (next.locked) _cache.clear();
    // After the frame that swaps the pages, so only what is left reloads.
    WidgetsBinding.instance.addPostFrameCallback((_) => _cache.refresh());
  }

  int _generation = 0;

  /// Logged out: the next family starts from nothing.
  void reset() {
    _timer?.cancel();
    _timer = null;
    _generation++;
    _asking.clear();
    _byChild = const {};
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}
