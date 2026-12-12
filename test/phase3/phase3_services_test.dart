import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:wasfa/app/wasfa_settings.dart';
import 'package:wasfa/core/ai/prescription_models.dart';
import 'package:wasfa/core/medicines/drug_interaction_service.dart';
import 'package:wasfa/core/medicines/drug_knowledge_service.dart';
import 'package:wasfa/core/medicines/drug_query_normalizer.dart';
import 'package:wasfa/core/medicines/egyptian_drug_service.dart';
import 'package:wasfa/core/medicines/openfda_service.dart';
import 'package:wasfa/core/medicines/drug_grounding_service.dart';
import 'package:wasfa/core/voice/gemini_tts_service.dart';
import 'package:wasfa/core/voice/medicine_voice_text.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:wasfa/core/storage/local_key_value_store.dart';
import 'package:wasfa/core/voice/voice_assistant_service.dart';
import 'package:wasfa/features/auth/auth_service.dart';
import 'package:wasfa/features/family/family_contacts_storage.dart';
import 'package:wasfa/features/medicines/medicine_storage.dart';

class _MemoryStore implements LocalKeyValueStore {
  final Map<String, String> values = {};

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String value) async {
    values[key] = value;
  }

  @override
  Future<void> remove(String key) async {
    values.remove(key);
  }

  @override
  Future<void> clearWasfaData() async => values.clear();
}

class _FakeVoiceEngine implements VoiceTtsEngine {
  final List<String> languages = [];
  final List<String> spokenTexts = [];
  double? speechRate;
  VoidCallback? onComplete;
  VoidCallback? onCancel;
  void Function(Object error)? onError;
  int stopCount = 0;

  @override
  Future<List<String>> getLanguages() async => ['ar', 'en-US'];

  @override
  Future<void> setLanguage(String language) async {
    languages.add(language);
  }

  @override
  Future<void> setSpeechRate(double rate) async {
    speechRate = rate;
  }

  @override
  Future<void> speak(String text) async {
    spokenTexts.add(text);
  }

  @override
  Future<void> stop() async {
    stopCount++;
  }

  @override
  void setCompletionHandler(VoidCallback callback) {
    onComplete = callback;
  }

  @override
  void setCancelHandler(VoidCallback callback) {
    onCancel = callback;
  }

  @override
  void setErrorHandler(void Function(Object error) callback) {
    onError = callback;
  }
}

