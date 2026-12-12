import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

const geminiTtsApiKey = String.fromEnvironment('GEMINI_API_KEY');

enum GeminiTtsFailure { other, network, missingKey, quota, server }

class GeminiTtsException implements Exception {
  const GeminiTtsException(
    this.message, [
    this.failure = GeminiTtsFailure.other,
  ]);

  final GeminiTtsFailure failure;

  final String message;

  @override
  String toString() => message;
}

class GeminiTtsService {
  GeminiTtsService({
    http.Client? client,
    String? apiKey,
    AudioPlayer? player,
    List<String>? fallbackModels,
    Directory? cacheDirectory,
    this.maxCacheFiles = 40,
  }) : _apiKey = (apiKey ?? geminiTtsApiKey).trim(),
       _fallbackModels = List.unmodifiable(
         fallbackModels ??
             const [
               'gemini-3.8-flash-lite-tts',
               'gemini-2.5-flash-preview-tts',
               'gemini-3.8-flash-tts',
             ],
       ),
       _providedCacheDirectory = cacheDirectory {
    _client = client;
    _player = player;
  }

  http.Client? _client;
  final String _apiKey;
  AudioPlayer? _player;
  final List<String> _fallbackModels;
  final Directory? _providedCacheDirectory;
  final int maxCacheFiles;
  final Map<String, Future<File>> _pendingFiles = {};
  Future<Directory>? _cacheDirectoryFuture;
  StreamSubscription<void>? _completionSubscription;
  void Function()? _completionCallback;
  bool _disposed = false;
  int _playbackRevision = 0;
  Future<void> _playerCommands = Future.value();

  http.Client get _http => _client ??= http.Client();
  AudioPlayer get _audioPlayer {
    final player = _player ??= AudioPlayer();
    _attachCompletionHandler(player);
    return player;
  }

  void setCompletionHandler(void Function() callback) {
    _completionCallback = callback;
    final player = _player;
    if (player != null) _attachCompletionHandler(player);
  }

  void _attachCompletionHandler(AudioPlayer player) {
    final callback = _completionCallback;
    if (callback == null) return;
    if (_completionSubscription != null) return;
    _completionSubscription = player.onPlayerComplete.listen((_) {
      _completionCallback?.call();
    });
  }

  static String sanitizeSpeechScript(String text) {
    var clean = text
        .replaceAll('—', '، ')
        .replaceAll(RegExp(r'[()\[\]{}•]'), '، ');
    clean = clean
        .replaceAll(RegExp(r'\s+'), ' ')
        .replaceAll(RegExp(r'،\s*,'), '،')
        .trim();
    clean = clean
        .replaceAll(
          RegExp(r'[\u200B-\u200F\u202A-\u202E\u2066-\u2069*#`]+'),
          '',
        )
        .trim();
    if (!RegExp(r'[\p{L}\p{N}]', unicode: true).hasMatch(clean)) return '';
    if (clean.length <= 3200) return clean;
    final end = clean.lastIndexOf(RegExp(r'[.!؟\n]'), 3199);
    if (end > 0) return clean.substring(0, end + 1);
    final space = clean.lastIndexOf(' ', 3199);
    return clean.substring(0, space > 0 ? space : 3199);
  }

  Future<Uint8List> synthesize(String text) async {
    final file = await _audioFileFor(sanitizeSpeechScript(text));
    return file.readAsBytes();
  }

  Future<File> _audioFileFor(String speech) {
    final stableHash = sha256.convert(utf8.encode(speech)).toString();
    return _pendingFiles.putIfAbsent(
      stableHash,
      () => _createOrLoadFile(speech, stableHash).whenComplete(() {
        _pendingFiles.remove(stableHash);
      }),
    );
  }

