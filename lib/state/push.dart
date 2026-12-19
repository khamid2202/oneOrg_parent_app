import 'dart:async';
import 'dart:io' show Platform;

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import '../api/api_client.dart' show statusOf;
import '../api/parent_api.dart';
import '../api/storage.dart';
import 'push_drawing.dart';

/// What a tapped push is about: the child, and the kind (`chat`, `weekly`…).
typedef PushTap = ({int? personId, String type});

/// Push notifications: Firebase setup, the permission prompt, keeping this
/// device's token registered for each child, and reacting to pushes.
///
/// Everything here is optional. Without `GoogleService-Info.plist` /
/// `google-services.json` in the build, Firebase does not start, [available]
/// stays false and the rest of the app (the inbox is plain REST) works as
/// before.
///
/// On iPhone (and to Android apps before 1.2.4) the backend sends pushes with
/// a `notification` block, which the phone draws itself. This Android app
/// registers with `draws: true` and gets them data-only, to draw with the
/// child's photo and the kind of news (see push_drawing.dart).
class Push extends ChangeNotifier {
  Push(this._api, this._storage)
      : muted = {...(_storage.getString(Storage.pushMuted)?.split(',') ?? _mutedAtFirst).where(kinds.contains)},
        digest = digests.contains(_storage.getString(Storage.pushDigest))
            ? _storage.getString(Storage.pushDigest)!
            : digests.first;

  final ParentApi _api;
  final Storage _storage;

  /// Kinds of push a parent can switch off, in the order Settings lists
  /// them. Keep in step with PARENT_PUSH_KINDS on the server.
  static const kinds = [
    'chat',
    'attendance',
    'attendance_present',
    'gate',
    'grade',
    'exam',
    'point',
    'behavior',
  ];

  /// Off until the parent turns it on: "came to school" every single morning
  /// teaches people to ignore the pushes that matter.
  static const _mutedAtFirst = ['attendance_present'];

  /// Kinds a server from before December 2026 refuses in the list.
  static const _newKinds = {'gate'};

  /// The kinds switched off on this phone.
  final Set<String> muted;

  /// How often a child's summary comes; the first is the default.
  static const digests = ['weekly', 'daily', 'off'];
  String digest;

  /// The child whose chat is on screen: its pushes are not shown on top of it.
  int? openChat;

  /// Whether the server stores [muted]: null until a registration answers.
  /// An older server ignores the list and pushes everything.
  bool? serverSupportsMuting;

  /// The app's language, so pushes come in it. Set from main.
  String Function()? language;

  /// The language the server last heard for this phone.
  String? lastLanguage;
  final _local = FlutterLocalNotificationsPlugin();

  static const _channel = pushChannel;

  /// Firebase started; push can work on this build.
  bool available = false;

  /// The OS allows notifications for this app.
  bool granted = false;

  String? _token;
  List<int> _childIds = const [];
  Future<void>? _init;
  final _subs = <StreamSubscription<Object?>>[];

  /// A push was tapped. Carries the child it is about, when the backend said.
  void Function(PushTap tap)? onOpen;

  /// A push arrived while the app is open (refresh badges and lists).
  void Function(int? personId)? onMessage;

  // A push that cold-started the app arrives before any screen listens, so it
  // waits here until the shell asks for it.
  PushTap? _pending;

  /// Starts Firebase and the listeners. Safe to call more than once, and
  /// never throws: a build without Firebase config just has no push.
  Future<void> initialize() => _init ??= _initialize();

  Future<void> _initialize() async {
    try {
      await Firebase.initializeApp();
      await _local.initialize(
        settings: const InitializationSettings(
          android: AndroidInitializationSettings(pushIcon),
          // The system prompt is asked for in [enableFor], not at launch.
          iOS: DarwinInitializationSettings(
            requestAlertPermission: false,
            requestBadgePermission: false,
            requestSoundPermission: false,
          ),
        ),
        onDidReceiveNotificationResponse: (r) => _open(_tapOfPayload(r.payload)),
      );
      if (Platform.isAndroid) {
        await _local
            .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
            ?.createNotificationChannel(_channel);
        FirebaseMessaging.onBackgroundMessage(pushInBackground);
      }

      // iOS draws foreground pushes itself once this is on; Android never does.
      await FirebaseMessaging.instance.setForegroundNotificationPresentationOptions(
        alert: true,
        badge: true,
        sound: true,
      );
      _subs
        ..add(FirebaseMessaging.onMessage.listen(_onForeground))
        ..add(FirebaseMessaging.onMessageOpenedApp.listen((m) => _open(_tapOf(m))))
        ..add(FirebaseMessaging.instance.onTokenRefresh.listen((t) => unawaited(_register(t))));

      final launch = await FirebaseMessaging.instance.getInitialMessage();
      if (launch != null) _open(_tapOf(launch));
      // A notification the app drew itself opened the app from closed.
      final drawn = await _local.getNotificationAppLaunchDetails();
      if (launch == null && drawn?.didNotificationLaunchApp == true) {
        _open(_tapOfPayload(drawn?.notificationResponse?.payload));
      }

      available = true;
    } catch (e) {
      debugPrint('Push off, Firebase did not start: $e');
      available = false;
    }
    notifyListeners();
  }

