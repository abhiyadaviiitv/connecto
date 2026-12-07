import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';

import 'auth_client.dart';

class NativeProviders {
  static const _firebaseKey = String.fromEnvironment(
    'FIREBASE_ANDROID_API_KEY',
  );
  static const _appId = String.fromEnvironment('FIREBASE_ANDROID_APP_ID');
  static const _projectId = String.fromEnvironment('FIREBASE_PROJECT_ID');
  static const _senderId = String.fromEnvironment(
    'FIREBASE_MESSAGING_SENDER_ID',
  );
  static const _googleClientId = String.fromEnvironment('GOOGLE_WEB_CLIENT_ID');
  static Future<FirebaseAuth>? _firebase;
  static Future<void>? _google;

  static bool get available =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  static Future<FirebaseAuth> auth() async {
    if (!available ||
        [
          _firebaseKey,
          _appId,
          _projectId,
          _senderId,
        ].any((value) => value.isEmpty)) {
      throw const SignInFailure(
        'Configure the Android Firebase app to use this sign-in method.',
      );
    }
    try {
      return await (_firebase ??= _initialize());
    } catch (_) {
      _firebase = null;
      rethrow;
    }
  }

  static Future<FirebaseAuth> _initialize() async {
    final app = await Firebase.initializeApp(
      options: const FirebaseOptions(
        apiKey: _firebaseKey,
        appId: _appId,
        messagingSenderId: _senderId,
        projectId: _projectId,
      ),
    );
    return FirebaseAuth.instanceFor(app: app);
  }

  static Future<SignedInAccount> google(AuthClient client) async {
    if (_googleClientId.isEmpty) {
      throw const SignInFailure(
        'Configure GOOGLE_WEB_CLIENT_ID to use Google Sign-In.',
      );
    }
    await auth();
    final google = GoogleSignIn.instance;
    try {
      await (_google ??= google.initialize(serverClientId: _googleClientId));
    } catch (_) {
      _google = null;
      rethrow;
    }
    try {
      final account = await google.authenticate();
      final idToken = account.authentication.idToken;
      if (idToken == null) {
        throw const SignInFailure('Google did not return an ID token.');
      }
      return await exchange(
        GoogleAuthProvider.credential(idToken: idToken),
        client,
      );
    } on GoogleSignInException catch (error) {
      if (error.code == GoogleSignInExceptionCode.canceled) {
        throw const SignInFailure('Google Sign-In was canceled.');
      }
      throw const SignInFailure(
        'Google Sign-In failed. Check the Android OAuth configuration.',
      );
    }
  }

  static Future<SignedInAccount> exchange(
    AuthCredential credential,
    AuthClient client,
  ) async {
    final firebase = await auth();
    final result = await firebase.signInWithCredential(credential);
    try {
      final token = await result.user?.getIdToken();
      if (token == null)
        throw const SignInFailure('Firebase did not return an ID token.');
      return await client.resolveIdentity(token);
    } finally {
      await firebase.signOut();
    }
  }
}
