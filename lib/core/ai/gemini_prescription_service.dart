import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:image/image.dart' as image_codec;

import 'prescription_models.dart';

const geminiApiKey = String.fromEnvironment('GEMINI_API_KEY');
const geminiModel = String.fromEnvironment(
  'GEMINI_MODEL',
  defaultValue: 'gemini-4-hydrogen',
);
const geminiFallbackModels = [
  'gemini-3.8-flash',
  'gemini-3.5-flash',
  'gemini-3.7-flash',
  'gemini-3.6-flash',
];

class PrescriptionServiceException implements Exception {
  const PrescriptionServiceException(this.message);

  final String message;

  @override
  String toString() => message;
}

class GeminiPrescriptionService {
  GeminiPrescriptionService({
    http.Client? client,
    String? apiKey,
    String? model,
    List<String> fallbackModels = geminiFallbackModels,
    Duration Function(int retry)? retryDelay,
  }) : _apiKey = apiKey ?? geminiApiKey,
       _model = model ?? geminiModel,
       _fallbackModels = List.unmodifiable(fallbackModels),
       _retryDelay = retryDelay ?? _backoff {
    _client = client;
  }

  http.Client? _client;
  final String _apiKey;
  final String _model;
  final List<String> _fallbackModels;
  final Duration Function(int retry) _retryDelay;

  http.Client get _httpClient => _client ??= http.Client();

  void close() => _client?.close();

  Future<PrescriptionReading> readPrescription(
    File image, {
    String languageCode = 'ar',
    VoidCallback? onReading,
    VoidCallback? onRetrying,
    Future<void>? abortTrigger,
  }) async {
    if (_apiKey.trim().isEmpty) {
      throw PrescriptionServiceException(
        _serviceMessage(languageCode, 'noKey'),
      );
    }

    try {
      var aborted = false;
      unawaited(abortTrigger?.then((_) => aborted = true));
      void checkAborted() {
        if (aborted) throw http.RequestAbortedException();
      }

      checkAborted();
      final original = await image.readAsBytes();
      final compressed = await compute(_compressImage, original);
      checkAborted();
      final bytes = compressed ?? original;
      onReading?.call();
      final requestBody = jsonEncode({
        'contents': [
          {
            'role': 'user',
            'parts': [
              {'text': _prompt(languageCode)},
              {
                'inlineData': {
                  'mimeType': compressed == null
                      ? _mimeTypeFor(image.path)
                      : 'image/jpeg',
                  'data': base64Encode(bytes),
                },
              },
            ],
          },
        ],
        'generationConfig': {
          'responseMimeType': 'application/json',
          'responseSchema': _responseSchema(languageCode),
        },
      });
      var lastRetryableStatus = 0;
      var timedOut = false;
      for (final (index, model) in _modelChain.indexed) {
        final attempts = index == 0 ? 3 : 1;
        for (var attempt = 0; attempt < attempts; attempt++) {
          checkAborted();
          if (attempt > 0) {
            onRetrying?.call();
            await _waitForRetry(_retryDelay(attempt - 1), abortTrigger);
            checkAborted();
            onReading?.call();
          }
          final requestAbort = Completer<void>();
          bool finished = false;
          unawaited(
            abortTrigger?.then((_) {
              if (!finished && !requestAbort.isCompleted) {
                requestAbort.complete();
              }
            }),
          );
          try {
            final request =
                http.AbortableRequest(
                    'POST',
                    Uri.https(
                      'generativelanguage.googleapis.com',
                      '/v1beta/models/$model:generateContent',
                    ),
                    abortTrigger: requestAbort.future,
                  )
                  ..headers.addAll({
                    'content-type': 'application/json',
                    'x-goog-api-key': _apiKey,
                  })
                  ..body = requestBody;
            final response = await _httpClient
                .send(request)
                .then(http.Response.fromStream)
                .timeout(Duration(seconds: index == 0 ? 50 : 35));
            checkAborted();
            if (response.statusCode >= 200 && response.statusCode < 300) {
              return _parseResponse(response.body, languageCode);
            }
            lastRetryableStatus = response.statusCode;
            if (response.statusCode == 404) break;
            if (!const {429, 500, 503, 504}.contains(response.statusCode)) {
              throw PrescriptionServiceException(
                _serviceMessage(languageCode, 'failed'),
              );
            }
          } on TimeoutException {
            timedOut = true;
            if (!requestAbort.isCompleted) requestAbort.complete();
          } finally {
            finished = true;
          }
        }
      }

      throw PrescriptionServiceException(
        _serviceMessage(
          languageCode,
          timedOut
              ? 'slow'
              : lastRetryableStatus == 429
              ? 'busy'
              : 'failed',
        ),
      );
    } on PrescriptionServiceException {
      rethrow;
    } on FormatException {
      throw PrescriptionServiceException(
        _serviceMessage(languageCode, 'invalid'),
      );
    } on SocketException {
      throw PrescriptionServiceException(
        _serviceMessage(languageCode, 'network'),
      );
    } on http.ClientException {
      throw PrescriptionServiceException(
        _serviceMessage(languageCode, 'connection'),
      );
    } on Exception {
      throw PrescriptionServiceException(
        _serviceMessage(languageCode, 'generic'),
      );
    }
  }

