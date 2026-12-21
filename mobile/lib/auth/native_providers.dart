import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/services.dart' show PlatformException, appFlavor;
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
    final isIOS = !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;
    if (!isIOS && !available) {
      throw const SignInFailure(
        'Firebase sign-in is available on Android and iOS.',
      );
    }
    try {
      return await (_firebase ??= _initialize(isIOS: isIOS));
    } catch (_) {
      _firebase = null;
      rethrow;
    }
  }

  static Future<FirebaseAuth> _initialize({required bool isIOS}) async {
    final hasOverride =
        !isIOS &&
        [
          _firebaseKey,
          _appId,
          _projectId,
          _senderId,
        ].every((value) => value.isNotEmpty);
    try {
      final app = await Firebase.initializeApp(
        options: hasOverride
            ? const FirebaseOptions(
                apiKey: _firebaseKey,
                appId: _appId,
                messagingSenderId: _senderId,
                projectId: _projectId,
              )
            : null,
      );
      return FirebaseAuth.instanceFor(app: app);
    } on PlatformException {
      final flavor = appFlavor ?? 'brandA';
      throw SignInFailure(
        isIOS
            ? 'Add GoogleService-Info.plist to the iOS Runner target.'
            : 'Firebase is missing for this build. Add the matching config to android/app/src/$flavor/google-services.json and rebuild.',
      );
    }
  }

  static Future<SignedInAccount> google(AuthClient client) async {
    await auth();
    final google = GoogleSignIn.instance;
    try {
      await (_google ??= google.initialize(
        serverClientId: _googleClientId.isEmpty ? null : _googleClientId,
      ));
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
    } catch (_) {
      await firebase.signOut();
      rethrow;
    }
  }

  static Future<void> signUp(
    String email,
    String password, {
    required String displayName,
  }) async {
    final firebase = await auth();
    try {
      final result = await firebase.createUserWithEmailAndPassword(
        email: email,
        password: password,
      );
      try {
        await result.user!.updateDisplayName(displayName);
        await result.user!.sendEmailVerification();
      } on FirebaseAuthException {
        throw const SignInFailure(
          'Account created, but setup or email verification could not be completed.',
        );
      } finally {
        await firebase.signOut();
      }
    } on FirebaseAuthException catch (error) {
      throw _emailFailure(error, creating: true);
    }
  }

  static Future<void> resetPassword(String email) async {
    final firebase = await auth();
    try {
      await firebase.sendPasswordResetEmail(email: email);
    } on FirebaseAuthException catch (error) {
      if (error.code != 'user-not-found')
        throw _emailFailure(error, creating: false);
    }
  }

  static Future<SignedInAccount> signIn(
    AuthClient client,
    String email,
    String password,
  ) async {
    try {
      return await exchange(
        EmailAuthProvider.credential(email: email, password: password),
        client,
      );
    } on FirebaseAuthException catch (error) {
      throw _emailFailure(error, creating: false);
    }
  }

  static SignInFailure _emailFailure(
    FirebaseAuthException error, {
    required bool creating,
  }) => SignInFailure(switch (error.code) {
    'weak-password' => 'Use a stronger password.',
    'email-already-in-use' =>
      'This email already has an account. Try signing in.',
    'operation-not-allowed' =>
      'Email sign-in is unavailable for this Firebase project.',
    'too-many-requests' => 'Too many attempts. Try again later.',
    'network-request-failed' => 'Connection failed. Try again.',
    _ =>
      creating
          ? 'Could not create the account. Check your email and password.'
          : 'Could not sign in. Check your email and password.',
  });
}
