# infobip_mobilemessaging_example

Demonstrates how to use the infobip_mobilemessaging plugin.

## Run on iOS

From this `example` directory, use Flutter 3.44 or newer and an iOS simulator or device:

```bash
flutter config --enable-swift-package-manager
flutter pub get
flutter devices
flutter run -d <device-id>
```

For Xcode, run `flutter build ios --config-only` first, then open `ios/Runner.xcworkspace`. The example uses the plugin in this checkout and Swift Package Manager for iOS. A valid Mobile Messaging application code is required to test push delivery.

## Getting Started

This project is a starting point for a Flutter application.

A few resources to get you started if this is your first Flutter project:

- [Lab: Write your first Flutter app](https://flutter.dev/docs/get-started/codelab)
- [Cookbook: Useful Flutter samples](https://flutter.dev/docs/cookbook)

For help getting started with Flutter, view our
[online documentation](https://flutter.dev/docs), which offers tutorials,
samples, guidance on mobile development, and a full API reference.