  List<String> get _modelChain => [
    _model,
    ..._fallbackModels.where((model) => model != _model),
  ];

  static PrescriptionReading _parseResponse(String body, String languageCode) {
    final decodedResponse = jsonDecode(body);
    if (decodedResponse is! Map<String, dynamic>) {
      throw const FormatException('Invalid Gemini response.');
    }
    final candidates = decodedResponse['candidates'];
    if (candidates is! List || candidates.isEmpty) {
      throw const FormatException('Gemini returned no candidates.');
    }
    final candidate = candidates.first;
    if (candidate is! Map<String, dynamic>) {
      throw const FormatException('Invalid Gemini candidate.');
    }
    final content = candidate['content'];
    if (content is! Map<String, dynamic> || content['parts'] is! List) {
      throw const FormatException('Invalid Gemini content.');
    }
    final text = (content['parts'] as List)
        .whereType<Map<String, dynamic>>()
        .map((part) => part['text'])
        .whereType<String>()
        .join();
    if (text.isEmpty) {
      throw const FormatException('Gemini returned empty content.');
    }
    return PrescriptionReading.fromJson(
      text,
      unreadableValue: languageCode == 'ar' ? unclearValue : unreadableValueEn,
    );
  }

  static Duration _backoff(int retry) =>
      Duration(milliseconds: (1500 << retry) + Random().nextInt(501));

  static Future<void> _waitForRetry(
    Duration delay,
    Future<void>? abortTrigger,
  ) async {
    final elapsed = Completer<void>();
    final timer = Timer(delay, elapsed.complete);
    try {
      await Future.any([elapsed.future, ?abortTrigger]);
    } finally {
      timer.cancel();
    }
  }

  static Uint8List? _compressImage(Uint8List bytes) {
    final decoded = image_codec.decodeImage(bytes);
    if (decoded == null) return null;
    final oriented = image_codec.bakeOrientation(decoded);
    final width = oriented.width;
    final height = oriented.height;
    final resized = max(width, height) <= 1600
        ? oriented
        : image_codec.copyResize(
            oriented,
            width: width >= height ? 1600 : null,
            height: height > width ? 1600 : null,
            interpolation: image_codec.Interpolation.average,
          );
    return image_codec.encodeJpg(resized, quality: 85);
  }

  static String _mimeTypeFor(String path) {
    final extension = path.split('.').last.toLowerCase();
    return switch (extension) {
      'png' => 'image/png',
      'webp' => 'image/webp',
      _ => 'image/jpeg',
    };
  }

