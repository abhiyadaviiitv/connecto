import 'dart:convert';

import 'package:http/http.dart' as http;

import '../auth/auth_client.dart';
import '../auth/native_providers.dart';

class CallFailure implements Exception {
  const CallFailure(this.message);
  final String message;
}

class CallSession {
  CallSession.fromJson(Map<String, dynamic> data)
    : id = data['id'] as String,
      status = data['status'] as String,
      endReason = data['endReason'] as String?,
      service = data['service'] as String,
      callerName = data['callerName'] as String?,
      hostId = data['hostId'] as String?,
      ringingExpiresAt = DateTime.tryParse(
        data['ringingExpiresAt'] as String? ?? '',
      );

  final String id;
  final String status;
  final String? endReason;
  final String service;
  final String? callerName;
  final String? hostId;
  bool get readyToJoin => status == 'accepted' || status == 'connected';
  final DateTime? ringingExpiresAt;
  bool get active =>
      status == 'ringing' || status == 'accepted' || status == 'connected';
}

class RoomCredentials {
  RoomCredentials.fromJson(Map<String, dynamic> data)
    : appId = data['appId'] as String,
      channel = data['channel'] as String,
      uid = data['uid'] as int,
      token = data['token'] as String,
      expiresAt = DateTime.parse(data['expiresAt'] as String);

  final String appId;
  final String channel;
  final int uid;
  final String token;
  final DateTime expiresAt;
}

class CallHistoryEntry {
  CallHistoryEntry.fromJson(Map<String, dynamic> data)
    : id = data['id'] as String,
      hostId = data['hostId'] as String,
      service = data['service'] as String,
      status = data['status'] as String,
      connectedSeconds = (data['connectedSeconds'] as int?) ?? 0,
      createdAt = DateTime.parse(data['createdAt'] as String);

  final String id;
  final String hostId;
  final String service;
  final String status;
  final DateTime createdAt;
  final int connectedSeconds;
}

class CallClient {
  CallClient(this._http);
  final http.Client _http;

  Future<void> refreshHostPresence() async {
    await _send('POST', '/api/hosts/presence');
  }

  Future<CallSession?> activeCall() async {
    final data = await _send('GET', '/api/sessions');
    final call = data['call'];
    return call == null
        ? null
        : CallSession.fromJson(call as Map<String, dynamic>);
  }

  Future<CallSession> getCall(String id) async =>
      CallSession.fromJson(await _send('GET', _path(id)));

  Future<CallSession> create({
    required String hostId,
    required String brandId,
    required String service,
    required int rateVersion,
    required String key,
  }) async => CallSession.fromJson(
    await _send(
      'POST',
      '/api/sessions',
      key: key,
      body: {
        'hostId': hostId,
        'brandId': brandId,
        'service': service,
        'rateVersion': rateVersion,
      },
    ),
  );

  Future<CallSession> act(String id, String action) async =>
      CallSession.fromJson(
        await _send('PATCH', _path(id), body: {'action': action}),
      );

  Future<RoomCredentials> join(String id) async =>
      RoomCredentials.fromJson(await _send('POST', '${_path(id)}/rtc-token'));

  Future<({List<CallHistoryEntry> calls, String? nextCursor})> history({
    String? cursor,
  }) async {
    final data = await _send(
      'GET',
      '/api/sessions/history',
      query: {'limit': '20', if (cursor != null) 'cursor': cursor},
    );
    return (
      calls: (data['calls'] as List)
          .map(
            (call) => CallHistoryEntry.fromJson(call as Map<String, dynamic>),
          )
          .toList(),
      nextCursor: data['nextCursor'] as String?,
    );
  }

  String _path(String id) => '/api/sessions/${Uri.encodeComponent(id)}';

  Future<Map<String, dynamic>> _send(
    String method,
    String path, {
    Map<String, Object>? body,
    String? key,
    Map<String, String>? query,
  }) async {
    final auth = await NativeProviders.auth();
    final token = await auth.currentUser?.getIdToken();
    if (token == null) throw const CallFailure('Sign in again to use calls.');

    final uri = AuthClient.endpoint(path, query: query);
    final request = http.Request(method, uri);
    request.headers['Authorization'] = 'Bearer $token';
    if (key != null) request.headers['Idempotency-Key'] = key;
    if (body != null) {
      request.headers['Content-Type'] = 'application/json';
      request.body = jsonEncode(body);
    }
    final response = await _http
        .send(request)
        .then(http.Response.fromStream)
        .timeout(const Duration(seconds: 12));
    final data = jsonDecode(response.body) as Map<String, dynamic>;
    if (response.statusCode >= 200 && response.statusCode < 300) return data;
    final error = data['error'];
    final message = error is Map<String, dynamic> ? error['message'] : null;
    throw CallFailure(message is String ? message : 'The call request failed.');
  }
}
