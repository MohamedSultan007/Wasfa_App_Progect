import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:image/image.dart' as image_codec;
import 'package:wasfa/core/ai/gemini_prescription_service.dart';
import 'package:wasfa/core/ai/prescription_models.dart';

void main() {
  test('compresses the request and recovers from 503 on the primary model', () async {
    final directory = await Directory.systemTemp.createTemp(
      'wasfa-image-retry-',
    );
    addTearDown(() => directory.delete(recursive: true));
    final file = File('${directory.path}/rx.png');
    await file.writeAsBytes(
      image_codec.encodePng(image_codec.Image(width: 2000, height: 1000)),
    );
    final attempts = <String>[];
    final retries = <int>[];
    final service = GeminiPrescriptionService(
      apiKey: 'test-key',
      model: 'primary-model',
      fallbackModels: const ['flash'],
      retryDelay: (attempt) {
        retries.add(attempt);
        return Duration.zero;
      },
      client: MockClient((request) async {
        attempts.add(request.url.path);
        final body = jsonDecode(request.body);
        final schema =
            body['generationConfig']['responseSchema']['properties']['medicines']['items'];
        expect(
          schema['required'],
          containsAll(['englishTradeName', 'activeIngredientEn', 'dosageForm']),
        );
        final inline = body['contents'][0]['parts'][1]['inlineData'];
        expect(inline['mimeType'], 'image/jpeg');
        final decoded = image_codec.decodeJpg(
          base64Decode(inline['data'] as String),
        )!;
        expect((decoded.width, decoded.height), (1600, 800));
        return attempts.length == 1
            ? http.Response('', 503)
            : http.Response(
                _geminiResponse(_validPrescriptionJson),
                200,
                headers: {'content-type': 'application/json; charset=utf-8'},
              );
      }),
    );
    addTearDown(service.close);
    var retryEvents = 0;
    final reading = await service.readPrescription(
      file,
      onRetrying: () => retryEvents++,
    );
    expect(reading.medicines, hasLength(1));
    expect(
      attempts,
      List.filled(2, '/v1beta/models/primary-model:generateContent'),
    );
    expect(retries, [0]);
    expect(retryEvents, 1);
  });

  group('PrescriptionReading.fromJson', () {
    test('parses a complete prescription', () {
      final result = PrescriptionReading.fromJson(_validPrescriptionJson);

      expect(result.medicines, hasLength(1));
      expect(result.medicines.single.brandName, 'اسم مكتوب');
      expect(result.medicines.single.dosage, '5 mg مرتين يومياً');
      expect(result.medicines.single.confidence, 'high');
      expect(result.readabilityWarnings, ['الإضاءة ضعيفة']);
    });

    test('preserves low-confidence candidates for pharmacist review', () {
      final result = PrescriptionReading.fromJson(
        _validPrescriptionJson.replaceFirst(
          '"confidence": "high",\n    "uncertainFields": []',
          '"confidence": "low",\n    "uncertainFields": ["dosage"]',
        ),
      );

      expect(result.medicines.single.confidence, 'low');
      expect(result.medicines.single.dosage, '5 mg مرتين يومياً');
      expect(result.medicines.single.needsReviewFor('dosage'), isTrue);
    });

    test('uses unreadable only for truly empty fields', () {
      final result = PrescriptionReading.fromJson(
        _validPrescriptionJson.replaceFirst(
          '"dosage": "5 mg مرتين يومياً"',
          '"dosage": ""',
        ),
      );

      expect(result.medicines.single.dosage, unclearValue);
      expect(result.medicines.single.uncertainFields, contains('dosage'));
    });

    test('rejects malformed JSON', () {
      expect(
        () => PrescriptionReading.fromJson('{not json'),
        throwsFormatException,
      );
    });
  });

  test('turns network failures into a clear Egyptian Arabic message', () async {
    final temporaryDirectory = await Directory.systemTemp.createTemp(
      'wasfa-prescription-test-',
    );
    final image = File('${temporaryDirectory.path}/prescription.jpg');
    await image.writeAsBytes([1, 2, 3]);
    final client = _FailingClient();
    final service = GeminiPrescriptionService(
      client: client,
      apiKey: 'test-key',
    );

    addTearDown(() async {
      client.close();
      await temporaryDirectory.delete(recursive: true);
    });

    await expectLater(
      service.readPrescription(image),
      throwsA(
        isA<PrescriptionServiceException>().having(
          (error) => error.message,
          'message',
          contains('مشكلة في الاتصال'),
        ),
      ),
    );
  });

  test('maps malformed Gemini content to a safe user-facing message', () async {
    final temporaryDirectory = await Directory.systemTemp.createTemp(
      'wasfa-prescription-test-',
    );
    final image = File('${temporaryDirectory.path}/prescription.jpg');
    await image.writeAsBytes([1, 2, 3]);
    final client = _ResponseClient(_geminiResponse('not-json'));
    final service = GeminiPrescriptionService(
      client: client,
      apiKey: 'test-key',
    );

    addTearDown(() async {
      client.close();
      await temporaryDirectory.delete(recursive: true);
    });

    await expectLater(
      service.readPrescription(image),
      throwsA(
        isA<PrescriptionServiceException>().having(
          (error) => error.message,
          'message',
          contains('مش مفهوم'),
        ),
      ),
    );
  });

  test(
    'uses the live-verified primary model and structured image request',
    () async {
      expect(geminiModel, 'gemini-4-hydrogen');
      expect(geminiFallbackModels, [
        'gemini-3.8-flash',
        'gemini-3.5-flash',
        'gemini-3.7-flash',
        'gemini-3.6-flash',
      ]);
      final temporaryDirectory = await Directory.systemTemp.createTemp(
        'wasfa-prescription-test-',
      );
      final image = File('${temporaryDirectory.path}/prescription.jpg');
      await image.writeAsBytes([1, 2, 3]);
      final client = _ResponseClient(_geminiResponse(_validPrescriptionJson));
      final service = GeminiPrescriptionService(
        client: client,
        apiKey: 'test-key',
      );

      addTearDown(() async {
        client.close();
        await temporaryDirectory.delete(recursive: true);
      });

      await service.readPrescription(image);

      expect(client.requestUrl.path, contains('/models/gemini-4-hydrogen:'));
      final body = jsonDecode(client.requestBody) as Map<String, dynamic>;
      final parts =
          ((body['contents'] as List).single as Map<String, dynamic>)['parts']
              as List;
      expect(parts.length, 2);
      expect(
        (parts.first as Map<String, dynamic>)['text'],
        contains('best candidate'),
      );
      expect(
        ((parts.last as Map<String, dynamic>)['inlineData']
            as Map<String, dynamic>)['mimeType'],
        'image/jpeg',
      );
      expect(
        ((body['generationConfig']
            as Map<String, dynamic>)['responseMimeType']),
        'application/json',
      );
    },
  );

  test('tries the configured fallback models in order', () async {
    final temporaryDirectory = await Directory.systemTemp.createTemp(
      'wasfa-prescription-fallback-order-',
    );
    final image = File('${temporaryDirectory.path}/prescription.jpg');
    await image.writeAsBytes([1, 2, 3]);
    final client = _SequencedClient([
      (404, ''),
      (404, ''),
      (404, ''),
      (404, ''),
      (200, _geminiResponse(_validPrescriptionJson)),
    ]);
    final service = GeminiPrescriptionService(
      client: client,
      apiKey: 'test-key',
    );

    addTearDown(() async {
      client.close();
      await temporaryDirectory.delete(recursive: true);
    });

    await service.readPrescription(image);

    expect(client.requestUrls.map((uri) => uri.path), [
      contains('/models/gemini-4-hydrogen:generateContent'),
      contains('/models/gemini-3.8-flash:generateContent'),
      contains('/models/gemini-3.5-flash:generateContent'),
      contains('/models/gemini-3.7-flash:generateContent'),
      contains('/models/gemini-3.6-flash:generateContent'),
    ]);
  });

  test('retries the primary model after a timeout exception', () async {
    final temporaryDirectory = await Directory.systemTemp.createTemp(
      'wasfa-prescription-timeout-retry-',
    );
    final image = File('${temporaryDirectory.path}/prescription.jpg');
    await image.writeAsBytes([1, 2, 3]);
    final client = _TimeoutThenSuccessClient(
      _geminiResponse(_validPrescriptionJson),
    );
    final service = GeminiPrescriptionService(
      client: client,
      apiKey: 'test-key',
      retryDelay: (_) => Duration.zero,
    );

    addTearDown(() async {
      client.close();
      await temporaryDirectory.delete(recursive: true);
    });

    expect((await service.readPrescription(image)).medicines, hasLength(1));
    expect(client.requestUrls.map((uri) => uri.path), [
      contains('/models/gemini-4-hydrogen:generateContent'),
      contains('/models/gemini-4-hydrogen:generateContent'),
    ]);
  });

  test('retries the primary model after a retryable HTTP status', () async {
    final temporaryDirectory = await Directory.systemTemp.createTemp(
      'wasfa-prescription-fallback-',
    );
    final image = File('${temporaryDirectory.path}/prescription.jpg');
    await image.writeAsBytes([1, 2, 3]);
    final client = _SequencedClient([
      (429, ''),
      (200, _geminiResponse(_validPrescriptionJson)),
    ]);
    final service = GeminiPrescriptionService(
      client: client,
      apiKey: 'test-key',
      retryDelay: (_) => Duration.zero,
      model: 'primary-model',
      fallbackModels: const ['fallback-model'],
    );

    addTearDown(() async {
      client.close();
      await temporaryDirectory.delete(recursive: true);
    });

    final result = await service.readPrescription(image);

    expect(result.medicines, hasLength(1));
    expect(client.requestUrls.map((uri) => uri.path), [
      contains('/models/primary-model:generateContent'),
      contains('/models/primary-model:generateContent'),
    ]);
  });

  test('falls back after 404 and 503 statuses too', () async {
    final temporaryDirectory = await Directory.systemTemp.createTemp(
      'wasfa-prescription-fallback-codes-',
    );
    final image = File('${temporaryDirectory.path}/prescription.jpg');
    await image.writeAsBytes([1, 2, 3]);
    final clients = <_SequencedClient>[];

    addTearDown(() async {
      for (final client in clients) {
        client.close();
      }
      await temporaryDirectory.delete(recursive: true);
    });

    for (final status in [404, 503]) {
      final client = _SequencedClient([
        (status, ''),
        if (status == 503) ...[(503, ''), (503, '')],
        (200, _geminiResponse(_validPrescriptionJson)),
      ]);
      clients.add(client);
      final service = GeminiPrescriptionService(
        client: client,
        apiKey: 'test-key',
        retryDelay: (_) => Duration.zero,
        model: 'primary-model',
        fallbackModels: const ['fallback-model'],
      );

      expect((await service.readPrescription(image)).medicines, hasLength(1));
      expect(client.requestUrls, hasLength(status == 503 ? 4 : 2));
      expect(
        client.requestUrls.last.path,
        contains('/models/fallback-model:generateContent'),
      );
    }
  });

  test(
    'stops without trying fallbacks for non-retryable HTTP errors',
    () async {
      final temporaryDirectory = await Directory.systemTemp.createTemp(
        'wasfa-prescription-no-retry-',
      );
      final image = File('${temporaryDirectory.path}/prescription.jpg');
      await image.writeAsBytes([1, 2, 3]);
      final client = _SequencedClient([(400, '')]);
      final service = GeminiPrescriptionService(
        client: client,
        apiKey: 'test-key',
        model: 'primary-model',
        fallbackModels: const ['fallback-model'],
      );

      addTearDown(() async {
        client.close();
        await temporaryDirectory.delete(recursive: true);
      });

      await expectLater(
        service.readPrescription(image),
        throwsA(isA<PrescriptionServiceException>()),
      );
      expect(client.requestUrls, hasLength(1));
    },
  );
}