  static String _prompt(String languageCode) {
    if (languageCode != 'ar') {
      return '''
Read only what is visible in this image. This is likely an Egyptian medical prescription (Rx), often written in fast connected cursive with Arabic and Latin mixed together. Carefully separate each line, preserve the original spelling, and compare letter shapes without treating a familiar brand as proof. Egyptian examples may include Concor, Antodine, Hibiotic, Augmentin, Panadol, Cataflam, Glucophage, and Controloc; these are reading references only, never a reason to fill in missing text.
For every medicine and dose, provide the closest visible candidate even when uncertain. Keep that best guess in the corresponding field, set confidence to medium or low as appropriate, and set uncertainFields for the parts that need a person to check. Use "Unreadable" only when a field is genuinely blank or impossible to read. Pay special attention to similar handwritten characters, decimal points, units, frequency marks, and Arabic numerals.
Do not diagnose or invent a medicine, dose, schedule, duration, or active ingredient. Keep the written candidate separate from any interpretation. For every medicine, always fill purposeAr and purposeEn with exactly one or two complete, clear sentences explaining what the medicine treats and, simply, how it works in the body. Never use only a category or two-word fragment. Only state a purpose when the medicine identity is sufficiently clear; if it is not, say that the use cannot be confirmed and ask the patient to check with a pharmacist. Do not imply that the patient has a condition or that the medicine is appropriate for them. simpleArabicInstruction must explain the visible dose and schedule when present, say calmly when they are not specified, mention food timing when visible, and remind the patient to check unclear details with a pharmacist. Write this instruction in the app's English interface language. Use mealTiming exactly as one of: "Before food", "After food", "With food", "Not specified", or "Unreadable".
Preserve any written route and dosage form in dosage. In mealTimingEvidence, quote the exact visible food-timing words from this medicine's line, or return an empty string. For a non-oral medicine with no written food timing, use "Not specified" and omit food advice from simpleArabicInstruction.
For each medicine, provide englishTradeName and activeIngredientEn in English alongside the visible original text. Use an empty string for unknown names or ingredients. Classify dosageForm only when supported by the prescription or an unambiguous product identity; keep the written specific form in dosage. Use unknown for an uncertain form.
Mention blur, poor lighting, or cropping in readabilityWarnings. Return only JSON matching the schema.
''';
    }

    return '''
اقرأ المكتوب الظاهر فقط. دي غالباً روشتة مصرية (Rx) بخط متصل وسريع، وممكن تجمع عربي وإنجليزي في نفس السطر. افصل كل سطر، وحافظ على تهجئة الاسم زي ما ظاهر، وقارن أشكال الحروف من غير ما تعتبر الاسم التجاري المألوف دليل كافي. أمثلة أسماء مصرية للمساعدة في قراءة الحروف فقط: Concor وAntodine وHibiotic وAugmentin وPanadol وCataflam وGlucophage وControloc؛ ممنوع تكمل أي جزء ناقص اعتماداً على الأمثلة دي.
اكتب أقرب قراءة مرشحة (best candidate) لكل دواء وجرعة حتى لو الخط صعب. احتفظ بأفضل تخمين في الخانة المناسبة، وحدد الثقة بـ high أو medium أو low، واكتب الخانات اللي محتاجة مراجعة بشرية في uncertainFields. استخدم «غير مقروء» فقط لو الخانة فاضية فعلاً أو مستحيل قراءتها. ركّز على الحروف المتشابهة، والنقط العشرية، والوحدات، وعلامات التكرار، والأرقام العربية.
ما تشخّصش وما تخترعش دواء أو جرعة أو مواعيد أو مدة أو مادة فعالة. افصل المكتوب عن أي تفسير. لكل دواء، املأ purposeAr وpurposeEn دايماً بجملة إلى جملتين كاملتين وواضحتين بالعامية المصرية الهادية تشرح الدواء ده بيعالج إيه وبيشتغل إزاي في الجسم ببساطة، حتى لو الجرعة مش مكتوبة. ممنوع نهائياً كلمة واحدة أو عبارة من كلمتين فقط أو ترك الوصف فارغاً. اذكر الفايدة فقط لو هوية الدواء واضحة بدرجة كافية؛ لو مش متأكد، وضّح إن الاستخدام مش ممكن يتأكد واطلب سؤال الصيدلي. ما توحيش إن المريض عنده مرض معين أو إن الدواء مناسب لحالته. خلي simpleArabicInstruction يشرح الجرعة والمواعيد المكتوبة، ويقول بهدوء لو مش محددة، ويذكر علاقة الأكل لو واضحة، ويفكّر المستخدم بمراجعة الصيدلي لو في حاجة مش مؤكدة. اكتب التعليمات بالعامية المصرية المهذبة وخاطب المستخدم بـ«حضرتك». استخدم mealTiming واحدة فقط من: «قبل الأكل»، «بعد الأكل»، «مع الأكل»، «غير محدد»، «غير مقروء».
حافظ على طريقة الاستخدام والشكل الصيدلي المكتوبين في خانة dosage. في mealTimingEvidence انقل عبارة الأكل حرفياً من سطر الدواء لو مكتوبة، أو اتركها فارغة. لو الدواء غير فموي وعلاقة الأكل مش مكتوبة، استخدم «غير محدد» ولا تضف تعليمات عن الأكل.
لكل دواء سجّل englishTradeName وactiveIngredientEn بالإنجليزية بجانب النص الأصلي. استخدم نصاً فارغاً إذا تعذّر التعرّف عليهما. سجّل dosageForm فقط إذا كان الشكل واضحاً في الروشتة أو من منتج معروف بلا التباس، واكتب الشكل التفصيلي في dosage لو كان مكتوباً، واستخدم unknown لو الشكل غير مؤكد.
اكتب readabilityWarnings لو الصورة مهزوزة أو الإضاءة ضعيفة أو الصورة مقصوصة. أعد JSON مطابقاً للمخطط فقط.
''';
  }

