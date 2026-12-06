# Connecto mobile

The Flutter entry point has separate customer and host navigation previews and shared brand themes. Role previews only affect local navigation.

With Flutter installed, generate the Android and iOS runners from this folder.

```sh
flutter create --platforms=android,ios --project-name=connecto_mobile --empty .
flutter analyze
flutter run
```

Use `--dart-define=CONNECTO_BRAND=demo_b` or `demo_c` to preview a second brand. Build and test iOS on a Mac with Xcode.
