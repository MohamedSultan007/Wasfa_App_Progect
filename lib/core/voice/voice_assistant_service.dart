import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';

import 'gemini_tts_service.dart';

abstract interface class VoiceTtsEngine {
  Future<List<String>> getLanguages();
  Future<void> setLanguage(String language);
  Future<void> setSpeechRate(double rate);
  Future<void> speak(String text);
  Future<void> stop();
  void setCompletionHandler(VoidCallback callback);
  void setCancelHandler(VoidCallback callback);
  void setErrorHandler(void Function(Object error) callback);
}

abstract interface class GeminiTtsEngine {
  Future<void> play(String text);
  Future<void> stop();
  void setCompletionHandler(void Function() callback);
  void dispose();
}

class NativeGeminiTtsEngine implements GeminiTtsEngine {
  NativeGeminiTtsEngine({GeminiTtsService? service})
    : _service = service ?? GeminiTtsService();

  final GeminiTtsService _service;

  @override
  Future<void> play(String text) => _service.play(text);

  @override
  Future<void> stop() => _service.stop();

  @override
  void setCompletionHandler(void Function() callback) {
    _service.setCompletionHandler(callback);
  }

  @override
  void dispose() => _service.dispose();
}

class FlutterTtsVoiceEngine implements VoiceTtsEngine {
  FlutterTtsVoiceEngine() : _tts = FlutterTts();

  final FlutterTts _tts;

  @override
  Future<List<String>> getLanguages() async {
    final result = await _tts.getLanguages;
    if (result is! List) return const [];
    return result.whereType<String>().toList(growable: false);
  }

  @override
  Future<void> setLanguage(String language) async {
    final result = await _tts.setLanguage(language);
    if (result == false || result == 0) {
      throw StateError(
        'The text-to-speech language "$language" is unavailable.',
      );
    }
  }

  @override
  Future<void> setSpeechRate(double rate) async {
    await _tts.setSpeechRate(rate);
  }

  @override
  Future<void> speak(String text) async {
    if (await _tts.speak(text) == 0) throw StateError('Speech unavailable');
  }

  @override
  Future<void> stop() async {
    await _tts.stop();
  }

  @override
  void setCompletionHandler(VoidCallback callback) {
    _tts.setCompletionHandler(callback);
  }

  @override
  void setCancelHandler(VoidCallback callback) {
    _tts.setCancelHandler(callback);
  }

  @override
  void setErrorHandler(void Function(Object error) callback) {
    _tts.setErrorHandler((error) => callback(error ?? 'Unknown TTS error'));
  }
}

class VoiceAssistantService extends ChangeNotifier {
  VoiceAssistantService({VoiceTtsEngine? engine, GeminiTtsEngine? geminiEngine})
    : _engine = engine ?? FlutterTtsVoiceEngine(),
      _geminiEngine =
          geminiEngine ?? (engine == null ? NativeGeminiTtsEngine() : null) {
    _engine
      ..setCompletionHandler(_finishLocal)
      ..setCancelHandler(() {
        _finishLocal();
      })
      ..setErrorHandler(_handleEngineError);
    _geminiEngine?.setCompletionHandler(() {
      if (!_usingLocal && !_stopping) _finishSpeaking();
    });
  }

  final VoiceTtsEngine _engine;
  final GeminiTtsEngine? _geminiEngine;
  int _revision = 0;
  bool _usingLocal = false;
  void _finishLocal() {
    if (_usingLocal && !_stopping) _finishSpeaking();
  }

  bool _disposed = false;
  bool _stopping = false;
  bool _isSpeaking = false;
  String? _currentCardId;
  Future<List<String>>? _languagesFuture;
  Object? _lastError;
  bool _isLoadingAudio = false;

  bool get isSpeaking => _isSpeaking;
  bool get isLoadingAudio => _isLoadingAudio;
  String? get currentCardId => _currentCardId;
  Object? get lastError => _lastError;

  Future<void> speak({
    required String cardId,
    required String text,
    required String languageCode,
    bool slowerForLargeText = false,
  }) async {
    final speech = text.trim();
    if (cardId.trim().isEmpty || speech.isEmpty) {
      throw ArgumentError('A card ID and speech text are required.');
    }
    final revision = ++_revision;
    final replacing = _isSpeaking || _stopping;

    _isSpeaking = true;
    _currentCardId = cardId;
    _lastError = null;
    if (!_disposed) notifyListeners();
    try {
      if (replacing) {
        await _stopEngine();
        if (revision != _revision) return;
      }
      if (_geminiEngine != null) {
        _usingLocal = false;
        _isLoadingAudio = true;
        if (!_disposed) notifyListeners();
        try {
          await _geminiEngine.play(
            GeminiTtsService.sanitizeSpeechScript(speech),
          );
          return;
        } on GeminiTtsException catch (error) {
          if (error.failure != GeminiTtsFailure.quota) rethrow;
        } finally {
          if (revision == _revision && !_disposed) {
            _isLoadingAudio = false;
            notifyListeners();
          }
        }
        if (revision != _revision || !_isSpeaking) return;
      }
      _usingLocal = true;
      await _setLanguage(languageCode);
      if (revision != _revision) return;
      await _engine.setSpeechRate(slowerForLargeText ? 0.42 : 0.5);
      if (revision != _revision) return;
      await _engine.speak(speech);
    } catch (error) {
      if (revision != _revision) return;
      _lastError = error;
      _finishSpeaking();
      rethrow;
    }
  }

  Future<void> _stopEngine() async {
    _stopping = true;
    try {
      await (_usingLocal ? _engine.stop() : _geminiEngine?.stop());
    } finally {
      _stopping = false;
    }
  }

  Future<void> stop() async {
    ++_revision;
    if (!_isSpeaking) return;
    _finishSpeaking();
    await _stopEngine();
  }

  Future<void> _setLanguage(String languageCode) async {
    final isArabic = languageCode.toLowerCase().startsWith('ar');
    final desired = isArabic ? 'ar-EG' : 'en-US';
    final fallback = isArabic ? 'ar' : 'en';
    final languages = await (_languagesFuture ??= _engine.getLanguages());
    final normalizedLanguages = languages.map((value) => value.toLowerCase());
    final target = normalizedLanguages.contains(desired.toLowerCase())
        ? desired
        : fallback;
    try {
      await _engine.setLanguage(target);
    } catch (error) {
      if (target == fallback) rethrow;
      try {
        await _engine.setLanguage(fallback);
      } catch (_) {
        Error.throwWithStackTrace(error, StackTrace.current);
      }
    }
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(stop().catchError((Object _) {}));
    _geminiEngine?.dispose();
    super.dispose();
  }

  void _handleEngineError(Object error) {
    if (!_usingLocal || _stopping) return;
    _lastError = error;
    _finishSpeaking();
  }

  void _finishSpeaking() {
    if (!_isSpeaking && _currentCardId == null && !_isLoadingAudio) return;
    _isSpeaking = false;
    _isLoadingAudio = false;
    _currentCardId = null;
    if (!_disposed) notifyListeners();
  }
}
