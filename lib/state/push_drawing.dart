import 'dart:async';
import 'dart:io';
import 'dart:ui' show Color;

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:image/image.dart' as img;

/// Pushes this app draws itself on Android: the server sends them data-only
/// (the phone registered with `draws: true`), so they can carry the child's
/// photo and the kind of news. Everything else (iPhone, older servers) is a
/// push the system draws from its `notification` block.

/// Keep in step with `default_notification_channel_id` in
/// android/app/src/main/AndroidManifest.xml.
const pushChannel = AndroidNotificationChannel(
  'dombit_parents_school_updates',
  'School updates',
  description: 'Points, attendance and behaviour marks for your children.',
  importance: Importance.high,
);

/// The logo purple; tints the icon and the app name in the shade.
const pushAccent = Color(0xFF6E3F9A);

/// The white "D" in res/drawable-*/ic_notification.png.
const pushIcon = 'ic_notification';

/// What the notification says, read from a data-only push.
@immutable
class DrawnPush {
  const DrawnPush({
    required this.id,
    required this.title,
    required this.body,
    this.category,
    this.picture,
    required this.payload,
  });

  final int id;
  final String title;
  final String body;

  /// The kind of news beside the app name ("Xulq", "Baholar").
  final String? category;

  /// The child's photo, an https link.
  final Uri? picture;

  /// `personId|type`, read back when the notification is tapped.
  final String payload;

  /// Null when the push is not one to draw: it has a `notification` block
  /// (the system draws it) or no text.
  static DrawnPush? of(RemoteMessage m) => m.notification != null ? null : fromData(m.data, m.messageId);

  @visibleForTesting
  static DrawnPush? fromData(Map<String, dynamic> data, [String? messageId]) {
    final title = '${data['title'] ?? ''}'.trim();
    final body = '${data['body'] ?? ''}'.trim();
    if (title.isEmpty && body.isEmpty) return null;
    final category = '${data['category'] ?? ''}'.trim();
    final picture = Uri.tryParse('${data['picture'] ?? ''}');
    return DrawnPush(
      id: (messageId ?? '$title$body${DateTime.now().microsecondsSinceEpoch}').hashCode & 0x7fffffff,
      title: title,
      body: body,
      category: category.isEmpty ? null : category,
      picture: picture != null && picture.isScheme('https') && picture.host.isNotEmpty ? picture : null,
      payload: '${data['person_id'] ?? ''}|${data['type'] ?? ''}',
    );
  }
}

/// Shows [push]. With the photo when it downloads in time; without it
/// otherwise, so a slow network never loses the news.
Future<void> drawPush(FlutterLocalNotificationsPlugin local, DrawnPush push) async {
  Uint8List? photo;
  final url = push.picture;
  if (url != null) {
    try {
      photo = await _roundPhoto(url).timeout(const Duration(seconds: 6));
    } catch (e) {
      debugPrint('Push photo skipped: $e');
    }
  }
  await local.show(
    id: push.id,
    title: push.title,
    body: push.body,
    payload: push.payload,
    notificationDetails: NotificationDetails(
      android: AndroidNotificationDetails(
        pushChannel.id,
        pushChannel.name,
        channelDescription: pushChannel.description,
        importance: Importance.high,
        priority: Priority.high,
        icon: pushIcon,
        color: pushAccent,
        subText: push.category,
        largeIcon: photo == null ? null : ByteArrayAndroidBitmap(photo),
        styleInformation: BigTextStyleInformation(push.body),
      ),
    ),
  );
}

/// The photo cut into a circle, small enough for a notification.
Future<Uint8List?> _roundPhoto(Uri url) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 4);
  try {
    final request = await client.getUrl(url);
    final response = await request.close();
    if (response.statusCode != 200) return null;
    final bytes = await consolidateHttpClientResponseBytes(response);
    return compute(_cropCircle, bytes);
  } finally {
    client.close(force: true);
  }
}

Uint8List? _cropCircle(Uint8List bytes) {
  final decoded = img.decodeImage(bytes);
  if (decoded == null) return null;
  final side = decoded.width < decoded.height ? decoded.width : decoded.height;
  final square = img.copyResizeCropSquare(decoded, size: side > 256 ? 256 : side);
  // A JPEG has no alpha: without one the circle's corners stay filled.
  return img.encodePng(img.copyCropCircle(square.convert(numChannels: 4)));
}

/// Runs in its own isolate when a push arrives while the app is closed or in
/// the background. Must stay a top-level function.
@pragma('vm:entry-point')
Future<void> pushInBackground(RemoteMessage message) async {
  final push = DrawnPush.of(message);
  if (push == null) return;
  final local = FlutterLocalNotificationsPlugin();
  await local.initialize(
    settings: const InitializationSettings(android: AndroidInitializationSettings(pushIcon)),
  );
  await drawPush(local, push);
}
