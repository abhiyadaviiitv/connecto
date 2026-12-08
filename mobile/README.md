# Connecto mobile

The Flutter entry point has separate customer and host navigation previews and shared brand themes. Role previews only affect local navigation.

The Android runner is included. With Flutter and the Android SDK installed, run these commands from this folder.

```sh
flutter pub get
flutter analyze
flutter run
```

Use `--dart-define=CONNECTO_BRAND=demo_b` or `demo_c` to preview a second brand. For iOS, use a Mac with Xcode and generate its runner with `flutter create --platforms=ios --project-name=connecto_mobile --empty .`.

## Email sign-up and sign-in

Enable Email/Password in the same Firebase project the backend verifies. Start Next.js with the project ID and server credentials configured. Launch the Android emulator app with the project's Firebase Web API key and the backend origin:

```sh
flutter run -d emulator-5554 --dart-define=FIREBASE_WEB_API_KEY=<firebase-web-api-key> --dart-define=CONNECTO_API_ORIGIN=http://10.0.2.2:3000
```

On a physical Android phone, use a trusted HTTPS backend or run `adb reverse tcp:3000 tcp:3000` and use `http://127.0.0.1:3000` for a debug build. Open **Sign in or create an account**, create an account, click its email verification link, and sign in. A new verified identity reaches the onboarding screen. A linked active customer or host reaches the corresponding app navigation. The email flow uses the ID token for the account lookup. The native providers sign out of Firebase after their lookup.

## Android phone OTP and Google Sign-In

In the same Firebase development project, enable **Phone** and **Google** in Authentication. Register the Android app as `com.example.connecto_mobile` and add the debug signing SHA-1 and SHA-256 from the Android Gradle `signingReport` task. Configure a fictional phone number and verification code in Firebase for testing. For Google, use the OAuth **Web client ID** from the same project. Use a physical Android phone or an emulator with Google Play services.

```sh
flutter run -d emulator-5554 --dart-define=CONNECTO_API_ORIGIN=http://10.0.2.2:3000 --dart-define=FIREBASE_WEB_API_KEY=<web-api-key> --dart-define=FIREBASE_ANDROID_API_KEY=<android-api-key> --dart-define=FIREBASE_ANDROID_APP_ID=<android-app-id> --dart-define=FIREBASE_PROJECT_ID=<project-id> --dart-define=FIREBASE_MESSAGING_SENDER_ID=<sender-id> --dart-define=GOOGLE_WEB_CLIENT_ID=<web-oauth-client-id>
```

Use the Android client API key and app ID shown in the Firebase Android registration. The project number is the messaging sender ID. The backend continues to verify every provider's Firebase ID token and resolve the app role from MongoDB. New identities go to onboarding. The Android provider controls and the local call worker are ready for integration verification once the provider settings are in place.

## Day 3 two-device video test

Use an Agora test project and one channel. Obtain short-lived RTC tokens for UID `101` (sender) and UID `102` (receiver). The debug test build opens **Video track test** directly. Enter the same App ID and channel on each device, along with its matching token. Keep the App Certificate on the server or in the Agora console.

Check the Flutter toolchain and list the attached phones.

```sh
flutter doctor
flutter devices
flutter analyze
```

Run a debug build on both devices. Use each device ID from `flutter devices`. An Android emulator can serve as the receiver for the synthetic test.

```sh
flutter run -d <device-id> --dart-define=CONNECTO_RTC_PROBE=true
```

1. Open **Video track test** on both phones. Paste the token for UID `102` and tap **Receive** on the first phone. Paste the token for UID `101` and tap **Send** on the second.
2. Look for a moving white bar on a black background on the receiver. The sender generates I420 frames at 10 fps and publishes only the custom video track. Camera and microphone publishing are disabled.
3. Leave and rejoin, swap device roles with the matching tokens, and check both Android-to-iOS and iOS-to-Android. If the bar freezes or disappears, record the device, OS, steps, and SDK error.

The separate camera blur prototype is pending live verification.