  static Map<String, Object?> _responseSchema(String languageCode) {
    final mealTimings = languageCode == 'ar'
        ? [...allowedMealTimings, unclearValue]
        : [...allowedMealTimingsEn, unreadableValueEn];
    return {
      'type': 'OBJECT',
      'properties': {
        'medicines': {
          'type': 'ARRAY',
          'items': {
            'type': 'OBJECT',
            'properties': {
              'brandName': {'type': 'STRING'},
              'englishTradeName': {'type': 'STRING'},
              'activeIngredientEn': {'type': 'STRING'},
              'dosageForm': {
                'type': 'STRING',
                'enum': [
                  'topical',
                  'ophthalmic',
                  'oral_solid',
                  'oral_liquid',
                  'injection',
                  'inhalation',
                  'suppository',
                  'unknown',
                ],
              },
              'activeIngredientGuess': {'type': 'STRING'},
              'dosage': {'type': 'STRING'},
              'frequency': {'type': 'STRING'},
              'mealTiming': {'type': 'STRING', 'enum': mealTimings},
              'mealTimingEvidence': {'type': 'STRING'},
              'duration': {'type': 'STRING'},
              'simpleArabicInstruction': {'type': 'STRING'},
              'purposeAr': {'type': 'STRING'},
              'purposeEn': {'type': 'STRING'},
              'confidence': {
                'type': 'STRING',
                'enum': ['high', 'medium', 'low'],
              },
              'uncertainFields': {
                'type': 'ARRAY',
                'items': {'type': 'STRING'},
              },
            },
            'required': [
              'brandName',
              'englishTradeName',
              'activeIngredientEn',
              'dosageForm',
              'activeIngredientGuess',
              'dosage',
              'frequency',
              'mealTiming',
              'mealTimingEvidence',
              'duration',
              'simpleArabicInstruction',
              'purposeAr',
              'purposeEn',
              'confidence',
              'uncertainFields',
            ],
          },
        },
        'readabilityWarnings': {
          'type': 'ARRAY',
          'items': {'type': 'STRING'},
        },
      },
      'required': ['medicines', 'readabilityWarnings'],
    };
  }

  static String _serviceMessage(String languageCode, String key) {
    if (languageCode == 'ar') {
      return switch (key) {
        'noKey' =>
          'مفتاح القراءة مش متجهّز. تقدر تستخدم تجربة روشتة مثال دلوقتي.',
        'busy' => 'القراءة عليها ضغط دلوقتي. استنى شوية أو جرّب روشتة مثال.',
        'failed' =>
          'مقدرناش نقرا الروشتة دلوقتي. جرّب تاني أو استخدم روشتة مثال.',
        'slow' =>
          'القراءة طولت بسبب بطء الاتصال. جرّب تاني أو استخدم روشتة مثال.',
        'invalid' =>
          'القراءة وصلت بشكل مش مفهوم. جرّب صورة أوضح أو روشتة مثال.',
        'network' =>
          'مفيش اتصال بالإنترنت دلوقتي. جرّب تاني أو استخدم روشتة مثال.',
        'connection' =>
          'حصلت مشكلة في الاتصال. جرّب تاني أو استخدم روشتة مثال.',
        _ => 'حصلت مشكلة وإحنا بنقرا الصورة. جرّب تاني أو روشتة مثال.',
      };
    }
    return switch (key) {
      'noKey' => 'The reading service is not configured. You can try the sample prescription.',
      'busy' => 'The reading service is busy. Wait a little or try the sample prescription.',
      'failed' =>
        'We could not read the prescription. Try again or use the sample.',
      'slow' => 'Reading took too long. Check your connection and try again.',
      'invalid' => 'The reading was not in a usable format. Try a clearer photo or the sample.',
      'network' =>
        'There is no internet connection. Try again or use the sample.',
      'connection' =>
        'There was a connection problem. Try again or use the sample.',
      _ => 'Something went wrong while reading the photo. Try again or use the sample.',
    };
  }
}
