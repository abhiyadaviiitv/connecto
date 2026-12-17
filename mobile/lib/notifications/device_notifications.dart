import 'dart:async';
import 'dart:convert';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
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
  static String brandFor(List<String> brandIds) =>
      AuthClient.endpoint('/api/notifications/devices')
          .queryParameters['brand'] ??
      brandIds.first;

  Future<void> enable(String brand, ScaffoldMessengerState messenger) =>
      _serialize(() => _start(brand, messenger, prompt: true));

  Future<void> restore(String brand, ScaffoldMessengerState messenger) =>
      _serialize(() => _start(brand, messenger, prompt: false));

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
      settings = await messaging.requestPermission();
    }
    if (settings.authorizationStatus != AuthorizationStatus.authorized) {
      if (prompt) {
        throw const SignInFailure('Allow notifications in Android settings.');
      }
      return;
    }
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

class DeviceNotificationsButton extends StatefulWidget {
  const DeviceNotificationsButton({required this.brandIds, super.key});

  final List<String> brandIds;

  @override
  State<DeviceNotificationsButton> createState() =>
      _DeviceNotificationsButtonState();
}

class _DeviceNotificationsButtonState extends State<DeviceNotificationsButton> {
  static const _android = MethodChannel('connecto/incoming_calls');
  bool _busy = false;

  Future<void> _enable() async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    String message;
    var showSettings = false;
    try {
      await DeviceNotifications.instance.enable(
        DeviceNotifications.brandFor(widget.brandIds),
        messenger,
      );
      showSettings = await _android.invokeMethod<bool>('canPopUp') != true;
      message = showSettings
          ? 'Allow incoming calls to pop up in Android notification settings.'
          : 'Device notifications enabled.';
    } on SignInFailure catch (error) {
      message = error.message;
      showSettings = message == 'Allow notifications in Android settings.';
    } catch (_) {
      message = 'Could not enable device notifications. Try again.';
    }
    if (!mounted) return;
    setState(() => _busy = false);
    messenger.showSnackBar(
      SnackBar(
        content: Text(message),
        action: showSettings
            ? SnackBarAction(
                label: 'Settings',
                onPressed: () => _android.invokeMethod<void>('openSettings'),
              )
            : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: 'Enable device notifications',
    onPressed: _busy || widget.brandIds.isEmpty ? null : _enable,
    icon: const Icon(Icons.notifications_outlined),
  );
}
