import 'dart:typed_data';

import 'package:dio/dio.dart';

import 'api_client.dart';

/// Every call the app makes. `personId` is the child (persons.id). See
/// oneorg-backend/docs/parent/*.md for the shapes.
class ParentApi {
  ParentApi(this.client);
  final ApiClient client;

  /// SMS login, step 1. The answer is the same whether or not the number is
  /// a guardian's, so it never says if one is registered.
  Future<Map<String, dynamic>> requestSmsCode(String phone) =>
      client.post('/parent/auth/sms/request', body: {'phone': phone});
  /// SMS login, step 2: the number plus the 5-digit code.
  Future<Map<String, dynamic>> loginWithSms(String phone, String code) =>
      client.post('/parent/auth/login/sms', body: {'phone': phone, 'code': code});
  Future<void> logout() => client.post('/parent/auth/revoke');

  /// Passkey login, step 1: WebAuthn request options and a challenge id.
  Future<Map<String, dynamic>> passkeyLoginOptions() =>
      client.post('/parent/auth/passkey/options', body: <String, dynamic>{});
  /// Passkey login, step 2: the signed assertion.
  Future<Map<String, dynamic>> loginWithPasskey(String challengeId, Map<String, dynamic> response) =>
      client.post('/parent/auth/login/passkey', body: {'challenge_id': challengeId, 'response': response});

  /// The logged-in account's passkeys.
  Future<Map<String, dynamic>> passkeys() => client.get('/parent/auth/passkeys');
  /// Adding a passkey, step 1: WebAuthn creation options.
  Future<Map<String, dynamic>> passkeyRegistrationOptions() =>
      client.post('/parent/auth/passkeys/options');
  /// Adding a passkey, step 2. Without a name the server names it after the device.
  Future<Map<String, dynamic>> addPasskey(Map<String, dynamic> response) =>
      client.post('/parent/auth/passkeys', body: {'response': response});
  Future<void> deletePasskey(int id) => client.delete('/parent/auth/passkeys/$id');

  Future<Map<String, dynamic>> children() => client.get('/parent/persons/accessible');

  Future<Map<String, dynamic>> schedule(int personId, String date) =>
      client.get('/parent/schedule', {'person_id': personId, 'date': date});

  Future<Map<String, dynamic>> attendance(int personId, Map<String, Object?> params) =>
      client.get('/parent/attendance', {'person_id': personId, ...params});
  Future<Map<String, dynamic>> grades(int personId, Map<String, Object?> params) =>
      client.get('/parent/grades', {'person_id': personId, ...params});

  Future<Map<String, dynamic>> points(int personId, Map<String, Object?> params) =>
      client.get('/parent/points', {'person_id': personId, ...params});
  /// The Dombit dollars and what changed them.
  Future<Map<String, dynamic>> dollars(int personId, String language, int limit) =>
      client.get('/parent/points/dollars', {'person_id': personId, 'language': language, 'limit': limit});
  Future<Map<String, dynamic>> pointsProgress(int personId) =>
      client.get('/parent/points/progress', {'person_id': personId});
  Future<Map<String, dynamic>> ranking(int personId, String from, String to) =>
      client.get('/parent/ranking',
          {'person_id': personId, 'start_date': from, 'end_date': to});

  Future<Map<String, dynamic>> exams(int personId) =>
      client.get('/parent/exams', {'person_id': personId});
  Future<Map<String, dynamic>> examRanking(int personId, int examId) =>
      client.get('/parent/exams/ranking', {'person_id': personId, 'exam_id': examId});

  Future<Map<String, dynamic>> calendar(int personId, String from, String to) =>
      client.get('/parent/calendar', {'person_id': personId, 'from': from, 'to': to});

  /// The published menu of the week starting [monday], for the child's branch.
  Future<Map<String, dynamic>> menu(int personId, String monday) =>
      client.get('/parent/menu', {'person_id': personId, 'week': monday});

