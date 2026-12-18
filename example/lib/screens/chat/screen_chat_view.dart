//
//  screen_chat_view.dart
//  MobileMessagingFlutter
//
//  Copyright (c) 2016-2025 Infobip Limited
//  Licensed under the Apache License, Version 2.0
//

import 'dart:developer';

import 'package:flutter/material.dart';
import 'package:infobip_mobilemessaging/models/chat/chat_ui_mode.dart';
import 'package:infobip_mobilemessaging/models/chat/chat_view.dart';
import 'package:infobip_mobilemessaging/models/chat/chat_view_event.dart';

class ChatViewScreen extends StatefulWidget {
  const ChatViewScreen({super.key});

  static const title = 'Flutter ChatView';
  static const route = '/screen_chat_view';

  @override
  State createState() => _ChatViewScreenState();
}

class _ChatViewScreenState extends State<ChatViewScreen> {
  ChatViewController? _chatViewController;
  ChatUIMode uiMode = ChatUIMode.light;

  @override
  void initState() {
    super.initState();
  }

  @override
  void dispose() {
    super.dispose();
  }

  String currentChatView = '';

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: const Text(ChatViewScreen.title),
          leading: IconButton(
            icon: const Icon(Icons.arrow_back),
            onPressed: () async {
              bool? isMultithread = await _chatViewController?.isMultithread();
              if (isMultithread == true) {
                if (currentChatView == 'LOADING_THREAD' ||
                    currentChatView == 'THREAD' ||
                    currentChatView == 'CLOSED_THREAD') {
                  _chatViewController?.showThreadsList();
                } else {
                  Navigator.pop(context);
                }
              } else {
                Navigator.pop(context);
              }
            },
          ),
          actions: [
            IconButton(
              onPressed: () {
                setState(() {
                  uiMode = uiMode == ChatUIMode.light ? ChatUIMode.dark : ChatUIMode.light;
                  _chatViewController?.setUIMode(uiMode);
                });
              },
                icon: Icon(uiMode == ChatUIMode.light ? Icons.dark_mode : Icons.sunny),
            ),
            IconButton(
              onPressed: () {},
              icon: const Icon(Icons.more_vert),
            ),
          ],
        ),
        body: Column(
          children: [
            Expanded(
              child: ChatView(
                withInput: true,
                withToolbar: false,
                onNativeViewCreated: _onNativeViewCreated,
              ),
            ),
          ],
        ),
      );

  // load default
  void _onNativeViewCreated(ChatViewController controller) {
    _chatViewController = controller;
    _subscribeToEvents();
    controller.setUIMode(uiMode);
    // Uncomment to use custom exception handler
    // _setCustomErrorHandler();
  }

  void _subscribeToEvents() {
    if (!mounted) return;
    _chatViewController?.on(
      ChatViewEvent.chatViewChanged,
      (String chatView) => {
        log('Flutter app: Chat view changed: $chatView'),
        currentChatView = chatView,
      },
    );
  }

  //ignore: unused_element
  void _setCustomErrorHandler() {
    log('Flutter app: Setting custom chat view exception handler');
    _chatViewController?.setExceptionHandler((exception) async {
      log('Flutter app: New chat view exception: $exception');
    }, (error) {
      log('Flutter app: Chat view exception handler error: $error');
    });
  }
}
