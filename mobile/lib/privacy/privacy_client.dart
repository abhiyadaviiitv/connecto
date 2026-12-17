import 'dart:convert';

import 'package:http/http.dart' as http;

import '../auth/auth_client.dart';
import '../auth/native_providers.dart';

class PrivacyClient {
  PrivacyClient(this._http);

  final http.Client _http;

  Future<({String locale, String? deletionStatus})> load({
    String? locale,
    bool deletion = false,
  }) async {
    final auth = await NativeProviders.auth();
    final token = await auth.currentUser?.getIdToken();
    if (token == null) throw const SignInFailure('Sign in to manage privacy.');
    final uri = AuthClient.endpoint('/api/account/privacy');
    final headers = {'Authorization': 'Bearer $token'};
    final response =
        await (locale != null
                ? _http.patch(
                    uri,
                    headers: {...headers, 'Content-Type': 'application/json'},
                    body: jsonEncode({'locale': locale}),
                  )
                : deletion
                ? _http.post(uri, headers: headers)
                : _http.get(uri, headers: headers))
            .timeout(const Duration(seconds: 10));
    if (response.statusCode != 200) throw const FormatException();
    final data = jsonDecode(response.body) as Map<String, dynamic>;
    return (
      locale: data['locale'] as String,
      deletionStatus:
          (data['deletion'] as Map<String, dynamic>?)?['status'] as String?,
    );
  }
}