  /// Homework set or due between [from] and [to].
  Future<Map<String, dynamic>> homework(int personId, String from, String to) =>
      client.get('/parent/homework', {'person_id': personId, 'from': from, 'to': to});
  /// Turnstile passes by day: arrived, left.
  Future<Map<String, dynamic>> gate(int personId, String from, String to) =>
      client.get('/parent/gate', {'person_id': personId, 'from': from, 'to': to});
  Future<Map<String, dynamic>> summary(int personId, String from, String to) =>
      client.get('/parent/summary', {'person_id': personId, 'from': from, 'to': to});

  Future<Map<String, dynamic>> absences(int personId) =>
      client.get('/parent/absences', {'person_id': personId});
  Future<Map<String, dynamic>> reportAbsence(int personId, Map<String, Object?> body) =>
      client.post('/parent/absences', body: body, query: {'person_id': personId});
  Future<void> cancelAbsence(int personId, int id) =>
      client.delete('/parent/absences/$id', query: {'person_id': personId});

  /// `enabled` is false until the school turns tuition on.
  Future<Map<String, dynamic>> invoices(int personId) =>
      client.get('/parent/invoices', {'person_id': personId});

  /// `ok`, `warned` or `locked`, and what is owed. Open while locked.
  Future<Map<String, dynamic>> paymentStatus(int personId) =>
      client.get('/parent/payment-status', {'person_id': personId});

  /// One chat per child, with the class's homeroom teachers.
  Future<Map<String, dynamic>> chatThreads() => client.get('/parent/chat/threads');
  Future<Map<String, dynamic>> chatMessages(int personId, {int? beforeId, int? afterId}) => client.get(
      '/parent/chat/messages', {'person_id': personId, 'limit': 50, 'before_id': beforeId, 'after_id': afterId});
  /// Sending again with the same [clientId] never makes a second message.
  Future<Map<String, dynamic>> sendChatMessage(int personId, String clientId, String body) => client.post(
      '/parent/chat/messages', body: {'client_id': clientId, 'body': body}, query: {'person_id': personId});
  Future<Map<String, dynamic>> sendChatPhoto(int personId, String clientId, Uint8List photo) => client.post(
      '/parent/chat/photos',
      body: FormData.fromMap({'client_id': clientId, 'file': MultipartFile.fromBytes(photo, filename: 'photo.jpg')}),
      query: {'person_id': personId});
  Future<Uint8List> chatPhoto(int personId, int messageId) =>
      client.bytes('/parent/chat/photos/$messageId', {'person_id': personId});
  Future<void> markChatRead(int personId, int lastMessageId) => client.post('/parent/chat/read',
      body: {'last_message_id': lastMessageId}, query: {'person_id': personId});
  Future<void> muteChat(int personId, bool muted) =>
      client.patch('/parent/chat/mute', body: {'muted': muted}, query: {'person_id': personId});

  Future<Map<String, dynamic>> notifications(int personId) =>
      client.get('/parent/notifications', {'person_id': personId, 'page': 1, 'limit': 30});
  Future<Map<String, dynamic>> unreadCount(int personId) =>
      client.get('/parent/notifications/unread-count', {'person_id': personId});
  Future<void> markRead(int personId, int id) =>
      client.patch('/parent/notifications/$id/read', query: {'person_id': personId});
  Future<void> markAllRead(int personId) => client
      .post('/parent/notifications/read-all', query: {'person_id': personId});

  /// Pushes for [personId] go to this device, in [language], except the
  /// [mutedTypes] (the phone's whole list). `person_id` goes in the query.
  /// The server's row comes back; it has `muted_types` once the server
  /// knows about muting.
  Future<Map<String, dynamic>> registerDeviceToken(
    int personId,
    String token,
    String platform, {
    String? language,
    List<String>? mutedTypes,
    String? digest,
    bool? draws,
  }) =>
      client.post(
        '/parent/notifications/device-token',
        body: {
          'token': token,
          'platform': platform,
          'language': ?language,
          'muted_types': ?mutedTypes,
          'digest': ?digest,
          'draws': ?draws,
        },
        query: {'person_id': personId},
      );

  /// Stops pushes to this device for every child of the account.
  Future<void> unregisterDeviceToken(String token) =>
      client.delete('/parent/notifications/device-token', body: {'token': token});
}