  Future<File> _createOrLoadFile(String speech, String stableHash) async {
    if (_disposed) {
      throw const GeminiTtsException('TTS service was disposed');
    }
    if (speech.isEmpty) {
      throw const GeminiTtsException('Speech text is empty');
    }
    final directory = await _cacheDirectory();
    await directory.create(recursive: true);
    var file = File('${directory.path}/$stableHash.wav');
    final mp3 = File('${directory.path}/$stableHash.mp3');
    if (await mp3.exists() && await mp3.length() > 0) return mp3;
    if (await file.exists() && await _isValidWav(file)) {
      debugPrint(
        '[GeminiTTS] model=DISK_CACHE generationMs=0 '
        'httpStatus=none cache=DISK_HIT',
      );
      await _trimCache(directory);
      return file;
    }
    if (await file.exists()) await file.delete();
    if (_apiKey.trim().isEmpty) {
      debugPrint(
        '[GeminiTTS] model=none generationMs=0 httpStatus=none '
        'cache=NETWORK failure=Gemini API key is not configured',
      );
      throw const GeminiTtsException(
        'Gemini API key is not configured',
        GeminiTtsFailure.missingKey,
      );
    }

    GeminiTtsException? lastFailure;
    final models = _fallbackModels.toList();
    var quotaResponses = 0;
    bool retried = false;
    for (var index = 0; index < models.length; index++) {
      final model = models[index];
      Future<void> retryTransient() async {
        if (retried || _disposed) return;
        retried = true;
        models.insert(index + 1, model);
        await Future<void>.delayed(const Duration(milliseconds: 350));
      }

      if (_disposed) {
        throw const GeminiTtsException('TTS service was disposed');
      }

      final timer = Stopwatch()..start();
      http.Response response;
      try {
        response = await _http
            .post(
              Uri.https(
                'generativelanguage.googleapis.com',
                '/v1beta/models/$model:generateContent',
              ),
              headers: {
                'content-type': 'application/json',
                'x-goog-api-key': _apiKey,
              },
              body: jsonEncode({
                'contents': [
                  {
                    'parts': [
                      {'text': speech},
                    ],
                  },
                ],
                'generationConfig': {
                  'responseModalities': ['AUDIO'],
                  'speechConfig': {
                    'voiceConfig': {
                      'prebuiltVoiceConfig': {'voiceName': 'Charon'},
                    },
                  },
                },
              }),
            )
            .timeout(const Duration(seconds: 35));
      } on TimeoutException {
        timer.stop();
        const reason = 'request timed out after 35 seconds';
        debugPrint(
          '[GeminiTTS] model=$model generationMs=${timer.elapsedMilliseconds} '
          'httpStatus=none cache=NETWORK failure=$reason',
        );
        lastFailure = GeminiTtsException(
          '$model: $reason',
          GeminiTtsFailure.network,
        );
        await retryTransient();
        continue;
      } on Exception catch (error) {
        timer.stop();
        final reason = error.toString();
        debugPrint(
          '[GeminiTTS] model=$model generationMs=${timer.elapsedMilliseconds} '
          'httpStatus=none cache=NETWORK failure=$reason',
        );
        lastFailure = GeminiTtsException(
          '$model: $reason',
          error is SocketException || error is http.ClientException
              ? GeminiTtsFailure.network
              : GeminiTtsFailure.other,
        );
        await retryTransient();
        continue;
      }

      final statusCode = response.statusCode;
      if (statusCode < 200 || statusCode >= 300) {
        timer.stop();
        final reason = 'HTTP $statusCode';
        debugPrint(
          '[GeminiTTS] model=$model generationMs=${timer.elapsedMilliseconds} '
          'httpStatus=$statusCode cache=NETWORK failure=$reason',
        );
        lastFailure = GeminiTtsException(
          '$model: $reason',
          switch (statusCode) {
            429 => GeminiTtsFailure.quota,
            >= 500 => GeminiTtsFailure.server,
            _ => GeminiTtsFailure.other,
          },
        );
        if (statusCode == 429) {
          quotaResponses++;
        } else if (statusCode >= 500) {
          await retryTransient();
        } else if (statusCode != 404) {
          throw lastFailure;
        }
        continue;
      }

      Uint8List? wav;
      String? failureReason;
      try {
        final decoded = jsonDecode(response.body);
        final candidates = decoded is Map<String, dynamic>
            ? decoded['candidates']
            : null;
        if (candidates is List && candidates.isNotEmpty) {
          final candidate = candidates.first;
          final content = candidate is Map<String, dynamic>
              ? candidate['content']
              : null;
          final parts = content is Map<String, dynamic>
              ? content['parts']
              : null;
          if (parts is List) {
            for (final part in parts) {
              if (part is! Map<String, dynamic>) continue;
              final inline = part['inlineData'];
              if (inline is! Map<String, dynamic>) continue;
              final data = inline['data'];
              if (data is! String) continue;
              final raw = base64Decode(data);
              final mime = (inline['mimeType'] ?? '').toString().toLowerCase();
              if (raw.isEmpty) continue;
              final type = mime.split(';').first.trim();
              final riff =
                  raw.length >= 12 &&
                  String.fromCharCodes(raw.take(4)) == 'RIFF' &&
                  String.fromCharCodes(raw.sublist(8, 12)) == 'WAVE';
              if (riff && raw.length > 44) {
                wav = raw;
              } else if (type == 'audio/mpeg' || type == 'audio/mp3') {
                wav = raw;
                file = mp3;
              } else if (type == 'audio/l16' || type == 'audio/pcm') {
                if (raw.length.isOdd) continue;
                wav = wrapPcmAsWav(raw, sampleRate: _sampleRate(mime));
              } else {
                continue;
              }
              break;
            }
          }
        }
        if (wav == null) failureReason = 'response contained no audio data';
      } on FormatException {
        failureReason = 'response was not valid audio JSON';
      }

      if (failureReason != null || wav == null) {
        timer.stop();
        final reason = failureReason ?? 'response contained no audio data';
        debugPrint(
          '[GeminiTTS] model=$model generationMs=${timer.elapsedMilliseconds} '
          'httpStatus=$statusCode cache=NETWORK failure=$reason',
        );
        lastFailure = GeminiTtsException('$model: $reason');
        continue;
      }

      final temporaryFile = File('${file.path}.tmp');
      await temporaryFile.writeAsBytes(wav, flush: true);
      await temporaryFile.rename(file.path);
      timer.stop();
      debugPrint(
        '[GeminiTTS] model=$model generationMs=${timer.elapsedMilliseconds} '
        'httpStatus=$statusCode cache=NETWORK',
      );
      await _trimCache(directory);
      return file;
    }

    // A mixed failure (e.g. 503 followed by 429) is not quota exhaustion.
    if (lastFailure?.failure == GeminiTtsFailure.quota &&
        quotaResponses != models.length) {
      throw const GeminiTtsException(
        'Gemini TTS models returned mixed failures',
      );
    }
    throw lastFailure ??
        const GeminiTtsException('All Gemini TTS models failed');
  }

