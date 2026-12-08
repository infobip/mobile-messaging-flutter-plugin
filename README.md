# Mobile Messaging SDK plugin for Flutter

Mobile Messaging SDK is designed and developed to easily enable push notification channel in your mobile application. In almost no time of implementation you get push notification in your application and access to the features of [Infobip IP Messaging Platform](https://www.infobip.com/en/products/mobile-app-messaging).
The document describes plugin integration steps for your Flutter project.

* [Requirements](#requirements)
* [Quick start guide](#quick-start-guide)

## Requirements
- Flutter 3.44.0+

- For iOS project:
  - Xcode 16 or newer
  - Minimum deployment target 15.0
  - Enabled Swift Package Manager (SPM)

> ### Notice
> From plugin version 11.0.0 the iOS side of the plugin is integrated **only via Swift Package Manager**. CocoaPods integration is **DEPRECATED** and supported by plugin versions below 11.0.0 only. To migrate, follow the [migration guide](https://github.com/infobip/mobile-messaging-flutter-plugin/wiki/Migration-Guides#migration-from-10x-to-110).

- For Android project:
  - Android Studio
  - Supported API Levels: 23 (Android 6.0 - Marshmallow) - 37 (Android 17)

## Quick start guide

This guide is designed to get you up and running with Mobile Messaging SDK plugin for Flutter

1. Make sure to [setup application at the Infobip portal](https://www.infobip.com/docs/mobile-app-messaging/getting-started#create-and-enable-a-mobile-application-profile), if you haven't already.

2. Add MobileMessaging plugin by running:

```css
flutter pub add 'infobip_mobilemessaging:^11.0.0'
```

3. It will add it to dependencies at `pubspec.yaml`:

  ```yaml
  dependencies:
    infobip_mobilemessaging: '^11.0.0'

  ```

3. Run `flutter pub get` to install plugin

4. Configure platforms

   - **iOS**

       The plugin is integrated via Swift Package Manager (see [Swift Package Manager integration](https://github.com/infobip/mobile-messaging-flutter-plugin/wiki/Swift-Package-Manager-integration)).

       1. Enable Swift Package Manager and resolve the Flutter dependencies:

          ```bash
          flutter config --enable-swift-package-manager
          flutter pub get
          flutter build ios --config-only
          ```

          Flutter adds the plugin through `FlutterGeneratedPluginSwiftPackage`. Keep `ios/Runner.xcworkspace` and open it in Xcode. Set the iOS deployment target to 15.0 or higher. Link the native package's `MobileMessaging` product to **Runner** for the direct import below, using the same package and version as the plugin's `Package.swift`.

       2. In `ios/Runner/AppDelegate.swift`, register plugins in the implicit engine callback, then install the Mobile Messaging delegate so it can receive native push callbacks:

          ```swift
          import Flutter
          import UIKit
          import MobileMessaging

          @main
          @objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
            func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
              GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
              MobileMessagingPluginApplicationDelegate.install()
            }
          }
          ```

          If your app already has this callback, add the install call after plugin registration. For plugin 11.0.0 and later, use a Swift `AppDelegate.swift`; an Objective-C `AppDelegate.m` is not supported. To opt into WebRTCUI, set `INFOBIP_WEBRTCUI_ENABLED=1` in the environment that resolves the Swift packages.

       3. Configure your project to support Push Notification as described in item 2 of [iOS integration quick start guide](https://github.com/infobip/mobile-messaging-sdk-ios#quick-start-guide)
       4. [Integrate Notification Service Extension](https://github.com/infobip/mobile-messaging-flutter-plugin/wiki/Delivery-improvements-and-rich-content-notifications) into your app in order to obtain:
           - more accurate processing of messages and delivery stats
           - support of rich notifications on the lock screen
   - **Android**
       1. Add 'com.google.gms:google-services' to `android/build.gradle` file
        ```groovy
        buildscript {
           ...
           dependencies {
               ...
              //Google Services gradle plugin
              classpath 'com.google.gms:google-services:4.4.1'
           }
        }
        ```
        2. Add `apply plugin: 'com.google.gms.google-services'` at the end of your `android/app/build.gradle` in order to apply [Google Services Gradle Plugin](https://developers.google.com/android/guides/google-services-plugin)
        3. Setup Firebase for your project and add a Firebase configuration file (google-services.json) to the app as described in <a href="https://firebase.google.com/docs/android/setup#add-config-file" target="_blank">`Firebase documentation`</a>. Usually it needs to be added into `android/app` folder.
        
        > ### Notice
        > If you want to provide the Firebase configuration differently, check [Applying Firebase configuration](https://github.com/infobip/mobile-messaging-flutter-plugin/wiki/Applying-Firebase-configuration-in-MobileMessaging-Flutter-plugin) 

        > ### Notice
        > Starting from Android 13, Google requires to ask user for notification permission. Follow <a href="https://github.com/infobip/mobile-messaging-flutter-plugin/wiki/Android-13-Notification-Permission-Handling" target="_blank">this guide</a> to make a permission request.

4. Use plugin in your `main.dart` file:
    ```dart
    import 'package:infobip_mobilemessaging/infobip_mobilemessaging.dart';
    import 'package:infobip_mobilemessaging/models/configurations/configuration.dart' as mmconf;
    import 'package:infobip_mobilemessaging/models/library_event.dart';

    ...

        await InfobipMobilemessaging.init(mmconf.Configuration(
          applicationCode: '<Your app code>',
          logging: true, // for development only, don't enable it in production builds
          iosSettings: mmconf.IOSSettings(
            notificationTypes: ['alert', 'badge', 'sound'],
          ),
          androidSettings: mmconf.AndroidSettings(
            multipleNotifications: true,
            withBannerForegroundNotificationsEnabled: true,
          ),  
        ));

        InfobipMobilemessaging.on(LibraryEvent.messageReceived, (Message event) => {
           print('Callback. messageReceived event,  message text: ${event.body}')
        });

    ...

    ```

    > ### Notice
    > If your security requirements prohibit embedding the Application Code in your app, retrieve it from your backend before initializing the plugin. Obfuscation can make extraction harder, but does not keep the value secret.


### Android foreground push banners

Set `Configuration.androidSettings.withBannerForegroundNotificationsEnabled` to `true` to display regular push notifications as banners when they arrive while the Android app is in the foreground, including pushes sent through Flow. The option is disabled when omitted or set to `false`; regular foreground pushes then use the default notification-bar behavior.

This Android-only option calls the native SDK's `withBannerForegroundNotifications()` builder method. It does not require the push to specify `inAppStyle: BANNER` and does not affect iOS.


#### More details on SDK features and FAQ you can find on [Wiki](https://github.com/infobip/mobile-messaging-flutter-plugin/wiki)

<br>
<p align="center"><b>NEXT STEPS: <a href="https://github.com/infobip/mobile-messaging-flutter-plugin/wiki/Users-and-installations">Users and installations</a></b></p>
<br>
