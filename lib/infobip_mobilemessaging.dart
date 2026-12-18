//
//  infobip_mobilemessaging.dart
//  MobileMessagingFlutter
//
//  Copyright (c) 2016-2025 Infobip Limited
//  Licensed under the Apache License, Version 2.0
//

import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:developer';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'models/chat/chat_exception.dart';
import 'models/chat/chat_multithread_strategies.dart';
import 'models/chat/chat_ui_mode.dart';
import 'models/configurations/configuration.dart';
import 'models/data/installation.dart';
import 'models/data/message.dart';
import 'models/data/native_log.dart';
import 'models/data/personalize_context.dart';
import 'models/data/user_data.dart';
import 'models/inbox/filter_options.dart';
import 'models/inbox/inbox.dart';
import 'models/library_event.dart';
import 'models/message_storage/default_message_storage.dart';
import 'models/message_storage/message_storage.dart';
export 'models/chat/chat_multithread_strategies.dart';

/// Infobip Mobile Messaging class.
class InfobipMobilemessaging {
  static const MethodChannel _channel = MethodChannel('infobip_mobilemessaging');
  static const EventChannel _libraryEvent = EventChannel('infobip_mobilemessaging/broadcast');
  static final StreamSubscription _libraryEventSubscription = _libraryEvent.receiveBroadcastStream().listen(
    _handleLibraryEvent,
    onError: (dynamic error) {
      log('Received error: ${error.message}');
    },
    cancelOnError: false,
  );

  /// Callbacks to be invoked by Mobile Messaging plugin.
  static Map<String, List<Function>?> callbacks = HashMap();

  // Events that arrived before any callback was registered for their type.
  // Drained per event type the first time on() registers a handler for it.
  // Matches the CacheManager pattern from the React Native plugin.
  static final Map<String, List<LibraryEvent>> _bufferedEvents = {};

  // Maximum number of events held per event type. When the cap is reached the
  // oldest entry is evicted so the buffer always contains the most recent ones.
  static const int _maxBufferSizePerEvent = 100;

  /// Injects a raw event JSON string as if it arrived from the native EventChannel.
  /// Only intended for unit tests — not part of the public API.
  @visibleForTesting
  static void handleEventForTesting(String eventJson) => _handleLibraryEvent(eventJson);

  /// Resets all runtime state. Only intended for unit tests.
  @visibleForTesting
  static void clearForTesting() {
    callbacks.clear();
    _bufferedEvents.clear();
  }

  static Configuration? _configuration;

  static MessageStorage? _defaultMessageStorage;

  /// Chat JWT provider callback and error handler
  static Future<String> Function()? _chatJwtProvider;
  static void Function(Object error)? _chatJwtProviderErrorHandler;

  /// Chat exception handler callback and error handler
  static Future<void> Function(ChatException exception)? _chatExceptionHandler;
  static void Function(Object error)? _chatExceptionErrorHandler;

  /// Unified event dispatcher for all library events
  static void _handleLibraryEvent(dynamic event) {
    try {
      log('Received event: $event');
      LibraryEvent libraryEvent = LibraryEvent.fromJson(jsonDecode(event));

      // Route to appropriate handler based on event type
      switch (libraryEvent.eventName) {
        case 'internal.platformNativeLogSent':
          _handleNativeLog(libraryEvent);
          break;

        case 'inAppChat.internal.jwtRequested':
          _handleChatJwtRequest(libraryEvent);
          break;

        case 'inAppChat.internal.exceptionReceived':
          _handleChatException(libraryEvent);
          break;

        default:
          _handleGeneralEvent(libraryEvent);
          break;
      }
    } catch (error) {
      log('Error processing event: $error');
    }
  }

  /// Handles native log events
  static void _handleNativeLog(LibraryEvent libraryEvent) {
    NativeLog nativeLog = NativeLog.fromJson(libraryEvent.payload);
    log(nativeLog.message);
  }

  /// Handles JWT request events
  static void _handleChatJwtRequest(LibraryEvent libraryEvent) {
    if (_chatJwtProvider == null) {
      log('JWT requested but no provider set');
      return;
    }

    _chatJwtProvider!().then((String jwt) {
      _channel.invokeMethod('setChatJwt', jwt);
    }).catchError((dynamic error) {
      log('JWT provider error: $error');
      _channel.invokeMethod('setChatJwt', null);
      _chatJwtProviderErrorHandler?.call(error);
    });
  }