  Future<Directory> _cacheDirectory() =>
      _cacheDirectoryFuture ??= _providedCacheDirectory == null
      ? getTemporaryDirectory().then(
          (directory) => Directory('${directory.path}/wasfa_tts_cache'),
        )
      : Future.value(_providedCacheDirectory);

  Future<bool> _isValidWav(File file) async {
    if (await file.length() <= 44) return false;
    final header = await file
        .openRead(0, 12)
        .fold<List<int>>([], (bytes, chunk) => bytes..addAll(chunk));
    return header.length == 12 &&
        String.fromCharCodes(header.take(4)) == 'RIFF' &&
        String.fromCharCodes(header.skip(8)) == 'WAVE';
  }

  Future<void> _trimCache(Directory directory) async {
    if (maxCacheFiles < 1) return;
    final files = <({File file, DateTime modified})>[];
    await for (final entity in directory.list(followLinks: false)) {
      if (entity is! File ||
          !(entity.path.endsWith('.wav') || entity.path.endsWith('.mp3'))) {
        continue;
      }
      files.add((file: entity, modified: (await entity.stat()).modified));
    }
    if (files.length <= maxCacheFiles) return;
    files.sort((left, right) => left.modified.compareTo(right.modified));
    for (final entry in files.take(files.length - maxCacheFiles)) {
      await entry.file.delete();
    }
  }

  Future<void> _queuePlayer(Future<void> Function() action) {
    final next = _playerCommands.then((_) => action());
    _playerCommands = next.catchError((Object _) {});
    return next;
  }

  Future<void> play(String text) async {
    final revision = ++_playbackRevision;
    final file = await _audioFileFor(sanitizeSpeechScript(text));
    await _queuePlayer(() async {
      if (_disposed || revision != _playbackRevision) return;
      final player = _audioPlayer;
      await player.setAudioContext(
        AudioContext(
          android: const AudioContextAndroid(
            contentType: AndroidContentType.speech,
            usageType: AndroidUsageType.media,
            audioFocus: AndroidAudioFocus.gainTransient,
          ),
        ),
      );
      if (_disposed || revision != _playbackRevision) return;
      await player.play(DeviceFileSource(file.path));
    });
  }

  Future<void> stop() {
    _playbackRevision++;
    return _queuePlayer(() async {
      await _player?.stop();
    });
  }

  static Uint8List wrapPcmAsWav(
    Uint8List pcm, {
    int sampleRate = 24000,
    int channels = 1,
    int bitsPerSample = 16,
  }) {
    final byteRate = sampleRate * channels * bitsPerSample ~/ 8;
    final blockAlign = channels * bitsPerSample ~/ 8;
    final output = Uint8List(44 + pcm.length);
    final view = ByteData.sublistView(output);
    output.setRange(0, 4, ascii.encode('RIFF'));
    view.setUint32(4, 36 + pcm.length, Endian.little);
    output.setRange(8, 12, ascii.encode('WAVE'));
    output.setRange(12, 16, ascii.encode('fmt '));
    view.setUint32(16, 16, Endian.little);
    view.setUint16(20, 1, Endian.little);
    view.setUint16(22, channels, Endian.little);
    view.setUint32(24, sampleRate, Endian.little);
    view.setUint32(28, byteRate, Endian.little);
    view.setUint16(32, blockAlign, Endian.little);
    view.setUint16(34, bitsPerSample, Endian.little);
    output.setRange(36, 40, ascii.encode('data'));
    view.setUint32(40, pcm.length, Endian.little);
    output.setRange(44, output.length, pcm);
    return output;
  }

  int _sampleRate(String mime) {
    final match = RegExp(r'rate=(\d+)').firstMatch(mime);
    return match == null ? 24000 : int.tryParse(match.group(1)!) ?? 24000;
  }

  void dispose() {
    _disposed = true;
    _completionSubscription?.cancel();
    if (_player != null) {
      unawaited(
        _queuePlayer(() => _player!.dispose()).catchError((Object _) {}),
      );
    }
    _client?.close();
  }
}
