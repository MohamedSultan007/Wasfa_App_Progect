import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:wasfa/core/voice/gemini_tts_service.dart';
import 'package:wasfa/core/voice/voice_assistant_service.dart';

class _DelayedSpeech implements GeminiTtsEngine {
  final requests = <String, Completer<void>>{};
  @override
  Future<void> play(String text) => (requests[text] = Completer<void>()).future;
  @override
  Future<void> stop() async {}
  @override
  void setCompletionHandler(void Function() callback) {}
  @override
  void dispose() {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('a superseded generation cannot reset the next medicine', () async {
    final engine = _DelayedSpeech();
    final service = VoiceAssistantService(geminiEngine: engine);
    addTearDown(service.dispose);
    final first = service.speak(cardId: '1', text: 'First', languageCode: 'en');
    final next = service.speak(cardId: '2', text: 'Second', languageCode: 'en');
    await Future<void>.delayed(Duration.zero);
    engine.requests['First']!.completeError(
      const GeminiTtsException('network'),
    );
    await first;
    expect(service.currentCardId, '2');
    expect(service.isLoadingAudio, isTrue);
    await service.stop();
    engine.requests['Second']!.complete();
    await next;
    expect(service.currentCardId, isNull);
    expect(service.isLoadingAudio, isFalse);
  });

  for (final mime in ['audio/wav', 'audio/mpeg']) {
    test(
      '$mime survives a transient failure and is cached without a second header',
      () async {
        final dir = await Directory.systemTemp.createTemp('wasfa-format-');
        addTearDown(() => dir.delete(recursive: true));
        final bytes = mime == 'audio/wav'
            ? GeminiTtsService.wrapPcmAsWav(Uint8List(8))
            : Uint8List.fromList([0xff, 0xfb, 0x90, 0x64, 1, 2]);
        var calls = 0;
        final service = GeminiTtsService(
          cacheDirectory: dir,
          apiKey: ' test ',
          fallbackModels: ['model'],
          client: MockClient((req) async {
            expect(req.headers['x-goog-api-key'], 'test');
            if (++calls == 1) return http.Response('', 503);
            return http.Response(
              jsonEncode({
                'candidates': [
                  {
                    'content': {
                      'parts': [
                        {
                          'inlineData': {
                            'mimeType': mime,
                            'data': base64Encode(bytes),
                          },
                        },
                      ],
                    },
                  },
                ],
              }),
              200,
            );
          }),
        );
        addTearDown(service.dispose);
        expect(await service.synthesize('Hello'), bytes);
        expect(await service.synthesize('Hello'), bytes);
        expect(calls, 2);
        expect(
          (await dir.list().single).path,
          endsWith(mime == 'audio/wav' ? '.wav' : '.mp3'),
        );
      },
    );
  }
  test('empty markup is rejected and very long narration is bounded', () {
    expect(GeminiTtsService.sanitizeSpeechScript(' ** [] '), isEmpty);
    expect(
      GeminiTtsService.sanitizeSpeechScript('شرح الدواء. ' * 2000).length,
      lessThanOrEqualTo(3200),
    );
  });
}