  /// Handles chat exception events
  static void _handleChatException(LibraryEvent libraryEvent) {
    if (_chatExceptionHandler != null) {
      try {
        _chatExceptionHandler!(ChatException.fromJson(libraryEvent.payload));
      } catch (error) {
        _chatExceptionErrorHandler?.call(error);
      }
    }
  }

  /// Handles general library events
  /// Dispatches events to registered callbacks, or buffers them if none are registered yet.
  static void _handleGeneralEvent(LibraryEvent libraryEvent) {
    final eventCallbacks = callbacks[libraryEvent.eventName];
    if (eventCallbacks != null && eventCallbacks.isNotEmpty) {
      for (final callback in eventCallbacks) {
        log('Calling ${libraryEvent.eventName} with payload ${libraryEvent.payload == null ? 'NULL' : libraryEvent.payload.toString()}');
        _dispatchToCallback(libraryEvent.eventName, callback, libraryEvent.payload);
      }
    } else {
      // No callback registered yet — buffer the event so it can be replayed
      // when on() is called, matching the CacheManager pattern from the RN plugin.
      final buffer = _bufferedEvents.putIfAbsent(libraryEvent.eventName, () => []);
      if (buffer.length >= _maxBufferSizePerEvent) {
        buffer.removeAt(0);
      }
      buffer.add(libraryEvent);
    }
  }

  // The iOS SDK fires actionTapped for dismiss actions (swipe-away or in-app close).
  // The action identifier is in payload['id'] before Message.fromJson discards it.
  static const _iosDismissActionId = 'com.apple.UNNotificationDismissActionIdentifier';

  static void _dispatchToCallback(String eventName, Function callback, dynamic payload) {
    if (eventName == LibraryEvent.messageReceived ||
        eventName == LibraryEvent.notificationTapped ||
        eventName == LibraryEvent.actionTapped) {
      if (eventName == LibraryEvent.actionTapped &&
          payload is Map &&
          payload['id'] == _iosDismissActionId) {
        return;
      }
      callback(Message.fromJson(payload));
    } else if (eventName == LibraryEvent.installationUpdated) {
      callback(Installation.fromJson(payload).toString());
    } else if (eventName == LibraryEvent.userUpdated) {
      callback(UserData.fromJson(payload));
    } else if (payload != null) {
      callback(payload);
    } else {
      callback(eventName);
    }
  }

  /// Subscribes to [LibraryEvent] to perform provided callback function.
  static void on(String eventName, Function callback) {
    if (callbacks.containsKey(eventName)) {
      var existed = callbacks[eventName];
      existed?.add(callback);
      callbacks.update(eventName, (val) => existed);
    } else {
      callbacks.putIfAbsent(eventName, () => List.of([callback]));
    }
    _libraryEventSubscription.resume();

    // Replay any events that arrived before this callback was registered.
    final buffered = _bufferedEvents.remove(eventName);
    if (buffered != null) {
      for (final event in buffered) {
        try {
          _dispatchToCallback(eventName, callback, event.payload);
        } catch (error) {
          log('Error replaying buffered event ${event.eventName}: $error');
        }
      }
    }
  }

  /// Unregisters handler from [LibraryEvent].
  static void unregister(String eventName, Function? callback) {
    if (callbacks.containsKey(eventName)) {
      var existed = callbacks[eventName];
      existed?.remove(callback);
      callbacks.remove(eventName);
      callbacks.putIfAbsent(eventName, () => existed);
    }
    _libraryEventSubscription.resume();
  }

  /// Unsubscribes all handlers from given [LibraryEvent].
  static void unregisterAllHandlers(String eventName) {
    if (callbacks.containsKey(eventName)) {
      callbacks.removeWhere((key, value) => key == eventName);
    }
    _libraryEventSubscription.resume();
  }

  /// Initializes MobileMessaging plugin with [Configuration].
  static Future<void> init(Configuration configuration) async {
    InfobipMobilemessaging._configuration = configuration;
    String str = await _getVersion();
    configuration.pluginVersion = str;

    await _channel.invokeMethod('init', jsonEncode(configuration.toJson()));
  }

  /// Checks whether the in-app chat is ready to be shown to the user
  /// In-app chat is considered ready when the widget configuration has been synced and Infobip's unique push registration ID has been issued.
  static Future<bool> isChatAvailable() async => await _channel.invokeMethod('isChatAvailable');