const _validPrescriptionJson = '''
{
  "medicines": [{
    "brandName": "اسم مكتوب",
    "activeIngredientGuess": "bisoprolol",
    "dosage": "5 mg مرتين يومياً",
    "frequency": "مرتين يومياً",
    "mealTiming": "غير محدد",
    "duration": "أسبوع",
    "simpleArabicInstruction": "حضرتك راجع الصيدلي عشان التفاصيل مش واضحة.",
    "confidence": "high",
    "uncertainFields": []
  }],
  "readabilityWarnings": ["الإضاءة ضعيفة"]
}
''';

class _FailingClient extends http.BaseClient {
  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    throw http.ClientException('network unavailable');
  }
}

class _ResponseClient extends http.BaseClient {
  _ResponseClient(this.responseBody);

  final String responseBody;
  late Uri requestUrl;
  late String requestBody;

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    requestUrl = request.url;
    requestBody = utf8.decode(
      await request.finalize().fold<List<int>>(
        [],
        (bytes, chunk) => bytes..addAll(chunk),
      ),
    );
    return http.StreamedResponse(Stream.value(utf8.encode(responseBody)), 200);
  }
}

class _SequencedClient extends http.BaseClient {
  _SequencedClient(this.responses);

  final List<(int, String)> responses;
  final List<Uri> requestUrls = [];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    requestUrls.add(request.url);
    await request.finalize().drain<void>();
    final (statusCode, body) = responses[requestUrls.length - 1];
    return http.StreamedResponse(Stream.value(utf8.encode(body)), statusCode);
  }
}

class _TimeoutThenSuccessClient extends http.BaseClient {
  _TimeoutThenSuccessClient(this.responseBody);

  final String responseBody;
  final List<Uri> requestUrls = [];

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    requestUrls.add(request.url);
    await request.finalize().drain<void>();
    if (requestUrls.length == 1) throw TimeoutException('request timed out');
    return http.StreamedResponse(Stream.value(utf8.encode(responseBody)), 200);
  }
}

String _geminiResponse(String text) {
  return jsonEncode({
    'candidates': [
      {
        'content': {
          'parts': [
            {'text': text},
          ],
        },
      },
    ],
  });
}
