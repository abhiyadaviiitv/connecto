import 'dart:convert';

import 'package:http/http.dart' as http;

import '../auth/auth_client.dart';
import '../auth/native_providers.dart';

class ChatConversation {
  ChatConversation.fromJson(Map<String, dynamic> json)
    : id = json['id'] as String,
      peerDisplayName = json['peerDisplayName'] as String? ?? 'Connecto member';

  final String id;
  final String peerDisplayName;
}

class ChatCredentials {
  ChatCredentials.fromJson(Map<String, dynamic> json)
    : appId = json['appId'] as String,
      userId = json['userId'] as String,
      peerUserId = json['peerUserId'] as String,
      token = json['token'] as String,
      expiresAt = DateTime.parse(json['expiresAt'] as String);

  final String appId, userId, peerUserId, token;
  final DateTime expiresAt;
}

class ChatApi {
  ChatApi(this._http);
  final http.Client _http;

  Future<List<ChatConversation>> list() async {
    final data = await _request('GET', '/api/conversations');
    return (data['conversations'] as List)
        .cast<Map<String, dynamic>>()
        .map(ChatConversation.fromJson)
        .toList();
  }

  Future<ChatConversation> open(String brandId, String hostId) async =>
      ChatConversation.fromJson(
        await _request('POST', '/api/conversations', {
          'brandId': brandId,
          'hostId': hostId,
        }),
      );

  Future<ChatCredentials> credentials(
    String conversationId,
  ) async => ChatCredentials.fromJson(
    await _request(
      'POST',
      '/api/conversations/${Uri.encodeComponent(conversationId)}/agora-token',
    ),
  );

  Future<Map<String, dynamic>> _request(
    String method,
    String path, [
    Map<String, String>? body,
  ]) async {
    final auth = await NativeProviders.auth();
    final token = await auth.currentUser?.getIdToken();
    if (token == null) throw const SignInFailure('Sign in again to use chat.');
    final request = http.Request(method, AuthClient.endpoint(path));
    request.headers['Authorization'] = 'Bearer $token';
    if (body != null) {
      request.headers['Content-Type'] = 'application/json';
      request.body = jsonEncode(body);
    }
    final response = await _http
        .send(request)
        .then(http.Response.fromStream)
        .timeout(const Duration(seconds: 15));
    final data = jsonDecode(response.body) as Map<String, dynamic>;
    if (response.statusCode >= 200 && response.statusCode < 300) return data;
    final error = data['error'];
    throw SignInFailure(
      error is Map && error['message'] is String
          ? error['message'] as String
          : 'The chat request failed.',
    );
  }
}