  /// Saves [UserData] to server. Recommended to work with data acquired by [fetchUser].
  static Future<void> saveUser(UserData userData) async =>
      await _channel.invokeMethod('saveUser', jsonEncode(userData.toJson()));

  /// Asynchronously fetches [UserData] from server.
  static Future<UserData> fetchUser() async => UserData.fromJson(jsonDecode(await _channel.invokeMethod('fetchUser')));

  /// Asynchronously gets [UserData] from local data. May return non-actual data, recommended to use [fetchUser].
  static Future<UserData> getUser() async => UserData.fromJson(jsonDecode(await _channel.invokeMethod('getUser')));

  /// Asynchronously saves [Installation] data to server.
  static Future<void> saveInstallation(Installation installation) async => await _channel.invokeMethod(
        'saveInstallation',
        jsonEncode(installation.toJson()),
      );

  /// Asynchronously fetches [Installation] from server.
  static Future<Installation> fetchInstallation() async => Installation.fromJson(
        jsonDecode(await _channel.invokeMethod('fetchInstallation')),
      );

  /// Asynchronously gets [Installation] data from local data: pushRegistrationId, cloud token.
  static Future<Installation> getInstallation() async => Installation.fromJson(
        jsonDecode(await _channel.invokeMethod('getInstallation')),
      );

  /// Asynchronously personalizes current [Installation] with a Person profile on the server.
  /// For more information and examples see: <a href=https://github.com/infobip/mobile-messaging-flutter-plugin/wiki/Users-and-installations>Users and installations</a>
  static Future<void> personalize(PersonalizeContext context) async =>
      await _channel.invokeMethod('personalize', jsonEncode(context.toJson()));

  /// Depersonalize current installation for Person profile on the server.
  /// Asynchronously erases currently stored `User` on SDK and server associated
  /// with push registration, along with messages in SDK storage (also, deletes
  /// data for chat module).
  static Future<void> depersonalize() async => await _channel.invokeMethod('depersonalize');

  /// Asynchronously cleans up all persisted data.
  /// This method deletes SDK data related to current application code (also,
  /// deletes data for other modules: interactive, chat).
  /// There might be a situation where you'll want to switch between different
  /// Application Codes during development/testing, in this case you should
  /// manually invoke [cleanup]. After cleanup, you should call [init] with a
  /// new Application Code in order to use library again.
  static Future<void> cleanup() async => await _channel.invokeMethod('cleanup');

  /// Asynchronously depersonalizes given `pushRegistrationId` from Person profile on the server.
  static Future<void> depersonalizeInstallation(
    String pushRegistrationId,
  ) async =>
      await _channel.invokeMethod(
        'depersonalizeInstallation',
        pushRegistrationId,
      );

  /// Asynchronously configures provided device as primary among others devices
  /// of a single user. Will return list of installations only when list changes:
  /// if current installation is set as primary or already a primary one, will return null.
  static Future<List<Installation>?> setInstallationAsPrimary(
    InstallationPrimary installationPrimary,
  ) async {
    String str = await _channel.invokeMethod(
      'setInstallationAsPrimary',
      installationPrimary.toJson(),
    );
    if (str != 'Success') {
      Iterable l = json.decode(str);
      return List<Installation>.from(
        l.map((model) => Installation.fromJson(model)),
      );
    }
    return null;
  }

  /// Shows chat screen.
  static Future<void> showChat({
    bool shouldBePresentedModallyIOS = true,
  }) async {
    await _channel.invokeMethod('showChat', shouldBePresentedModallyIOS);
  }

  /// Sets chat customization for the legacy chat design.
  ///
  /// Use the new chat design together with [setUIMode] instead.
  @Deprecated('Legacy chat design only. Use the new chat design together with setUIMode().')
  static Future<void> setChatCustomization(ChatCustomization customization) async {
    await _channel.invokeMethod('setChatCustomization', jsonEncode(customization.toJson()));
  }

  /// Synchronously submits custom event and validates it on backend. Custom
  /// event should be registered by definition ID and optional properties in <a href=https://portal.infobip.com/people/events/definitions>Portal</a>.
  /// In case of validation or network issues error will be returned and you'd
  /// need to manually retry sending of the event.
  static void submitEvent(Object customEvent) => _channel.invokeMethod('submitEvent', jsonEncode(customEvent));

