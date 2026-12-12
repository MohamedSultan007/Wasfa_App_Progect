import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:wasfa/app/wasfa_settings.dart';
import 'package:wasfa/core/ai/prescription_models.dart';
import 'package:wasfa/core/medicines/drug_interaction_service.dart';
import 'package:wasfa/core/medicines/drug_knowledge_service.dart';
import 'package:wasfa/core/medicines/drug_grounding_service.dart';
import 'package:wasfa/core/medicines/egyptian_drug_service.dart';
import 'package:wasfa/core/medicines/openfda_service.dart';
import 'package:wasfa/core/storage/local_key_value_store.dart';
import 'package:wasfa/features/family/family_contacts_storage.dart';
import 'package:wasfa/features/family/family_share_service.dart';
import 'package:wasfa/features/medicines/medicine_storage.dart';
import 'package:wasfa/features/reminders/notification_gateway.dart';
import 'package:wasfa/features/prescription/review_screen.dart';
import 'package:wasfa/theme/wasfa_theme.dart';
import 'package:wasfa/wasfa_app.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  test('light primary foreground is white', () {
    expect(WasfaTheme.light.colorScheme.onPrimary, const Color(0xFFFFFFFF));
  });

  testWidgets('prescription review retries the same read callback', (
    WidgetTester tester,
  ) async {
    var attempts = 0;
    final settings = WasfaSettings();
    addTearDown(settings.dispose);
    await tester.pumpWidget(
      WasfaSettingsScope(
        settings: settings,
        child: MaterialApp(
          locale: const Locale('en'),
          theme: WasfaTheme.light,
          home: PrescriptionReviewScreen(
            onConfirmed: (_) {},
            onTryExample: () {},
            readPrescription: () async {
              attempts++;
              if (attempts == 1) throw StateError('Connection timeout');
              return const PrescriptionReading(
                medicines: [],
                readabilityWarnings: [],
              );
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Try again'), findsOneWidget);
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();

    expect(attempts, 2);
    expect(find.textContaining('No medicines found.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('onboarding has three slides and opens the auth choices', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(_testApp());
    await _finishSplash(tester);

    expect(find.text('دواك يبقى مفهوم'), findsOneWidget);
    expect(find.text('صوّر الروشتة'), findsOneWidget);
    await tester.tap(find.text('التالي'));
    await tester.pumpAndSettle();
    expect(find.text('افهم دواك ببساطة'), findsOneWidget);
    await tester.tap(find.text('التالي'));
    await tester.pumpAndSettle();
    expect(find.text('افتكر مواعيدك وطمّن أهلك'), findsOneWidget);
    await tester.tap(find.text('ابدأ مع وصفة'));
    await tester.pumpAndSettle();

    expect(find.text('الدخول كضيف'), findsOneWidget);
    expect(find.text('المتابعة باستخدام Google'), findsOneWidget);
  });

  testWidgets('guest can open today and scan the sample prescription', (
    WidgetTester tester,
  ) async {
    await _openTodayAsGuest(tester);

    expect(find.text('ضيف'), findsOneWidget);
    expect(find.text('الرئيسية'), findsOneWidget);
    await tester.tap(find.text('صوّر الروشتة الآن'));
    await tester.pumpAndSettle();
    expect(
      find.text('إضاءة كويسة، والورقة مفرودة؛ صوّرها كلها من غير قصّ.'),
      findsOneWidget,
    );
    await tester.tap(find.text('تجربة روشتة مثال'));
    await tester.pumpAndSettle();

    expect(find.text('راجع الأدوية'), findsOneWidget);
    expect(find.text('دواء تجريبي'), findsOneWidget);
    expect(find.text('ثقة عالية'), findsOneWidget);
    expect(find.textContaining('وصفة بتساعدك تفهم وتفتكر'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('email sign-up creates a local user and opens today', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(_testApp());
    await _finishSplash(tester);
    await tester.tap(find.text('تخطّي'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('إنشاء حساب جديد'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).at(0), 'مُنى');
    await tester.enterText(
      find.byType(TextFormField).at(1),
      'mona@example.com',
    );
    await tester.enterText(find.byType(TextFormField).at(2), 'secure1');
    await tester.ensureVisible(find.text('إنشاء حساب'));
    await tester.tap(find.text('إنشاء حساب'));
    await tester.pumpAndSettle();

    expect(find.textContaining('مُنى'), findsOneWidget);
    expect(find.text('الرئيسية'), findsOneWidget);
  });

  testWidgets('review edits and confirms a medicine on today screen', (
    WidgetTester tester,
  ) async {
    await _openSampleReview(tester);
    final scrollables = find.descendant(
      of: find.byType(PrescriptionReviewScreen),
      matching: find.byType(Scrollable),
    );
    await tester.drag(scrollables.first, const Offset(0, -600));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('تعديل الدواء'));
    await tester.tap(find.text('تعديل الدواء'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('edit-medicine-name')),
      'دواء الضغط المعدل',
    );
    await tester.tap(find.text('احفظ التعديل'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('تأكيد: دي أدويتي'));
    await tester.pumpAndSettle();

    expect(find.text('الرئيسية'), findsOneWidget);
    await tester.tap(find.text('أدويتي'));
    await tester.pumpAndSettle();
    expect(find.text('دواء الضغط المعدل'), findsOneWidget);
    expect(find.textContaining('الجرعة: مثال توضيحي للجرعة'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('settings switch language, theme, contrast and text size', (
    WidgetTester tester,
  ) async {
    await _openTodayAsGuest(tester);
    await tester.tap(find.text('حسابي'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('المظهر والخط'));
    await tester.tap(find.text('المظهر والخط'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('English'));
    await tester.pumpAndSettle();
    expect(find.text('Display settings'), findsOneWidget);
    final settingsContext = tester.element(find.text('Display settings'));
    expect(Directionality.of(settingsContext), TextDirection.ltr);
    final settings = WasfaSettingsScope.of(settingsContext);

    await tester.tap(find.text('Large'));
    await tester.pumpAndSettle();
    expect(settings.textSize, WasfaTextSize.large);
    await tester.tap(find.byType(SwitchListTile).first);
    await tester.pumpAndSettle();
    expect(settings.themeMode, ThemeMode.dark);
    await tester.tap(find.byType(SwitchListTile).last);
    await tester.pumpAndSettle();
    expect(settings.highContrast, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('family tab saves a contact locally for the active session', (
    WidgetTester tester,
  ) async {
    await _openTodayAsGuest(tester);
    await tester.tap(find.text('أسرتي'));
    await tester.pumpAndSettle();

    expect(
      find.text('تابع أدويتك وشارك ملخصاً واضحاً مع الشخص اللي تثق به.'),
      findsOneWidget,
    );
    await tester.tap(find.text('أضف قريباً'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).at(0), 'منى');
    await tester.enterText(find.byType(TextFormField).at(1), '01012345678');
    await tester.tap(find.text('حفظ بيانات القريب'));
    await tester.pumpAndSettle();

    expect(find.text('منى'), findsOneWidget);
    expect(find.text('01012345678'), findsOneWidget);
  });

  testWidgets('account information updates the local session profile', (
    WidgetTester tester,
  ) async {
    await _openTodayAsGuest(tester);
    await tester.tap(find.text('حسابي'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('edit-account-profile')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, 'منى');
    await tester.ensureVisible(find.text('احفظ'));
    await tester.tap(find.text('احفظ'));
    await tester.pumpAndSettle();

    expect(find.text('منى'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('English review keeps layout left-to-right and readable', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(_testApp());
    await _finishSplash(tester);
    await tester.tap(find.text('EN'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Skip'));
    await tester.tap(find.text('Skip'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Continue as guest'));
    await tester.tap(find.text('Continue as guest'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Scan prescription now'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Try a sample prescription'));
    await tester.pumpAndSettle();

    final context = tester.element(find.text('Review medicines'));
    expect(Directionality.of(context), TextDirection.ltr);
    expect(find.text('Sample medicine'), findsOneWidget);
    expect(find.text('High confidence'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('review action stays visible with large system text', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(textScaler: TextScaler.linear(2)),
        child: _testApp(),
      ),
    );
    await _finishSplash(tester);
    await tester.ensureVisible(find.text('تخطّي'));
    await tester.tap(find.text('تخطّي'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('الدخول كضيف'));
    await tester.tap(find.text('الدخول كضيف'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('صوّر الروشتة الآن'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('تجربة روشتة مثال'));
    await tester.pumpAndSettle();

    expect(find.text('تأكيد: دي أدويتي'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'safety banner is shown on home and medicines for restored interactions',
    (WidgetTester tester) async {
      await _openTodayAsGuest(
        tester,
        app: _testAppWithDrugSafety(
          medicines: [
            _medicineForSafety('Warfarin'),
            _medicineForSafety('Aspirin'),
          ],
        ),
      );

      expect(find.textContaining('تنبيهات سلامة الأدوية'), findsOneWidget);
      expect(find.textContaining('احتمال زيادة النزيف'), findsOneWidget);

      await tester.tap(find.text('أدويتي'));
      await tester.pumpAndSettle();
      expect(find.textContaining('تنبيهات سلامة الأدوية'), findsOneWidget);
      expect(find.text('اضغط لعرض تفاصيل التحذير'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'manual medicine interactions alert immediately and remain visible in medicines',
    (WidgetTester tester) async {
      await _openTodayAsGuest(tester, app: _testAppWithDrugSafety());

      Future<void> addMedicine(String name) async {
        await tester.ensureVisible(find.text('إضافة يدوية'));
        await tester.tap(find.text('إضافة يدوية'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.byKey(const Key('edit-medicine-name')),
          name,
        );
        await tester.enterText(
          find.byKey(const Key('edit-medicine-dosage')),
          'قرص واحد',
        );
        await tester.tap(find.text('أضف الدواء'));
        await tester.pumpAndSettle();
      }

      await addMedicine('Warfarin');
      await addMedicine('Aspirin');

      expect(find.text('احتمال زيادة النزيف'), findsAtLeastNWidgets(1));
      expect(
        find.textContaining(
          'لا توقّف الدواء من نفسك، واسأل الدكتور أو الصيدلي فوراً.',
        ),
        findsOneWidget,
      );
      await tester.tap(find.text('فهمت'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('أدويتي'));
      await tester.pumpAndSettle();
      expect(find.textContaining('تنبيهات سلامة الأدوية'), findsOneWidget);
      expect(find.text('اضغط لعرض تفاصيل التحذير'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}

Future<void> _openTodayAsGuest(WidgetTester tester, {Widget? app}) async {
  await tester.pumpWidget(app ?? _testApp());
  await _finishSplash(tester);
  await tester.tap(find.text('تخطّي'));
  await tester.pumpAndSettle();
  await tester.ensureVisible(find.text('الدخول كضيف'));
  await tester.tap(find.text('الدخول كضيف'));
  await tester.pumpAndSettle();
}

Future<void> _finishSplash(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 1100));
  await tester.pumpAndSettle();
}

Future<void> _openSampleReview(WidgetTester tester) async {
  await _openTodayAsGuest(tester);
  await tester.tap(find.text('صوّر الروشتة الآن'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('تجربة روشتة مثال'));
  await tester.pumpAndSettle();
}

WasfaApp _testApp() {
  final knowledge = DrugKnowledgeService(entries: const []);
  return WasfaApp(
    familyContactsStorage: _MemoryFamilyContactsStorage(),
    localKeyValueStore: _MemoryLocalKeyValueStore(),
    notificationGateway: const NoopNotificationGateway(),
    familyShareGateway: _MemoryFamilyShareGateway(),
    drugKnowledgeService: knowledge,
    drugInteractionService: DrugInteractionService(
      knowledge: knowledge,
      rules: const [],
    ),
  );
}

WasfaApp _testAppWithDrugSafety({
  List<PrescriptionMedicine> medicines = const [],
}) {
  final knowledge = DrugKnowledgeService(
    entries: const [
      DrugKnowledgeEntry(
        brandEn: 'Warfarin',
        brandAr: 'وارفارين',
        aliases: ['Warfarin', 'وارفارين'],
        ingredients: ['warfarin'],
        categoryAr: 'مضاد تخثر',
        categoryEn: 'Anticoagulant',
        purposeAr: 'دواء للوقاية من الجلطات بوصفة الطبيب.',
        purposeEn: 'A medicine prescribed to help prevent blood clots.',
        foodAdviceAr: 'اتبع تعليمات الطبيب والنشرة.',
        foodAdviceEn: 'Follow your clinician and leaflet instructions.',
      ),
      DrugKnowledgeEntry(
        brandEn: 'Aspirin',
        brandAr: 'أسبرين',
        aliases: ['Aspirin', 'أسبرين'],
        ingredients: ['aspirin'],
        categoryAr: 'مضاد صفائح',
        categoryEn: 'Antiplatelet',
        purposeAr: 'دواء قد يصفه الطبيب لتقليل تجلط الصفائح.',
        purposeEn:
            'A medicine a clinician may prescribe to reduce platelet clotting.',
        foodAdviceAr: 'اتبع تعليمات الطبيب والنشرة.',
        foodAdviceEn: 'Follow your clinician and leaflet instructions.',
      ),
    ],
  );
  final interactions = DrugInteractionService(
    knowledge: knowledge,
    rules: const [
      DrugInteractionRule(
        id: 'warfarin-aspirin',
        ingredientA: {'warfarin'},
        ingredientB: {'aspirin'},
        severity: DrugAlertSeverity.high,
        titleAr: 'احتمال زيادة النزيف',
        titleEn: 'Bleeding risk may increase',
        explanationAr: 'قد يزيد الجمع بين الدواءين خطر النزيف.',
        explanationEn: 'The combination may increase bleeding risk.',
        adviceAr: 'راجع الطبيب أو الصيدلي.',
        adviceEn: 'Ask a doctor or pharmacist.',
        source: 'Test fixture',
      ),
    ],
  );
  return WasfaApp(
    familyContactsStorage: _MemoryFamilyContactsStorage(),
    localKeyValueStore: _MemoryLocalKeyValueStore(),
    notificationGateway: const NoopNotificationGateway(),
    familyShareGateway: _MemoryFamilyShareGateway(),
    medicineStorage: _MemoryMedicineStorage(medicines),
    drugKnowledgeService: knowledge,
    drugInteractionService: interactions,
    drugGroundingService: DrugGroundingService(
      egyptian: EgyptianDrugService(
        client: MockClient((request) async => http.Response('{}', 404)),
      ),
      openFda: OpenFdaService(
        client: MockClient((request) async => http.Response('{}', 404)),
      ),
      store: _MemoryLocalKeyValueStore(),
    ),
  );
}

PrescriptionMedicine _medicineForSafety(String name) => PrescriptionMedicine(
  brandName: name,
  activeIngredientGuess: '',
  dosage: 'قرص واحد',
  frequency: 'مرة يومياً',
  mealTiming: 'بعد الأكل',
  duration: 'حسب وصف الطبيب',
  simpleArabicInstruction: 'اتبع تعليمات الطبيب.',
  confidence: 'high',
  uncertainFields: const [],
);

class _MemoryMedicineStorage implements MedicineStorage {
  _MemoryMedicineStorage(List<PrescriptionMedicine> medicines)
    : _medicines = List.of(medicines);

  List<PrescriptionMedicine> _medicines;

  @override
  Future<MedicineSnapshot> load({DateTime? today}) async => MedicineSnapshot(
    medicines: List.unmodifiable(_medicines),
    takenKeys: const {},
  );

  @override
  Future<void> saveMedicines(List<PrescriptionMedicine> medicines) async {
    _medicines = List.of(medicines);
  }

  @override
  Future<void> saveTakenKeys(Set<String> keys, {DateTime? today}) async {}

  @override
  Future<void> clear() async {
    _medicines.clear();
  }
}

class _MemoryLocalKeyValueStore implements LocalKeyValueStore {
  final Map<String, String> _values = {};

  @override
  Future<String?> read(String key) async => _values[key];

  @override
  Future<void> write(String key, String value) async {
    _values[key] = value;
  }

  @override
  Future<void> remove(String key) async {
    _values.remove(key);
  }

  @override
  Future<void> clearWasfaData() async => _values.clear();
}

class _MemoryFamilyContactsStorage implements FamilyContactsStorage {
  List<FamilyContact> _contacts = [];

  @override
  Future<List<FamilyContact>> load() async => List.of(_contacts);

  @override
  Future<void> save(List<FamilyContact> contacts) async {
    _contacts = List.of(contacts);
  }
}

class _MemoryFamilyShareGateway implements FamilyShareGateway {
  @override
  Future<bool> openWhatsApp({
    required String phone,
    required String message,
  }) async => true;

  @override
  Future<bool> share(String message) async => true;

  @override
  Future<void> copy(String message) async {}

  @override
  Future<void> call(String phone) async {}
}
