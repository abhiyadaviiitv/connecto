# Connecto mobile

The Flutter entry point has separate customer and host navigation previews and shared brand themes. Role previews only affect local navigation.

The Android runner is included. With Flutter and the Android SDK installed, run these commands from this folder.

```sh
flutter pub get
flutter analyze
flutter run
```

Android defaults to `brandA`. Use `flutter run --flavor brandB` or `flutter run --flavor brandC` to preview the other variants. The development application IDs are `com.example.connecto_mobile`, `com.example.connecto_mobile.brandb`, and `com.example.connecto_mobile.brandc`, respectively. These builds use the same API origin configuration.

For Firebase sign-in, use the Android configuration for each variant's application ID and debug signing fingerprint. Place each file in `android/app/src/<flavor>/google-services.json`. The existing `android/app/google-services.json` location remains supported for `brandA`. A variant can be built for UI previews without its Firebase configuration.

For iOS, use a Mac with Xcode and generate its runner with `flutter create --platforms=ios --project-name=connecto_mobile --empty .`. iOS schemes, release identifiers, and release artwork require the approved brand specifications.

## Email sign-up and sign-in

Enable Email/Password in the same Firebase project the backend verifies. Put the matching Android `google-services.json` in `android/app` and start Next.js with the project ID and server credentials configured. Android debug builds use port 3000 through ADB forwarding:

```sh
adb -s emulator-5554 reverse tcp:3000 tcp:3000
flutter run -d emulator-5554
```

For a physical Android phone, substitute its device ID in both commands. If the device reconnects, run the forwarding command again. Use `--dart-define=CONNECTO_API_ORIGIN=<url>` to select a different backend. Open **Sign in or create an account**, create an account, click its email verification link, and sign in. A new verified identity reaches the onboarding screen. A linked active customer or host reaches the corresponding app navigation. The email flow uses the ID token for the account lookup. Returning to sign-in signs out of Firebase. The session stays available to refresh tokens for call requests while the signed-in screens are open.

For iOS email sign-in, add the Apple app's `GoogleService-Info.plist` to the Xcode Runner target once the iOS runner exists. Use a backend URL reachable from the device.

## Android phone OTP and Google Sign-In

In the same Firebase development project, enable **Phone** and **Google** in Authentication. Register the Android app as `com.example.connecto_mobile` and add the debug signing SHA-1 and SHA-256 from the Android Gradle `signingReport` task. Configure a fictional phone number and verification code in Firebase for testing. For Google, use the OAuth **Web client ID** from the same project. Use a physical Android phone or an emulator with Google Play services.

```sh
flutter run -d emulator-5554
```

Download a fresh `google-services.json` after enabling Google sign-in so it includes the OAuth client. The backend verifies each provider's Firebase ID token and resolves the app role from MongoDB. New identities go to onboarding.

## Audio calls and Recent

Sign in with linked, active development customer and host accounts. Open **Calls** from the app bar. The host screen refreshes the presence timestamp while it is open in the foreground, for a host whose availability is already online. In a debug build, the customer can enter a test host ID and its audio rate version. Accept within 30 seconds, then join on both devices and test two-way audio, mute, and hang-up.

On the signed-in Customer screen, open **Recent** to view past calls. Pull down to refresh and use **Load more** for older calls.

## Day 3 two-device video test

Use an Agora test project and one channel. Obtain short-lived RTC tokens for UID `101` (sender) and UID `102` (receiver). Select **Video track test** from the debug build's home screen. The same build also offers **Sign in or create an account**. Enter the same App ID and channel on each device, along with its matching token. Keep the App Certificate on the server or in the Agora console.

Check the Flutter toolchain and list the attached phones.

```sh
flutter doctor
flutter devices
flutter analyze
```

The video test is available in debug builds. Use each device ID from `flutter devices`. `--no-resident` leaves the app running independently of the Flutter terminal. An Android emulator can serve as the receiver.

```sh
flutter run --no-resident -d <device-id>
```

1. Open **Video track test** on both phones. Paste the token for UID `102` and tap **Receive** on the first phone. Paste the token for UID `101` and tap **Send** on the second.
2. Look for a moving white bar on a black background on the receiver. The sender generates I420 frames at 10 fps and publishes only the custom video track. Camera and microphone publishing are disabled.
3. Leave and rejoin, swap device roles with the matching tokens, and check both Android-to-iOS and iOS-to-Android. If the bar freezes or disappears, record the device, OS, steps, and SDK error.

## Android masked-video device test

Android debug builds can request a video call from **Calls** once the development host has video availability and an enabled video rate. Grant camera and microphone access on both phones. Verify the remote view during movement and when the face leaves the frame. No raw video track is published. The first Android build downloads the pinned MediaPipe selfie segmentation model and verifies its SHA-256 checksum before packaging.

The encoder targets 15 FPS. Debug logs tagged `Connecto masked video` and `Connecto mask pipeline` report fresh frames and processing times. Compare a physical sender with an emulator sender when investigating stutter. iOS masked video is pending.