  /// Asynchronously submits custom events without validation. Custom event
  /// should be registered by definition ID and optional properties in in <a href=https://portal.infobip.com/people/events/definitions>Portal</a>.
  /// Validation will not be performed. If wrong definition is provided event
  /// will be considered as invalid and won't be visible on user.
  static void submitEventImmediately(Object customEvent) =>
      _channel.invokeMethod('submitEventImmediately', jsonEncode(customEvent));

  /// Updates JWT used for [UserData] fetching and personalization.
  static Future<void> setUserDataJwt(String? jwt) async {
    await _channel.invokeMethod('setUserDataJwt', jwt);
  }

  /// Returns current unread chat push message counter.
  static Future<int> getMessageCounter() async => await _channel.invokeMethod('getMessageCounter');

  /// Resets current unread chat push message counter to zero.
  /// MobileMessaging automatically resets the counter when chat is opened.
  static Future<void> resetMessageCounter() async => await _channel.invokeMethod('resetMessageCounter');

  /// Sets the in-app chat color mode before opening chat on Android; on iOS
  /// it also updates the current chat.
  static Future<void> setUIMode(ChatUIMode mode) async => await _channel.invokeMethod('setUIMode', mode.name);

  /// Sets the language of the widget, in locale format e.g.: `en-US`.
  static Future<void> setLanguage(String language) async => await _channel.invokeMethod('setLanguage', language);

  /// Sets the theme of the Livechat widget for the legacy chat design.
  ///
  /// Use the new chat design together with [setUIMode] instead.
  @Deprecated('Legacy chat design only. Use the new chat design together with setUIMode().')
  static Future<void> setWidgetTheme(String widgetTheme) async =>
      await _channel.invokeMethod('setWidgetTheme', widgetTheme);

  /// Sends contextual data of the Livechat Widget.
  @Deprecated('Should use sendContextualDataWithStrategy')
  static Future<void> sendContextualData(
    String data,
    bool allMultiThreadStrategy,
  ) async =>
      await InfobipMobilemessaging.sendContextualDataWithStrategy(
        data,
        allMultiThreadStrategy ? ChatMultithreadStrategies.ALL : ChatMultithreadStrategies.ACTIVE,
      );

  /// Sends contextual data of the Livechat Widget.
  static Future<void> sendContextualDataWithStrategy(
    String data, [
    ChatMultithreadStrategies chatMultithreadStrategy = ChatMultithreadStrategies.ACTIVE,
  ]) async =>
      await _channel.invokeMethod(
        'sendContextualData',
        {
          'data': data,
          'chatMultiThreadStrategy': chatMultithreadStrategy.name,
        },
      );

  /// Sets the JWT provider used to authenticate chat sessions.
  ///
  /// The `jwtProvider` is a callback function that returns a JSON Web Token (JWT)
  /// used for chat authentication. It supports **asynchronous** approach:
  ///
  /// ```dart
  /// await InfobipMobilemessaging.setChatJwtProvider(
  ///  () async => await getChatToken(),
  ///  (Object error) { handleError(error); }
  /// );
  /// ```
  ///
  /// > ⚠️ This callback may be invoked multiple times during the widget's lifecycle
  /// (e.g., due to screen orientation changes or network reconnection).
  /// It is important to return a **fresh and valid JWT** each time.
  ///
  /// @param jwtProvider A callback function that returns a JWT string or a Promise that resolves to one.
  /// @param onError Optional error handler for catching exceptions thrown during JWT generation.
  static Future<void> setChatJwtProvider(
    Future<String> Function() jwtProvider, [
    void Function(Object error)? onError,
  ]) async {
    _chatJwtProvider = jwtProvider;
    _chatJwtProviderErrorHandler = onError;
    _libraryEventSubscription.resume();
    await _channel.invokeMethod('setChatJwtProvider');
  }

