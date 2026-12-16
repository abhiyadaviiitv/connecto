import 'dart:async';
import 'dart:convert';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import '../auth/auth_client.dart';
import '../auth/native_providers.dart';

class DeviceNotifications {
  DeviceNotifications._();

  static final instance = DeviceNotifications._();

  StreamSubscription<String>? _registration;
  StreamSubscription<RemoteMessage>? _messages;
  Future<void> _pending = Future.value();
  String? _installation;
  String? _brand;
  bool _stopping = false;
  int _generation = 0;

  Future<void> enable(String brand, ScaffoldMessengerState messenger) async {
    await stop();
    final generation = _generation;
    final messaging = FirebaseMessaging.instance;
    final settings = await messaging.requestPermission();
    if (generation != _generation) return;
    if (settings.authorizationStatus != AuthorizationStatus.authorized) {
      throw const SignInFailure('Allow notifications in Android settings.');
    }

    _brand = brand;
    final registered = Completer<void>();
    _registration = messaging.onRegistered.listen((installation) {
      if (_stopping) return;
      _pending = _pending.then((_) async {
        try {
          final previous = _installation;
          if (previous != null && previous != installation) {
            await _send(brand, previous, false);
          }
          _installation = installation;
          await _send(brand, installation, true);
          if (!registered.isCompleted) registered.complete();
        } catch (error, stack) {
          if (!registered.isCompleted) registered.completeError(error, stack);
        }
      });
    });
    _messages = FirebaseMessaging.onMessage.listen((message) {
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
      if (generation == _generation) await stop();
      rethrow;
    }
  }

  Future<void> stop() async {
    _generation++;
    _stopping = true;
    try {
      await _registration?.cancel();
      await _messages?.cancel();
      await _pending;
      final brand = _brand;
      final installation = _installation;
      if (brand == null) return;
      try {
        if (installation != null) await _send(brand, installation, false);
      } finally {
        await FirebaseMessaging.instance.unregister();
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

  Future<void> _send(String brand, String installation, bool active) async {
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
  bool _busy = false;

  Future<void> _enable() async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    String message;
    try {
      await DeviceNotifications.instance.enable(
        widget.brandIds.first,
        messenger,
      );
      message = 'Device notifications enabled.';
    } on SignInFailure catch (error) {
      message = error.message;
    } catch (_) {
      message = 'Could not enable device notifications. Try again.';
    }
    if (!mounted) return;
    setState(() => _busy = false);
    messenger.showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: 'Enable device notifications',
    onPressed: _busy || widget.brandIds.isEmpty ? null : _enable,
    icon: const Icon(Icons.notifications_outlined),
  );
}
