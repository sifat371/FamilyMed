import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Two things only the phone itself can do: read a text aloud and open its
/// list of apps to send a text with.
class PhoneActions {
  const PhoneActions();

  static const _channel = MethodChannel('familymed/phone');

  /// False when this phone has no voice for the language.
  Future<bool> canSpeak(String languageCode) async {
    try {
      return await _channel.invokeMethod<bool>('canSpeak', languageCode) ??
          false;
    } on Object {
      return false;
    }
  }

  Future<void> speak(String text, String languageCode) async {
    try {
      await _channel.invokeMethod<void>('speak', {
        'text': text,
        'language': languageCode,
      });
    } on Object {
      // The same words are on the screen.
    }
  }

  Future<void> stopSpeaking() async {
    try {
      await _channel.invokeMethod<void>('stop');
    } on Object {
      // Nothing was being said.
    }
  }

  Future<void> sendText(String text) =>
      _channel.invokeMethod<void>('sendText', text);
}

final phoneActionsProvider = Provider<PhoneActions>(
  (_) => const PhoneActions(),
);

final canSpeakProvider = FutureProvider.family<bool, String>(
  (ref, languageCode) => ref.watch(phoneActionsProvider).canSpeak(languageCode),
);