  /// Sets the chat exception handler in case you want to intercept and
  /// display the errors coming from the chat on your own (instead of relying on the prebuild error banners).
  ///
  /// The `exceptionHandler` is a function that receives the exception. Passing `null` will remove the previously set handler.
  /// ```dart
  /// await InfobipMobilemessaging.setChatExceptionHandler((ChatException exception) async (
  ///   print('Chat exception: $exception');
  /// }, (error) {
  ///   print('setChatExceptionHandler() error $error');
  /// });
  /// ```
  ///
  /// @param exceptionHandler A function that receives an ChatException when
  /// it happens. Passing `null` will remove the previously set handler.
  /// @param onError Optional error handler for catching exceptions thrown when listening for exceptions.
  static Future<void> setChatExceptionHandler(
    Future<void> Function(ChatException exception)? exceptionHandler, [
    void Function(Object error)? onError,
  ]) async {
    _chatExceptionHandler = exceptionHandler;
    _chatExceptionErrorHandler = onError;
    if (exceptionHandler != null) {
      _libraryEventSubscription.resume();
    }
    await _channel.invokeMethod('setChatExceptionHandler', exceptionHandler != null);
  }

  /// Default local message storage.
  static MessageStorage? defaultMessageStorage() {
    if (_configuration == null) {
      return null;
    }
    if (_configuration?.defaultMessageStorage == null) {
      return null;
    }
    if (_configuration?.defaultMessageStorage == false) {
      return null;
    }

    _defaultMessageStorage ??= DefaultMessageStorage(_channel);

    return _defaultMessageStorage;
  }

  /// Shows dialog to user to receive push notifications on Android devices.
  static Future<void> registerForAndroidRemoteNotifications() async {
    if (Platform.isIOS) {
      log("It's not supported on the iOS platform");
      return;
    }

    await _channel.invokeMethod('registerForAndroidRemoteNotifications');
  }

  /// Shows dialog to user to receive push notifications on iOS devices.
  static Future<void> registerForRemoteNotifications() async {
    if (!Platform.isIOS) {
      log("It's supported only on the iOS platform");
      return;
    }

    return await _channel.invokeMethod('registerForRemoteNotifications');
  }

  /// Enabling WebRTC calls.
  static Future<void> enableCalls(String identity) async => await _channel.invokeMethod('enableCalls', identity);

  /// Enabling LiveChat/InAppChat related calls.
  static Future<void> enableChatCalls() async => await _channel.invokeMethod('enableChatCalls');

  /// Disabling WebRTC calls.
  static Future<void> disableCalls() async => await _channel.invokeMethod('disableCalls');

  /// iOS only: restarts the chat socket connection, stopping any chat push notifications from being received. To be used only after stopConnection bellow, if needed.
  static Future<void> restartConnection() async {
    if (!Platform.isIOS) {
      log("It's supported only on the iOS platform");
      return;
    }
    await _channel.invokeMethod('restartConnection');
  }

  /// iOS only: stops the chat socket connection, allowing to receive chat push notifications with the chat loaded, but preferably not presented in UI.
  static Future<void> stopConnection() async {
    if (!Platform.isIOS) {
      log("It's supported only on the iOS platform");
      return;
    }
    await _channel.invokeMethod('stopConnection');
  }

  /// Fetches messages from Inbox.
  /// Requires `token`, `externalUserId`, and [FilterOptions].
  ///
  /// To fetch the next page, pass [Inbox.nextCursor] of the previous page as
  /// [FilterOptions.cursor], keeping the other filters the same. A null
  /// [Inbox.nextCursor] means no further page is available from this request.
  ///
  /// Throws [PlatformException] if fetching fails.
  ///
  /// Example:
  /// ```dart
  /// var inbox = await fetchInboxMessages('jwtToken', 'yourId', FilterOptions(limit: 20));
  /// if (inbox.nextCursor != null) {
  ///   var nextPage = await fetchInboxMessages(
  ///     'jwtToken', 'yourId', FilterOptions(limit: 20, cursor: inbox.nextCursor));
  /// }
  /// ```
  static Future<Inbox> fetchInboxMessages(
    String token,
    String externalUserId,
    FilterOptions filterOptions,
  ) async =>
      Inbox.fromJson(
        jsonDecode(
          await _channel.invokeMethod(
            'fetchInboxMessages',
            {
              'token': token,
              'externalUserId': externalUserId,
              'filterOptions': jsonEncode(filterOptions.toJson()),
            },
          ),
        ),
      );

