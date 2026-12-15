import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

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

class ThreadMessage {
  ThreadMessage.fromJson(Map<String, dynamic> json)
    : id = json['id'] as String,
      sequence = json['sequence'] as int,
      mine = json['mine'] as bool,
      text = json['text'] as String?,
      clientMessageId = json['clientMessageId'] as String?;

  final String id;
  final int sequence;
  final bool mine;
  final String? text, clientMessageId;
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

  String _thread(String id) => '/api/conversations/${Uri.encodeComponent(id)}';

  Future<({List<ThreadMessage> messages, bool ended, int? nextBefore})>
  messages(String id, {int? before}) async {
    final data = await _request(
      'GET',
      '${_thread(id)}/messages',
      null,
      before == null ? null : {'before': '$before'},
    );
    return (
      messages: (data['messages'] as List)
          .cast<Map<String, dynamic>>()
          .map(ThreadMessage.fromJson)
          .toList(),
      ended: data['endedAt'] != null,
      nextBefore: data['nextBefore'] as int?,
    );
  }

  Future<ThreadMessage> send(String id, Map<String, String> body) async =>
      ThreadMessage.fromJson(
        await _request('POST', '${_thread(id)}/messages', body),
      );

  Future<void> end(String id) async {
    await _request('PATCH', _thread(id), {'action': 'end'});
  }

  Future<Uint8List> image(String id, String messageId) async {
    final response = await _response('GET', '${_thread(id)}/messages', null, {
      'image': messageId,
    });
    if (response.statusCode != 200)
      throw const SignInFailure('Could not load the image.');
    return response.bodyBytes;
  }

  Future<Map<String, dynamic>> _request(
    String method,
    String path, [
    Map<String, String>? body,
    Map<String, String>? query,
  ]) async {
    final response = await _response(method, path, body, query);
    final data = jsonDecode(response.body) as Map<String, dynamic>;
    if (response.statusCode >= 200 && response.statusCode < 300) return data;
    final error = data['error'];
    throw SignInFailure(
      error is Map && error['message'] is String
          ? error['message'] as String
          : 'The chat request failed.',
    );
  }

  Future<http.Response> _response(
    String method,
    String path,
    Map<String, String>? body,
    Map<String, String>? query,
  ) async {
    final auth = await NativeProviders.auth();
    final token = await auth.currentUser?.getIdToken();
    if (token == null) throw const SignInFailure('Sign in again to use chat.');
    final request = http.Request(
      method,
      AuthClient.endpoint(path).replace(queryParameters: query),
    );
    request.headers['Authorization'] = 'Bearer $token';
    if (body != null) {
      request.headers['Content-Type'] = 'application/json';
      request.body = jsonEncode(body);
    }
    try {
      return await _http
          .send(request)
          .then(http.Response.fromStream)
          .timeout(Duration(seconds: method == 'POST' ? 55 : 35));
    } on TimeoutException {
      throw SignInFailure(
        method == 'POST'
            ? 'The send is taking too long. Retry to check the same message.'
            : 'The chat server is taking too long. Try again.',
      );
    }
  }
}
