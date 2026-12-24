import 'dart:async';
import 'dart:convert';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../auth/auth_client.dart';
import '../auth/native_providers.dart';

class DeviceNotifications {
  DeviceNotifications._(this._messaging, this._updateDevice);

  @visibleForTesting
  DeviceNotifications.testing(this._messaging, this._updateDevice);

  static final instance = DeviceNotifications._(
    () => FirebaseMessaging.instance,
    _send,
  );

  final FirebaseMessaging Function() _messaging;

  final Future<void> Function(String brand, String installation, bool active)
  _updateDevice;

  StreamSubscription<String>? _registration;
  StreamSubscription<RemoteMessage>? _messages;
  Future<void> _pending = Future.value();
  Future<void> _lifecycle = Future.value();
  String? _installation;
  String? _brand;
  bool _stopping = false;
  bool _permissionRequested = false;
  static String brandFor(List<String> brandIds) =>
      AuthClient.endpoint('/api/notifications/devices')
          .queryParameters['brand'] ??
      brandIds.first;

  Future<void> startAutomatically(
    String brand,
    ScaffoldMessengerState messenger,
  ) =>
      _serialize(() => _start(brand, messenger, prompt: !_permissionRequested));

  Future<void> stop() => _serialize(_stop);

  Future<void> _serialize(Future<void> Function() change) {
    final next = _lifecycle.then((_) => change());
    _lifecycle = next.catchError((Object _) {});
    return next;
  }

  Future<void> _start(
    String brand,
    ScaffoldMessengerState messenger, {
    required bool prompt,
  }) async {
    final messaging = _messaging();
    var settings = await messaging.getNotificationSettings();
    if (settings.authorizationStatus != AuthorizationStatus.authorized &&
        prompt) {
      _permissionRequested = true;
      settings = await messaging.requestPermission();
    }
    if (settings.authorizationStatus != AuthorizationStatus.authorized) return;
    if (_brand == brand && _installation != null) return;
    if (_brand != null) await _stop();

    _brand = brand;
    final registered = Completer<void>();
    _registration = messaging.onRegistered.listen((installation) {
      if (_stopping) return;
      _pending = _pending.then((_) async {
        try {
          final previous = _installation;
          if (previous != null && previous != installation) {
            await _updateDevice(brand, previous, false);
          }
          _installation = installation;
          await _updateDevice(brand, installation, true);
          if (!registered.isCompleted) registered.complete();
        } catch (error, stack) {
          if (!registered.isCompleted) registered.completeError(error, stack);
        }
      });
    });
    _messages = FirebaseMessaging.onMessage.listen((message) {
      if (const [
        'incoming_call',
        'new_message',
      ].contains(message.data['event']))
        return;
      final title = message.notification?.title;
      if (title != null && messenger.mounted) {
        messenger.showSnackBar(SnackBar(content: Text(title)));
      }
    });
    try {
      await Future.wait([
        messaging.register(),
        registered.future.timeout(const Duration(seconds: 20)),
      ], eagerError: true);
    } catch (_) {
      await _stop();
      rethrow;
    }
  }

  Future<void> _stop() async {
    _stopping = true;
    try {
      await _registration?.cancel();
      await _messages?.cancel();
      await _pending;
      final brand = _brand;
      final installation = _installation;
      if (brand == null) return;
      try {
        if (installation != null)
          await _updateDevice(brand, installation, false);
      } finally {
        await _messaging().unregister();
      }
    } catch (_) {
      // Notification cleanup must not prevent sign-out.
    } finally {
      _registration = null;
      _messages = null;
      _brand = null;
      _installation = null;
      _stopping = false;
    }
  }

  static Future<void> _send(
    String brand,
    String installation,
    bool active,
  ) async {
    final auth = await NativeProviders.auth();
    final token = await auth.currentUser?.getIdToken();
    if (token == null)
      throw const SignInFailure('Sign in again to enable notifications.');
    final response = await http
        .put(
          AuthClient.endpoint('/api/notifications/devices'),
          headers: {
            'Authorization': 'Bearer $token',
            'Content-Type': 'application/json',
          },
          body: jsonEncode({
            'installationId': installation,
            'brandId': brand,
            'active': active,
            'callActions': true,
          }),
        )
        .timeout(const Duration(seconds: 8));
    if (response.statusCode != 204) {
      throw const SignInFailure('Could not update device notifications.');
    }
  }
}
