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

For iOS, use the checked-in Runner project on a Mac with Xcode. The three development schemes are listed below.

## Email sign-up and sign-in

Enable Email/Password in the same Firebase project the backend verifies. Put the matching Android `google-services.json` in `android/app` and start Next.js with the project ID and server credentials configured. Android debug builds use port 3000 through ADB forwarding:

```sh
adb -s emulator-5554 reverse tcp:3000 tcp:3000
flutter run -d emulator-5554
```

For a physical Android phone, substitute its device ID in both commands. If the device reconnects, run the forwarding command again. Use `--dart-define=CONNECTO_API_ORIGIN=<url>` to select a different backend. Open **Sign in or create an account**, create an account, click its email verification link, and sign in. A new verified identity reaches the onboarding screen. A linked active customer or host reaches the corresponding app navigation. The email flow uses the ID token for the account lookup. Returning to sign-in signs out of Firebase. The session stays available to refresh tokens for call requests while the signed-in screens are open.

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

Use an Agora test project and one channel. Obtain short-lived RTC tokens for UID `101` (sender) and UID `102` (receiver). Launch the standalone debug target below to open the probe directly. Enter the same App ID and channel on each device, along with its matching token. Keep the App Certificate on the server or in the Agora console.

Check the Flutter toolchain and list the attached phones.

```sh
flutter doctor
flutter devices
flutter analyze
```

The video test is available in debug builds. Use each device ID from `flutter devices`. `--no-resident` leaves the app running independently of the Flutter terminal. An Android emulator can serve as the receiver.

```sh
flutter run --debug --no-resident -t lib/rtc/video_track_probe_main.dart -d <device-id>
```

1. Open **Video track test** on both phones. Paste the token for UID `102` and tap **Receive** on the first phone. Paste the token for UID `101` and tap **Send** on the second.
2. Look for a moving white bar on a black background on the receiver. The sender generates I420 frames at 10 fps and publishes only the custom video track. Camera and microphone publishing are disabled.
3. Leave and rejoin, swap device roles with the matching tokens, and check both Android-to-iOS and iOS-to-Android. If the bar freezes or disappears, record the device, OS, steps, and SDK error.

## Android masked-video device test

Android debug builds can request a video call from **Calls** once the development host has video availability and an enabled video rate. Grant camera and microphone access on both phones. Verify the remote view during movement and when the face leaves the frame. No raw video track is published. The first Android build downloads the pinned MediaPipe selfie segmentation model and verifies its SHA-256 checksum before packaging.

The encoder targets 15 FPS. Debug logs tagged `Connecto masked video` and `Connecto mask pipeline` report fresh frames and processing times. Compare a physical sender with an emulator sender when investigating stutter. iOS masked video is pending.

## Day 26 build and signing

| Brand | Android flavor | iOS scheme | iOS development bundle ID |
| --- | --- | --- | --- |
| Connecto | `brandA` | `branda` | `com.example.connectoMobile` |
| Connecto B | `brandB` | `brandb` | `com.example.connectoMobile.brandb` |
| Connecto C | `brandC` | `brandc` | `com.example.connectoMobile.brandc` |

From `mobile`, run `flutter pub get`. On Windows, run each Android check with the corresponding flavor:

```powershell
foreach ($brand in 'brandA', 'brandB', 'brandC') {
    flutter build apk --debug --flavor $brand
    if ($LASTEXITCODE -ne 0) { break }
}
```

For Android release signing, put `storeFile`, `storePassword`, `keyAlias`, and `keyPassword` in the ignored
`android/key.properties` file. Use an absolute keystore path or a path relative to `mobile/android`.
On Windows use forward slashes in the path. Run `flutter build appbundle --release --flavor brandA`,
then repeat for B and C. All variants use the upload key configured for the current build.
Use the approved upload key for each Play Console app. Without local signing settings, release
outputs are unsigned. Use debug APKs for installation without release credentials. To inspect the signing certificates, run
`gradlew.bat :app:signingReport` from `mobile/android` using Java 17 or later, such as Android Studio's bundled Java runtime.

On macOS with Xcode and CocoaPods:

```sh
for brand in branda brandb brandc; do
  flutter build ios --simulator --flavor "$brand" || break
done
```

For device builds, open `ios/Runner.xcworkspace`. Select the scheme and set the Apple development
team for that scheme's Runner build configurations in Signing & Capabilities. Register the final
bundle ID and provisioning profile for each app before running `flutter build ipa --flavor branda`
(or `brandb` or `brandc`). The simulator checks do not require signing.

The Android and iOS IDs above are development identifiers. Release app IDs and signing material
must come from the store accounts. The iOS build setup can be checked in preview mode.
For iOS email sign-in, register the scheme's bundle ID in Firebase and place its plist at
`ios/Firebase/<scheme>/GoogleService-Info.plist`. For example, use
`ios/Firebase/brandb/GoogleService-Info.plist` for Connecto B. The build checks that the plist
matches the bundle ID. Use a backend HTTPS URL reachable from the device via
`--dart-define=CONNECTO_API_ORIGIN=<url>`. Keep local Firebase and signing files out of Git.

## Day 29 store submission checklist

- [ ] Confirm the approved display names, store app IDs, icons, launch artwork, version numbers, and screenshots for all three apps. Use fictional accounts in screenshots and record the approved public HTTPS API origin before signing. [Apple App Review Guidelines](https://developer.apple.com/app-store/review/guidelines/)
- [ ] Build and verify each signed Android App Bundle and iOS archive with the corresponding store account and Firebase registration. Supply iOS provisioning and verify on a physical iPhone before submission. Keep keystores and provisioning material outside Git.
- [ ] Complete data disclosures for each listing. Cover sign-in and identity, camera and microphone, chat and image uploads, payment and payout data, and third-party SDKs. Confirm the in-app deletion path, the external Play deletion page, and what happens to retained records. [Google Play account deletion requirements](https://support.google.com/googleplay/android-developer/answer/13327111) [Apple App Review Guidelines](https://developer.apple.com/app-store/review/guidelines/)
- [ ] Walk through reporting and blocking, abuse handling, reviewer access, and support contact details. Confirm how each store treats wallet top-ups, paid chat, and live one-to-one calls before enabling payment in a release build. [Google Play Developer Program Policy](https://support.google.com/googleplay/android-developer/answer/18977446) [Apple App Review Guidelines](https://developer.apple.com/app-store/review/guidelines/)

## Profile links

Set `--dart-define=CONNECTO_STORE_URL=<approved HTTPS store listing>` to show the Rate Connecto and Copy app link actions. Set `--dart-define=CONNECTO_SUPPORT_EMAIL=<approved support inbox>` to show Contact us. These are public values. Profile balance and transactions come from the signed-in customer's wallet.

Edit Profile bundles the December 8, 2026 [LGD state and district snapshot](https://ramseraph.github.io/opendata/lgd/datasets/). The selector works offline and records the selected district in the existing profile location.
