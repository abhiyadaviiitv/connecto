import 'dart:async';

import 'package:connecto_mobile/notifications/device_notifications.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'device registration is restored after sign-out without another prompt',
    () async {
      final messaging = _Messaging();
      final writes = <(String, String, bool)>[];
      final notifications = DeviceNotifications.testing(
        () => messaging,
        (brand, installation, active) async =>
            writes.add((brand, installation, active)),
      );
      const brand = 'demo_brand_a';
      final state = ScaffoldMessengerState();
      try {
        await notifications.restore(brand, state);
        expect(writes, isEmpty);
        await notifications.enable(brand, state);
        await notifications.stop();
        await notifications.restore(brand, state);
        await notifications.restore(brand, state);
        expect(writes, [
          (brand, 'test-installation', true),
          (brand, 'test-installation', false),
          (brand, 'test-installation', true),
        ]);
        expect(messaging.prompts, 1);
        expect(messaging.registrations, 2);
      } finally {
        await notifications.stop();
        await messaging.installations.close();
      }
    },
  );
}

class _Messaging extends Fake implements FirebaseMessaging {
  final installations = StreamController<String>.broadcast();
  var _authorized = false;
  var prompts = 0;
  var registrations = 0;

  @override
  Stream<String> get onRegistered => installations.stream;

  @override
  Future<NotificationSettings> getNotificationSettings() async => _Settings(
    _authorized ? AuthorizationStatus.authorized : AuthorizationStatus.denied,
  );

  @override
  Future<NotificationSettings> requestPermission({
    bool alert = true,
    bool announcement = false,
    bool badge = true,
    bool carPlay = false,
    bool criticalAlert = false,
    bool provisional = false,
    bool sound = true,
    bool providesAppNotificationSettings = false,
  }) async {
    prompts++;
    _authorized = true;
    return getNotificationSettings();
  }

  @override
  Future<void> register({
    String? vapidKey,
    String? serviceWorkerScriptPath,
  }) async {
    registrations++;
    installations.add('test-installation');
  }

  @override
  Future<void> unregister() async {}
}

class _Settings extends Fake implements NotificationSettings {
  _Settings(this.authorizationStatus);

  @override
  final AuthorizationStatus authorizationStatus;
}