  /// Asks for permission (the system dialog shows only the first time) and
  /// registers this device for each of [childIds]. Called once the children
  /// are loaded after login.
  Future<void> enableFor(List<int> childIds) async {
    await initialize();
    _childIds = childIds;
    if (!available || childIds.isEmpty) return;
    try {
      final settings = await FirebaseMessaging.instance.requestPermission(
        alert: true,
        badge: true,
        sound: true,
      );
      granted = settings.authorizationStatus == AuthorizationStatus.authorized ||
          settings.authorizationStatus == AuthorizationStatus.provisional;
      notifyListeners();
      if (!granted) return;
      // On iOS the FCM token needs the APNs token, which arrives a moment
      // after permission is granted; asking sooner throws apns-token-not-set.
      if (Platform.isIOS) {
        for (var i = 0; i < 20 && await FirebaseMessaging.instance.getAPNSToken() == null; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 500));
        }
      }
      final token = await FirebaseMessaging.instance.getToken();
      if (token != null && token.isNotEmpty) await _register(token);
    } catch (e) {
      // The inbox still works; nothing here is worth bothering the parent.
      debugPrint('Push registration failed: $e');
    }
  }

  /// Registers [token] for every child. The server keeps it idempotent, so
  /// doing this on every launch keeps a rotated token from going stale.
  Future<void> _register(String token) async {
    if (_childIds.isEmpty) return;
    _token = token;
    lastLanguage = language?.call();
    final results = await Future.wait(_childIds.map((id) => _registerFor(id, token)
        .then<Map<String, dynamic>?>((r) => r)
        .catchError((Object e) {
          debugPrint('Token for child $id not registered: $e');
          return null;
        })));
    final answer = results.whereType<Map<String, dynamic>>().firstOrNull;
    if (answer != null) {
      serverSupportsMuting = answer.containsKey('muted_types');
      notifyListeners();
    }
  }

  Future<Map<String, dynamic>> _registerFor(int childId, String token) async {
    try {
      return await _api.registerDeviceToken(childId, token, _platform,
          language: language?.call(), mutedTypes: muted.toList(), digest: digest, draws: Platform.isAndroid);
    } catch (e) {
      if (statusOf(e) != 400) rethrow;
      // An older server refuses what it doesn't know: the pushes it does know
      // must still come, so ask again in its words.
      return _api.registerDeviceToken(childId, token, _platform,
          language: language?.call(), mutedTypes: muted.difference(_newKinds).toList());
    }
  }

  bool isOn(String kind) => !muted.contains(kind);

  /// Switches one kind of push on or off for this phone. Saved on the device
  /// right away, and on the server with the phone's registration.
  Future<void> setOn(String kind, bool on) async {
    if (on ? !muted.remove(kind) : !muted.add(kind)) return;
    // Empty is a choice too: nothing saved means the defaults.
    await _storage.setString(Storage.pushMuted, muted.join(','));
    notifyListeners();
    final token = _token;
    if (token != null) await _register(token);
  }

  Future<void> setDigest(String value) async {
    if (digest == value || !digests.contains(value)) return;
    digest = value;
    await _storage.setString(Storage.pushDigest, value);
    notifyListeners();
    final token = _token;
    if (token != null) await _register(token);
  }

  /// The app's language changed: pushes follow it.
  Future<void> languageChanged() async {
    final token = _token;
    if (token != null) await _register(token);
  }

  /// Stops pushes to this device. Called before logging out, while the
  /// session can still authorize the request.
  Future<void> disable() async {
    final token = _token;
    _token = null;
    _childIds = const [];
    if (token == null) return;
    try {
      await _api.unregisterDeviceToken(token);
    } catch (_) {
      // Offline: the server prunes the token once FCM reports it dead.
    }
  }

  /// Hands over a push that opened the app before the shell was listening.
  /// Returns false when there is none.
  bool takePendingOpen(void Function(PushTap tap) handle) {
    final tap = _pending;
    if (tap == null) return false;
    _pending = null;
    handle(tap);
    return true;
  }

  void _open(PushTap tap) {
    final handler = onOpen;
    if (handler == null) {
      _pending = tap;
    } else {
      handler(tap);
    }
  }

  Future<void> _onForeground(RemoteMessage m) async {
    final personId = _personOf(m);
    onMessage?.call(personId);
    // The message is already in front of the parent.
    if (m.data['type'] == 'chat' && personId != null && personId == openChat) return;
    if (!Platform.isAndroid) return;
    final drawn = DrawnPush.of(m);
    if (drawn != null) return drawPush(_local, drawn);
    final n = m.notification;
    if (n == null) return;
    await _local.show(
      id: m.messageId?.hashCode ?? DateTime.now().millisecondsSinceEpoch,
      title: n.title,
      body: n.body,
      payload: '${personId ?? ''}|${m.data['type'] ?? ''}',
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          _channel.id,
          _channel.name,
          channelDescription: _channel.description,
          importance: Importance.high,
          priority: Priority.high,
          icon: pushIcon,
          color: pushAccent,
        ),
      ),
    );
  }

  static int? _personOf(RemoteMessage m) => int.tryParse('${m.data['person_id'] ?? ''}');

  static PushTap _tapOf(RemoteMessage m) => (personId: _personOf(m), type: '${m.data['type'] ?? ''}');

  static PushTap _tapOfPayload(String? payload) {
    final parts = (payload ?? '').split('|');
    return (personId: int.tryParse(parts.first), type: parts.length > 1 ? parts[1] : '');
  }

  static String get _platform => Platform.isIOS ? 'ios' : (Platform.isAndroid ? 'android' : Platform.operatingSystem);

  @override
  void dispose() {
    for (final s in _subs) {
      s.cancel();
    }
    super.dispose();
  }
}