  /// Fetches messages from [Inbox] without token - recommended only for sandbox
  /// applications. For production apps use [fetchInboxMessages] with token.
  /// Requires `externalUserId`, and [FilterOptions].
  /// Supports cursor pagination the same way as [fetchInboxMessages].
  ///
  /// Example:
  /// ```dart
  /// var inbox = await fetchInboxMessagesWithoutToken('yourId', FilterOptions());
  /// ```
  static Future<Inbox> fetchInboxMessagesWithoutToken(
    String externalUserId,
    FilterOptions filterOptions,
  ) async =>
      Inbox.fromJson(
        jsonDecode(
          await _channel.invokeMethod(
            'fetchInboxMessagesWithoutToken',
            {
              'externalUserId': externalUserId,
              'filterOptions': jsonEncode(filterOptions.toJson()),
            },
          ),
        ),
      );

  /// Sets [Inbox] messages as seen.
  /// Requires externalUserId and List of IDs of messages to be marked as seen.
  static Future<void> setInboxMessagesSeen(
    String externalUserId,
    List<String> messageIds,
  ) async {
    await _channel.invokeMethod(
      'setInboxMessagesSeen',
      {
        'externalUserId': externalUserId,
        'messageIds': messageIds,
      },
    );
  }

  /// Deletes [Inbox] messages of the user. Uses the same `token` as [fetchInboxMessages].
  /// Requires `token`, `externalUserId`, and List of IDs of messages to be deleted.
  /// To delete a single message, pass a list with only its ID.
  ///
  /// Deleting is idempotent: messages that are missing or already deleted count
  /// as deleted, so a failed call can be retried with the same IDs. A following
  /// fetch may still briefly return deleted messages.
  ///
  /// Pass at most 100 IDs per call, duplicates included, and split larger
  /// selections into several calls. The server rejects larger requests with
  /// `"BAD_REQUEST"`.
  ///
  /// Throws [PlatformException] if deleting fails. [PlatformException.code] is
  /// `"20013"` for invalid arguments (empty [messageIds], blank IDs, blank
  /// `token` or `externalUserId`), `"20006"` if the installation isn't
  /// registered yet, otherwise the server error code, for example
  /// `"UNAUTHORIZED"`.
  ///
  /// Example:
  /// ```dart
  /// await deleteInboxMessages('jwtToken', 'yourId', [message.messageId]);
  /// ```
  static Future<void> deleteInboxMessages(
    String token,
    String externalUserId,
    List<String> messageIds,
  ) async {
    await _channel.invokeMethod(
      'deleteInboxMessages',
      {
        'token': token,
        'externalUserId': externalUserId,
        'messageIds': messageIds,
      },
    );
  }

  /// Deletes [Inbox] messages of the user without token - recommended only for sandbox
  /// applications. For production apps use [deleteInboxMessages] with token.
  /// Requires `externalUserId`, and List of IDs of messages to be deleted.
  /// Success and errors are the same as for [deleteInboxMessages].
  ///
  /// Example:
  /// ```dart
  /// await deleteInboxMessagesWithoutToken('yourId', [message.messageId]);
  /// ```
  static Future<void> deleteInboxMessagesWithoutToken(
    String externalUserId,
    List<String> messageIds,
  ) async {
    await _channel.invokeMethod(
      'deleteInboxMessagesWithoutToken',
      {
        'externalUserId': externalUserId,
        'messageIds': messageIds,
      },
    );
  }

  /// Asynchronously marks given messages as seen.
  static Future<void> markMessagesSeen(List<String> messageIds) async =>
      await _channel.invokeMethod('markMessagesSeen', messageIds);

  /// Sets title for in-app chat notifications and overrides default values.
  /// Supported only on Android.
  static Future<void> setChatPushTitle(String? title) async {
    if (!Platform.isAndroid) {
      log("It's supported only on the Android platform");
      return;
    }
    await _channel.invokeMethod('setChatPushTitle', title);
  }

  /// Sets body for in-app chat notifications and overrides default values.
  /// Supported only on Android.
  static void setChatPushBody(String? body) async {
    if (!Platform.isAndroid) {
      log("It's supported only on the Android platform");
      return;
    }
    await _channel.invokeMethod('setChatPushBody', body);
  }

  /// Used by MobileMessaging plugin to get plugin's version.
  static Future<String> _getVersion() async {
    final fileContent = await rootBundle.loadString(
      'packages/infobip_mobilemessaging/pubspec.yaml',
    );

    if (fileContent.isNotEmpty) {
      String versionStr = fileContent.substring(
        fileContent.indexOf('version:'),
        fileContent.indexOf('\nhomepage:'),
      );
      versionStr = versionStr.substring(9, versionStr.length);
      return versionStr.trim();
    }
    return '';
  }
}
