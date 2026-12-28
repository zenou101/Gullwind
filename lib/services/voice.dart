/// Android text-to-speech with an Australian English preference.
library;

import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';

class Voice {
  Voice([FlutterTts? tts]) : _tts = tts;
  FlutterTts? _tts;
  final speaking = ValueNotifier(false);

  /// Returns null on success, or a message to show the user.
  Future<String?> speak(String text, double rate) async {
    const failure =
        'Your phone could not read the forecast aloud. Check that an English voice is installed '
        'under Android Settings, Text-to-speech.';
    try {
      final tts = _tts ??= FlutterTts()
        ..setCompletionHandler(() => speaking.value = false)
        ..setCancelHandler(() => speaking.value = false)
        ..setErrorHandler((_) => speaking.value = false);
      var found = false;
      for (final language in const ['en-AU', 'en-GB', 'en-US']) {
        if (await tts.isLanguageAvailable(language) == true) {
          await tts.setLanguage(language);
          found = true;
          break;
        }
      }
      if (!found) return failure;
      await tts.setSpeechRate(rate);
      speaking.value = true;
      if (await tts.speak(text) != 1) {
        speaking.value = false;
        return failure;
      }
      return null;
    } catch (_) {
      speaking.value = false;
      return failure;
    }
  }

  Future<void> stop() async {
    speaking.value = false;
    try {
      await _tts?.stop();
    } catch (_) {}
  }
}
