import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:wasfa/app/wasfa_settings.dart';
import 'package:wasfa/core/ai/prescription_models.dart';
import 'package:wasfa/core/medicines/dosage_form.dart';
import 'package:wasfa/core/medicines/drug_grounding_service.dart';
import 'package:wasfa/core/medicines/drug_knowledge_service.dart';
import 'package:wasfa/core/medicines/egyptian_drug_service.dart';
import 'package:wasfa/core/medicines/openfda_service.dart';
import 'package:wasfa/core/storage/local_key_value_store.dart';
import 'package:wasfa/features/medicines/medicine_details_sheet.dart';
import 'package:wasfa/features/prescription/review_screen.dart';
import 'package:wasfa/theme/wasfa_theme.dart';

const _emptyReading = PrescriptionReading(
  medicines: [],
  readabilityWarnings: [],
);

void main() {
  test('saved Arabic drug names refresh old prices and match Egyptian catalogue forms', () async {
    final store = _Store();
    await store.write(
      'wasfa.drugGrounding.v2:اكراتين::تريتين',
      jsonEncode({'price': null}),
    );
    final grounding = DrugGroundingService(
      egyptian: EgyptianDrugService(
        client: MockClient((request) async {
          final query = request.url.queryParameters['q'];
          final rows = switch (query) {
            'acretin' => [
              {
                'name': 'Acretin 0.05% cream 30 g',
                'active': 'tretinoin',
                'price': 43,
              },
            ],
            'tretinoin' => [
              {
                'name': 'Local Tretinoin cream',
                'active': 'tretinoin',
                'price': 22,
              },
              {
                'name': 'Isotretinoin capsule',
                'active': 'isotretinoin',
                'price': 16,
              },
            ],
            'bepanthen' => [
              {
                'name': 'Bepanthen cream 30 g',
                'active': 'dexapanthenol',
                'price': 225,
              },
              {
                'name': 'Bepanthen ointment 30 g',
                'active': 'dexapanthenol',
                'price': 195,
              },
            ],
            'panthenol' => [
              {
                'name': 'Local Panthenol 2% cream',
                'active': 'panthenol',
                'price': 39,
              },
              {
                'name': 'Local Panthenol ampoule',
                'active': 'panthenol',
                'price': 19,
              },
            ],
            _ => const <Map<String, Object>>[],
          };
          return http.Response(jsonEncode({'results': rows}), 200);
        }),
      ),
      openFda: OpenFdaService(
        client: MockClient((_) async => http.Response('{}', 404)),
      ),
      store: store,
    );
    addTearDown(grounding.close);
    final acretin = await grounding.details('أكراتين', 'تريتين');
    expect(acretin.info.price, 43);
    expect(
      acretin.alternatives.map((drug) => drug.name),
      contains('Local Tretinoin cream'),
    );
    expect(
      acretin.alternatives.every((drug) => drug.form == DosageForm.cream),
      isTrue,
    );
    final bepanthen = await grounding.details(
      'بيبانثين',
      'ديكسبانثين',
      formClues: ['مرطب للبشرة'],
    );
    expect(bepanthen.info.price, 225);
    expect(
      bepanthen.alternatives.map((drug) => drug.name),
      contains('Local Panthenol 2% cream'),
    );
    expect(
      bepanthen.alternatives.every((drug) => drug.form == DosageForm.cream),
      isTrue,
    );
  });

  test('Egyptian eye-drop alternatives require the same ingredient, route and form', () async {
    final requestedLabels = <String>[];
    final grounding = DrugGroundingService(
      egyptian: _sodiumHyaluronateCatalog(),
      openFda: OpenFdaService(
        client: MockClient((request) async {
          requestedLabels.add(request.url.queryParameters['search']!);
          return http.Response(
            '{"results":[{"indications_and_usage":["Eye label"]}]}',
            200,
          );
        }),
      ),
      store: _Store(),
    );
    addTearDown(grounding.close);
    final eyeDrops = await grounding.details(
      'Poly Fresh',
      'sodium hyaluronate',
      formClues: ['نقط للعين'],
    );
    expect(eyeDrops.alternatives.map((drug) => drug.name), [
      'Matching eye drops',
    ]);
    expect(requestedLabels.single, contains('openfda.route:"OPHTHALMIC"'));

    final conflicting = await grounding.details(
      'Poly Fresh',
      'sodium hyaluronate',
      formClues: ['intra-articular injection'],
    );
    expect(conflicting.alternatives, isEmpty);
    final unspecified = await grounding.details(
      'Unknown',
      'sodium hyaluronate',
    );
    expect(unspecified.alternatives, isEmpty);
    final catalog = _sodiumHyaluronateCatalog();
    addTearDown(catalog.close);
    expect(
      (await catalog.findAlternatives(
        'sodium hyaluronate',
        form: DosageForm.jointInjection,
      )).map((drug) => drug.arabicName),
      ['ادانت 25مجم/2.5مل سرنجة معبأة للحقن بالمفصل'],
    );
  });

  test('non-oral extraction requires written food timing', () {
    PrescriptionMedicine extract(
      String evidence, {
      String dosage = 'One eye drop',
    }) => PrescriptionReading.fromJson(
      jsonEncode({
        'medicines': [
          {
            ...demoPrescription(languageCode: 'en').medicines.first.toJson(),
            'brandName': 'Example',
            'dosage': dosage,
            'mealTiming': 'After food',
            'mealTimingEvidence': evidence,
            'simpleArabicInstruction': 'Use after food.',
          },
        ],
      }),
      unreadableValue: unreadableValueEn,
    ).medicines.single;

    final eyeDrops = extract('');
    expect(eyeDrops.mealTiming, 'Not specified');
    expect(eyeDrops.simpleArabicInstruction, isNot(contains('after food')));
    expect(
      eyeDrops.copyWith(foodAdviceEn: 'Take after food.').foodAdviceFor('en'),
      isEmpty,
    );
    expect(extract('بعد الأكل').mealTiming, 'After food');
    expect(extract('', dosage: 'One tablet').mealTiming, 'After food');
  });

  testWidgets('Arabic medicine details show the leaflet notice only once', (
    tester,
  ) async {
    final grounding = DrugGroundingService(
      egyptian: _sodiumHyaluronateCatalog(),
      openFda: OpenFdaService(
        client: MockClient(
          (_) async => http.Response(
            '{"results":[{"indications_and_usage":["Eye lubrication"],'
            '"warnings":["Read the instructions before use"]}]}',
            200,
          ),
        ),
      ),
      store: _Store(),
    );
    addTearDown(grounding.close);
    final medicine = demoPrescription().medicines.first.copyWith(
      brandName: 'Poly Fresh',
      activeIngredientGuess: 'sodium hyaluronate',
      dosage: 'قطرة للعين',
    );
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        theme: WasfaTheme.light,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showMedicineDetailsSheet(
                context,
                medicine: medicine,
                times: const [],
                loadGrounding: () async => grounding,
              ),
              child: const Text('افتح التفاصيل'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('افتح التفاصيل'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 240));
    await tester.pumpAndSettle();
    expect(find.text('راجع نص النشرة الأصلية مع الصيدلي.'), findsOneWidget);
    expect(find.text('قطرة عين مطابقة'), findsOneWidget);
    expect(find.textContaining('ادانت'), findsNothing);
  });

  testWidgets('extraction shows all four stages and advances while waiting', (
    tester,
  ) async {
    final result = Completer<PrescriptionReading>();
    final knowledge = Completer<DrugKnowledgeService>();
    VoidCallback? startReading;
    await _pumpApp(
      tester,
      MaterialApp(
        theme: WasfaTheme.light,
        home: PrescriptionReviewScreen(
          onConfirmed: (_) {},
          onTryExample: () {},
          loadDrugKnowledge: () => knowledge.future,
          readWithProgress: (onReading, _) {
            startReading = onReading;
            return result.future;
          },
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Preparing prescription image...'), findsOneWidget);
    expect(find.text('15%'), findsOneWidget);

    startReading!();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text('Reading medicine names & doses...'), findsOneWidget);
    expect(find.text('40%'), findsOneWidget);
    await tester.pump(const Duration(seconds: 12));
    await tester.pump(const Duration(milliseconds: 250));
    final waiting = tester
        .widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator))
        .value;
    expect(waiting, inInclusiveRange(0.41, 0.78));

    result.complete(_emptyReading);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(
      find.text('Checking interactions & drug database...'),
      findsOneWidget,
    );
    expect(find.text('90%'), findsOneWidget);

    knowledge.complete(DrugKnowledgeService(entries: const []));
    await tester.pump();
    expect(find.text('Extraction complete — opening review'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text('100%'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 30));
    await tester.pumpAndSettle();
    expect(find.textContaining('No medicines found.'), findsOneWidget);
  });

  testWidgets('cancel aborts the reader and ignores a late result', (
    tester,
  ) async {
    final result = Completer<PrescriptionReading>();
    var aborted = false;
    await _pumpApp(
      tester,
      MaterialApp(
        theme: WasfaTheme.light,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => PrescriptionReviewScreen(
                    onConfirmed: (_) {},
                    onTryExample: () {},
                    readWithProgress: (onReading, abort) {
                      onReading();
                      unawaited(abort.then((_) => aborted = true));
                      return result.future;
                    },
                  ),
                ),
              ),
              child: const Text('Scan'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Scan'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(aborted, isTrue);
    result.complete(_emptyReading);
    await tester.pumpAndSettle();
    expect(find.text('Scan'), findsOneWidget);
    expect(find.byType(PrescriptionReviewScreen), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'review opens details before parallel requests and reuses the cache',
    (tester) async {
      final requests = <Uri>[];
      final releaseNetwork = Completer<void>();
      final egyptian = EgyptianDrugService(
        client: MockClient((request) async {
          requests.add(request.url);
          await releaseNetwork.future;
          return http.Response(
            jsonEncode({
              'results': [
                {
                  'name': 'Panadol',
                  'active': 'Paracetamol',
                  'price': 30,
                  'form': 'tablet',
                },
                {
                  'name': 'Alternative A',
                  'active': 'Paracetamol',
                  'price': 20,
                  'form': 'tablet',
                },
                {
                  'name': 'Unrelated',
                  'active': 'Metformin',
                  'price': 15,
                  'form': 'tablet',
                },
              ],
            }),
            200,
          );
        }),
      );
      final fda = OpenFdaService(
        client: MockClient((request) async {
          requests.add(request.url);
          await releaseNetwork.future;
          return http.Response(
            '{"results":[{"indications_and_usage":["Label info"]}]}',
            200,
          );
        }),
      );
      final grounding = DrugGroundingService(
        egyptian: egyptian,
        openFda: fda,
        store: _Store(),
      );
      addTearDown(grounding.close);
      final medicine = demoPrescription(languageCode: 'en').medicines.first
          .copyWith(
            brandName: 'Panadol',
            activeIngredientGuess: 'Paracetamol',
            dosage: '1 tablet',
          );
      await _pumpApp(
        tester,
        MaterialApp(
          theme: WasfaTheme.light,
          home: PrescriptionReviewScreen(
            onConfirmed: (_) {},
            onTryExample: () {},
            initialReading: PrescriptionReading(
              medicines: [medicine],
              readabilityWarnings: const [],
            ),
            loadDrugGrounding: () async => grounding,
          ),
        ),
      );
      await tester.pumpAndSettle();
      final button = find.text('Drug details and alternatives');
      await tester.scrollUntilVisible(
        button.hitTestable(),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      await tester.tap(button.hitTestable());
      await tester.pump();
      expect(find.text('Loading prices and alternatives...'), findsOneWidget);
      expect(find.textContaining('Dose:'), findsWidgets);
      expect(requests, isEmpty);
      await tester.pump(const Duration(milliseconds: 220));
      expect(requests, hasLength(3));
      expect(requests.any((uri) => uri.host == 'api.fda.gov'), isTrue);

      releaseNetwork.complete();
      await tester.pumpAndSettle();
      expect(find.text('Alternative A'), findsOneWidget);
      expect(find.text('Unrelated'), findsNothing);
      expect(find.text('Label info'), findsOneWidget);
      Navigator.of(tester.element(find.text('Alternative A'))).pop();
      await tester.pumpAndSettle();

      await tester.tap(button.hitTestable());
      await tester.pumpAndSettle();
      expect(find.text('Loading prices and alternatives...'), findsNothing);
      expect(find.text('Alternative A'), findsOneWidget);
      expect(requests, hasLength(3));
      expect(
        grounding.cachedDetails(
          ' PANADOL ',
          'PARACETAMOL',
          formClues: medicine.formClues,
        ),
        isNotNull,
      );
    },
  );
}

Future<void> _pumpApp(WidgetTester tester, MaterialApp app) async {
  final settings = WasfaSettings();
  addTearDown(settings.dispose);
  await tester.pumpWidget(WasfaSettingsScope(settings: settings, child: app));
}

EgyptianDrugService _sodiumHyaluronateCatalog() => EgyptianDrugService(
  client: MockClient((request) async {
    final query = request.url.queryParameters['q'];
    return http.Response(
      jsonEncode({
        'results': [
          if (query == 'polyfresh')
            {'name': 'Poly Fresh eye drops', 'active': 'sodium hyaluronate'},
          if (query == 'sodium hyaluronate') ...[
            {'name': 'Poly Fresh eye drops', 'active': 'sodium hyaluronate'},
            {
              'name': 'Adant',
              'arabic': 'ادانت 25مجم/2.5مل سرنجة معبأة للحقن بالمفصل',
              'active': 'sodium hyaluronate',
              'price': '1',
            },
            {
              'name': 'Skin cream',
              'active': 'sodium hyaluronate',
              'price': '2',
            },
            {
              'name': 'Eye ointment',
              'active': 'sodium hyaluronate',
              'price': '3',
            },
            {
              'name': 'Unknown presentation',
              'active': 'sodium hyaluronate',
              'price': '4',
            },
            {
              'name': 'Skin solution',
              'description':
                  'For dryness. See a doctor for persistent dry eye symptoms.',
              'active': 'sodium hyaluronate',
              'price': '4',
            },
            {
              'name': 'Combination eye drops',
              'active': 'sodium hyaluronate+glycerin',
              'price': '5',
            },
            {
              'name': 'Matching eye drops',
              'arabic': 'قطرة عين مطابقة',
              'active': 'sodium hyaluronate',
              'price': '10',
            },
          ],
        ],
      }),
      200,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );
  }),
);

class _Store implements LocalKeyValueStore {
  final _data = <String, String>{};

  @override
  Future<String?> read(String key) async => _data[key];
  @override
  Future<void> write(String key, String value) async => _data[key] = value;
  @override
  Future<void> remove(String key) async => _data.remove(key);
  @override
  Future<void> clearWasfaData() async => _data.clear();
}