PrescriptionMedicine _medicine(
  String name, {
  String ingredient = 'غير مقروء',
  String dosage = 'غير مقروء',
}) {
  return PrescriptionMedicine(
    brandName: name,
    activeIngredientGuess: ingredient,
    dosage: dosage,
    frequency: 'مرة يومياً',
    mealTiming: 'غير محدد',
    duration: 'غير محددة',
    simpleArabicInstruction: 'راجع الجرعة مع الصيدلي.',
    confidence: 'medium',
    uncertainFields: const [],
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('query normalizer removes strength and dosage forms', () {
    expect(DrugQueryNormalizer.normalize('Hibiotic 1 gm / tabs'), 'hibiotic');
    expect(
      DrugQueryNormalizer.primaryIngredient(
        'Amoxicillin / Clavulanic acid 500mg',
      ),
      'amoxicillin',
    );
  });

  test(
    'Gemini TTS sanitizes, wraps PCM, and caches synthesized audio',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'wasfa-tts-model-test-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final pcm = Uint8List.fromList(List<int>.filled(100, 1));
      var calls = 0;
      String? firstModel;
      final mock = MockClient((request) async {
        calls++;
        firstModel ??= request.url.path.split('/models/').last.split(':').first;
        final encoded = base64Encode(pcm);
        return http.Response(
          jsonEncode({
            'candidates': [
              {
                'content': {
                  'parts': [
                    {
                      'inlineData': {
                        'mimeType': 'audio/l16;codec=pcm;rate=24000',
                        'data': encoded,
                      },
                    },
                  ],
                },
              },
            ],
          }),
          200,
        );
      });
      final service = GeminiTtsService(
        client: mock,
        apiKey: 'test-key',
        cacheDirectory: directory,
      );
      final wav = await service.synthesize('Hibiotic — 500mg (تابلت/سحب)');
      expect(ascii.decode(wav.sublist(0, 4)), 'RIFF');
      expect(ascii.decode(wav.sublist(8, 12)), 'WAVE');
      await service.synthesize('Hibiotic — 500mg (تابلت/سحب)');
      expect(calls, 1);
      expect(firstModel, 'gemini-3.8-flash-lite-tts');
      expect(
        GeminiTtsService.sanitizeSpeechScript('دواء — 500mg / صباحا'),
        isNot(contains('—')),
      );
    },
  );

  test('speech script is concise and limited to two natural sentences', () {
    final script = SpeechScriptBuilder.build(
      _medicine('دواء الضغط', dosage: 'قرص واحد').copyWith(
        purposeAr:
            'يساعد على خفض ضغط الدم. هذه جملة إضافية طويلة لا حاجة لنطقها.',
      ),
      languageCode: 'ar',
      unknownPurpose: 'راجع الطبيب أو الصيدلي.',
    );

    expect(script, startsWith('دواء الضغط: يساعد على خفض ضغط الدم.'));
    expect(script, contains('الجرعة: قرص واحد.'));
    expect(script.length, lessThanOrEqualTo(240));
    expect(RegExp(r'[.!؟]').allMatches(script).length, lessThanOrEqualTo(2));
  });

  test(
    'Gemini TTS restores WAV from disk without a second network call',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'wasfa-tts-test-',
      );
      addTearDown(() => directory.delete(recursive: true));
      final pcm = Uint8List.fromList(List<int>.filled(100, 1));
      var networkCalls = 0;
      final logs = <String>[];
      final originalDebugPrint = debugPrint;
      debugPrint = (message, {wrapWidth}) {
        if (message != null) logs.add(message);
      };
      addTearDown(() => debugPrint = originalDebugPrint);

      final firstService = GeminiTtsService(
        client: MockClient((request) async {
          networkCalls++;
          return http.Response(
            jsonEncode({
              'candidates': [
                {
                  'content': {
                    'parts': [
                      {
                        'inlineData': {
                          'mimeType': 'audio/l16;rate=24000',
                          'data': base64Encode(pcm),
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
        apiKey: 'test-key',
        fallbackModels: const ['test-model'],
        cacheDirectory: directory,
      );
      final firstAudio = await firstService.synthesize('ملخص دوائي عربي قصير');
      firstService.dispose();

      final secondService = GeminiTtsService(
        client: MockClient((request) async {
          networkCalls++;
          return http.Response('unexpected network request', 500);
        }),
        apiKey: 'test-key',
        fallbackModels: const ['test-model'],
        cacheDirectory: directory,
      );
      final restoredAudio = await secondService.synthesize(
        'ملخص دوائي عربي قصير',
      );
      secondService.dispose();

      expect(restoredAudio, firstAudio);
      expect(networkCalls, 1);
      expect(logs.any((line) => line.contains('cache=DISK_HIT')), isTrue);
      expect(await directory.list().length, 1);
    },
  );

  test(
    'Egyptian drug and openFDA mock services extract fields and alternatives',
    () async {
      final egyptianMock = MockClient(
        (request) async => http.Response(
          jsonEncode({
            'results': [
              {
                'name': 'concor 5 mg tab',
                'arabic': 'كونكور',
                'active': 'bisoprolol',
                'company': 'x',
                'price': '90',
                'uses': 'علاج ضغط الدم',
              },
              {
                'name': 'concor 2.5 mg tab',
                'arabic': 'كونكور',
                'active': 'bisoprolol',
                'company': 'x',
                'price': '50',
                'uses': 'علاج ضغط الدم',
              },
            ],
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        ),
      );
      final egyptian = EgyptianDrugService(client: egyptianMock);
      final alternatives = await egyptian.findAlternatives(
        'bisoprolol',
        excludeBrand: 'concor',
      );
      expect(alternatives, isEmpty);

      final fdaMock = MockClient(
        (request) async => http.Response(
          jsonEncode({
            'results': [
              {
                'indications_and_usage': ['Lowers blood pressure.'],
                'drug_interactions': [
                  'Bisoprolol may interact with verapamil.',
                ],
                'warnings_and_cautions': ['Do not stop suddenly.'],
                'openfda': {
                  'generic_name': ['BISOPROLOL'],
                },
              },
            ],
          }),
          200,
        ),
      );
      final fda = OpenFdaService(client: fdaMock);
      final label = await fda.findLabel('bisoprolol');
      expect(label?.indications, contains('blood pressure'));
      expect(label?.interactions, contains('verapamil'));
    },
  );

  test('full-word openFDA interaction detection rejects partial matches', () {
    expect(
      DrugInteractionService.fdaTextMentionsIngredient(
        'contains aspirin in the text',
        'aspirin',
      ),
      isTrue,
    );
    expect(
      DrugInteractionService.fdaTextMentionsIngredient(
        'acetaminophen replacement',
        'met',
      ),
      isFalse,
    );
  });

  test(
    'DrugGroundingService caches and falls back to local knowledge',
    () async {
      final store = _MemoryStore();
      final egyptianMock = MockClient(
        (request) async => http.Response('[]', 404),
      );
      final fdaMock = MockClient(
        (request) async => http.Response('{"error":"offline"}', 404),
      );
      final egyptian = EgyptianDrugService(client: egyptianMock);
      final fda = OpenFdaService(client: fdaMock);
      final grounding = DrugGroundingService(
        egyptian: egyptian,
        openFda: fda,
        store: store,
      );
      final first = await grounding.ground('Hibiotic');
      final second = await grounding.ground('Hibiotic');
      expect(first.brandName, 'Hibiotic');
      expect(second.sources, isNotEmpty);
    },
  );

  test('every local medicine purpose has a complete description', () async {
    final knowledge = await DrugKnowledgeService.fromAsset();
    expect(knowledge.entries, hasLength(60));
    for (final entry in knowledge.entries) {
      expect(
        entry.purposeAr.trim().split(RegExp(r'\s+')).length,
        greaterThanOrEqualTo(5),
        reason: entry.brandEn,
      );
      expect(
        entry.purposeEn.trim().split(RegExp(r'\s+')).length,
        greaterThanOrEqualTo(5),
        reason: entry.brandEn,
      );
    }
  });

  group('Drug knowledge and interaction services', () {
    late DrugKnowledgeService knowledge;

    setUpAll(() async {
      knowledge = await DrugKnowledgeService.fromAsset();
    });

    test('matches brand names without case or strength and adds purpose', () {
      final entry = knowledge.lookup('  hIbIoTiC  1 g ');
      expect(entry?.brandEn, 'Hibiotic');

      final enriched = knowledge.enrichMedicine(_medicine('Hibiotic 1 g'));
      expect(enriched.purposeAr, isNotEmpty);
      expect(enriched.purposeEn, isNotEmpty);
      expect(enriched.foodAdviceAr, isNotEmpty);
    });

    test(
      'finds duplicate ingredients and interactions with saved medicines',
      () async {
        final interactions = await DrugInteractionService.fromAsset(
          knowledge: knowledge,
        );

        final duplicates = interactions.analyze(
          medicines: [_medicine('Abimol'), _medicine('Panadol')],
        );
        expect(
          duplicates.any(
            (alert) => alert.type == DrugAlertType.duplicateIngredient,
          ),
          isTrue,
        );

        final savedInteraction = interactions.analyze(
          medicines: [_medicine('Voltaren')],
          previouslySaved: [_medicine('Marevan')],
        );
        expect(
          savedInteraction.any(
            (alert) =>
                alert.type == DrugAlertType.drugInteraction &&
                alert.adviceAr.contains('لا توقّف الدواء من نفسك'),
          ),
          isTrue,
        );

        final savedDuplicate = interactions.analyze(
          medicines: [_medicine('Panadol')],
          previouslySaved: [_medicine('Abimol')],
        );
        expect(
          savedDuplicate.any(
            (alert) => alert.type == DrugAlertType.duplicateIngredient,
          ),
          isTrue,
        );
      },
    );

    test(
      'recognizes high-risk blood thinner and NSAID pairs from names alone',
      () async {
        final interactions = await DrugInteractionService.fromAsset(
          knowledge: knowledge,
        );
        final pairs = [
          ('Warfarin', 'Aspirin'),
          ('Warfarin', 'Ibuprofen'),
          ('الوارفارين', 'الأسبرين'),
          ('ماريفان', 'بروفين'),
          ('Aspirin', 'Ibuprofen'),
        ];

        for (final (left, right) in pairs) {
          final alerts = interactions.analyze(
            medicines: [
              _medicine(left, ingredient: ''),
              _medicine(right, ingredient: ''),
            ],
          );
          expect(
            alerts.any(
              (alert) =>
                  alert.type == DrugAlertType.drugInteraction &&
                  alert.severity == DrugAlertSeverity.high,
            ),
            isTrue,
            reason: '$left + $right should produce a high-severity warning',
          );
        }
      },
    );

    test('openFDA text is compared with canonical names from brands', () async {
      final interactions = await DrugInteractionService.fromAsset(
        knowledge: knowledge,
      );
      final alerts = interactions.analyze(
        medicines: [
          _medicine('Warfarin').copyWith(
            interactions: 'Concomitant use with bisoprolol needs review.',
          ),
          _medicine('Concor'),
        ],
      );

      expect(
        alerts.any(
          (alert) =>
              alert.source == 'openFDA Drug Labeling API' &&
              alert.type == DrugAlertType.drugInteraction,
        ),
        isTrue,
      );
    });

    test(
      'canonical resolver detects Egyptian and English medicine aliases',
      () {
        expect(
          knowledge.ingredientIdsFor(_medicine('الوارفارين')),
          contains('warfarin'),
        );
        expect(
          knowledge.ingredientIdsFor(_medicine('الأسبرين')),
          contains('aspirin'),
        );
        expect(
          knowledge.ingredientIdsFor(_medicine('Nexium')),
          contains('esomeprazole'),
        );
        expect(
          knowledge.ingredientIdsFor(_medicine('Hibiotic')),
          containsAll(['amoxicillin', 'clavulanate']),
        );
        expect(
          knowledge.ingredientIdsFor(_medicine('Panadol')),
          contains('paracetamol'),
        );
        expect(
          knowledge.ingredientIdsFor(_medicine('Controloc')),
          contains('pantoprazole'),
        );
      },
    );
  });

  test(
    'voice service chooses Arabic fallback, slows speech, and stops',
    () async {
      final engine = _FakeVoiceEngine();
      final service = VoiceAssistantService(engine: engine);
      addTearDown(service.dispose);

      await service.speak(
        cardId: 'medicine-1',
        text: 'شرح الدواء',
        languageCode: 'ar',
        slowerForLargeText: true,
      );

      expect(engine.languages, ['ar']);
      expect(engine.speechRate, 0.42);
      expect(engine.spokenTexts, ['شرح الدواء']);
      expect(service.isSpeaking, isTrue);
      expect(service.currentCardId, 'medicine-1');

      await service.stop();
      expect(engine.stopCount, 1);
      expect(service.isSpeaking, isFalse);
      expect(service.currentCardId, isNull);
    },
  );

  test('429 switches model and caches the successful audio', () async {
    final directory = await Directory.systemTemp.createTemp();
    addTearDown(() => directory.delete(recursive: true));
    final paths = <String>[];
    final service = GeminiTtsService(
      apiKey: 'test-key',
      cacheDirectory: directory,
      client: MockClient((request) async {
        paths.add(request.url.pathSegments.last);
        if (paths.length == 1) return http.Response('', 429);
        return http.Response(
          jsonEncode({
            'candidates': [
              {
                'content': {
                  'parts': [
                    {
                      'inlineData': {
                        'mimeType': 'audio/l16;rate=24000',
                        'data': base64Encode(Uint8List(100)),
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
    final audio = await service.synthesize('شرح');
    expect(await service.synthesize('شرح'), audio);
    expect(paths, [
      'gemini-3.8-flash-lite-tts:generateContent',
      'gemini-2.5-flash-preview-tts:generateContent',
    ]);
  });

  for (final mixed in [false, true]) {
    test(
      mixed
          ? '404 mixed with 429 does not use local speech'
          : '429 on every model uses local speech and supports stop',
      () async {
        final directory = await Directory.systemTemp.createTemp();
        addTearDown(() => directory.delete(recursive: true));
        final engine = _FakeVoiceEngine();
        final paths = <String>[];
        final service = VoiceAssistantService(
          engine: engine,
          geminiEngine: NativeGeminiTtsEngine(
            service: GeminiTtsService(
              apiKey: 'test-key',
              cacheDirectory: directory,
              client: MockClient((request) async {
                paths.add(request.url.pathSegments.last);
                return http.Response(
                  '',
                  mixed && paths.length == 2 ? 404 : 429,
                );
              }),
            ),
          ),
        );
        addTearDown(service.dispose);
        final playback = service.speak(
          cardId: '1',
          text: 'دواء',
          languageCode: 'ar',
        );
        if (mixed) {
          await expectLater(playback, throwsA(isA<GeminiTtsException>()));
          expect(engine.spokenTexts, isEmpty);
        } else {
          await playback;
          expect(engine.languages, ['ar']);
          expect(engine.spokenTexts, ['دواء']);
          expect(service.isSpeaking, isTrue);
          await service.stop();
          expect(engine.stopCount, 1);
        }
        expect(paths.length, 3);
        expect(paths.last, 'gemini-3.8-flash-tts:generateContent');
        expect(service.isLoadingAudio, isFalse);
      },
    );
  }

  test('Gemini HTTP failure never falls through to flutter_tts', () async {
    final directory = await Directory.systemTemp.createTemp(
      'wasfa-tts-failure-test-',
    );
    addTearDown(() => directory.delete(recursive: true));
    final engine = _FakeVoiceEngine();
    final service = VoiceAssistantService(
      engine: engine,
      geminiEngine: NativeGeminiTtsEngine(
        service: GeminiTtsService(
          client: MockClient(
            (request) async => http.Response('unavailable', 503),
          ),
          apiKey: 'test-key',
          fallbackModels: const ['test-model'],
          cacheDirectory: directory,
        ),
      ),
    );
    addTearDown(service.dispose);

    await expectLater(
      service.speak(cardId: 'medicine-1', text: 'دواء', languageCode: 'ar'),
      throwsA(isA<GeminiTtsException>()),
    );

    expect(engine.spokenTexts, isEmpty);
    expect(service.isSpeaking, isFalse);
    expect(service.isLoadingAudio, isFalse);
  });

  test(
    'medicine and preference data persist and daily taken state rolls over',
    () async {
      final store = _MemoryStore();
      final medicineStorage = SharedPreferencesMedicineStorage(store: store);
      final medicine = _medicine('Concor')
          .copyWith(price: 99, interactions: 'May interact with verapamil.');

      await medicineStorage.saveMedicines([medicine]);
      await medicineStorage.saveTakenKeys({
        'dose-1',
      }, today: DateTime(2026, 4, 8));
      final restored = await medicineStorage.load(today: DateTime(2026, 4, 8));
      expect(restored.medicines.single.brandName, 'Concor');
      expect(restored.medicines.single.price, 99);
      expect(
        restored.medicines.single.interactions,
        'May interact with verapamil.',
      );
      expect(restored.takenKeys, {'dose-1'});

      final nextDay = await medicineStorage.load(today: DateTime(2026, 4, 9));
      expect(nextDay.takenKeys, isEmpty);

      final settings = WasfaSettings(storage: store);
      settings
        ..setLocale(const Locale('en'))
        ..setThemeMode(ThemeMode.dark)
        ..setTextSize(WasfaTextSize.large)
        ..setHighContrast(true);
      await settings.flushPersistence();

      final restoredSettings = WasfaSettings(storage: store);
      await restoredSettings.restore();
      expect(restoredSettings.locale.languageCode, 'en');
      expect(restoredSettings.themeMode, ThemeMode.dark);
      expect(restoredSettings.textSize, WasfaTextSize.large);
      expect(restoredSettings.highContrast, isTrue);

      settings.dispose();
      restoredSettings.dispose();
    },
  );

  test('profile and family contacts restore from the local store', () async {
    final store = _MemoryStore();
    final auth = AuthService(storage: store);
    await auth.continueAsGuest(guestName: 'Mona');
    await auth.flushPersistence();

    final restoredAuth = AuthService(storage: store);
    await restoredAuth.restoreProfile();
    expect(restoredAuth.currentUser?.displayName, 'Mona');
    expect(restoredAuth.currentUser?.isGuest, isTrue);

    final contacts = SharedPreferencesFamilyContactsStorage(store: store);
    await contacts.save([
      const FamilyContact(name: 'Ahmed', phone: '+201000000000'),
    ]);
    final restoredContacts = await contacts.load();
    expect(restoredContacts.single.name, 'Ahmed');
    expect(restoredContacts.single.phone, '+201000000000');

    auth.dispose();
    restoredAuth.dispose();
  });
}
