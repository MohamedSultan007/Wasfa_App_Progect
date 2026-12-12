import 'package:flutter/rendering.dart' show RenderParagraph;

import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:wasfa/core/ai/prescription_models.dart';
import 'package:wasfa/core/medicines/drug_interaction_service.dart';
import 'package:wasfa/core/medicines/drug_knowledge_service.dart';
import 'package:wasfa/core/storage/local_key_value_store.dart';
import 'package:wasfa/features/auth/auth_service.dart';
import 'package:wasfa/features/family/auto_whatsapp_escalation_service.dart';
import 'package:wasfa/features/family/family_contacts_storage.dart';
import 'package:wasfa/features/family/escalation_settings_card.dart';
import 'package:wasfa/features/medicines/medicine_storage.dart';
import 'package:wasfa/features/family/family_share_service.dart';
import 'package:wasfa/features/reminders/dose_tracking.dart';
import 'package:wasfa/features/reminders/notification_gateway.dart';
import 'package:wasfa/screens/home_screen.dart';
import 'package:wasfa/theme/wasfa_theme.dart';
import 'package:wasfa/wasfa_app.dart';
import 'package:wasfa/widgets/drug_safety_alerts_panel.dart';

void main() {
  testWidgets('Medicines keeps variable-height cards mounted during a reverse drag', (tester) async {
    _phoneViewport(tester);
    final store = _MemoryKeyValueStore();
    await _saveProfile(store);
    await SharedPreferencesMedicineStorage(store: store).saveMedicines([
      for (var i = 0; i < 24; i++) _medicine().copyWith(
        brandName: 'Prescription $i',
        dosage: i.isEven ? 'قرص واحد' : List.filled(6, 'تعليمات الجرعة المسجلة في الوصفة').join(' '),
      ),
    ]);
    await tester.pumpWidget(_app(store: store));
    await tester.pumpAndSettle();
    await tester.tap(find.text('أدويتي'));
    await tester.pumpAndSettle();
    final scroll = find.byKey(const PageStorageKey('wasfa-medicines-scroll'));
    final controller = tester.widget<ScrollView>(scroll).controller!;
    final first = find.descendant(of: scroll, matching: find.text('Prescription 0'));
    final initial = tester.element(first);
    var builds = 0;
    final prior = debugOnRebuildDirtyWidget;
    debugOnRebuildDirtyWidget = (element, builtOnce) {
      prior?.call(element, builtOnce);
      if (element.widget.runtimeType.toString() == '_TodayMedicineCard') builds++;
    };
    try {
      final gesture = await tester.startGesture(const Offset(178, 500));
      for (final delta in [-80.0, 80.0]) {
        for (var i = 0; i < 50; i++) {
          final before = controller.offset;
          await gesture.moveBy(Offset(0, delta));
          await tester.pump(const Duration(milliseconds: 18));
          final change = controller.offset - before;
          expect(change * delta, lessThanOrEqualTo(0.1));
          expect(change.abs(), lessThanOrEqualTo(80.1));
        }
        if (delta < 0) expect(controller.offset, greaterThan(3500));
      }
      await gesture.up();
      await tester.pumpAndSettle();
      expect(builds, 0);
      expect(tester.element(first), same(initial));
      expect(controller.positions, hasLength(1));
    } finally {
      debugOnRebuildDirtyWidget = prior;
    }
  });

  testWidgets('family tab saves Egyptian contact as primary caregiver', (
    tester,
  ) async {
    await tester.pumpWidget(_app());
    await tester.pump(const Duration(milliseconds: 1100));
    await tester.pumpAndSettle();
    await tester.tap(find.text('تخطّي'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('الدخول كضيف'));
    await tester.tap(find.text('الدخول كضيف'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('أسرتي'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('أضف قريباً'));
    await tester.tap(find.text('أضف قريباً'));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextFormField).at(0), 'منى');
    await tester.enterText(find.byType(TextFormField).at(1), '01012345678');
    await tester.tap(find.text('حفظ بيانات القريب'));
    await tester.pumpAndSettle();

    expect(find.text('منى'), findsOneWidget);
    expect(find.text('المتابع الرئيسي'), findsOneWidget);
    expect(find.text('إرسال ملخص أدويتي عبر واتساب'), findsOneWidget);

    final familyList = tester.widget<CustomScrollView>(
      find.byKey(const PageStorageKey('wasfa-family-scroll')),
    );
    final familyOffset = familyList.controller!.offset;
    await tester.tap(find.text('الرئيسية'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('أسرتي'));
    await tester.pumpAndSettle();
    expect(familyList.controller!.offset, familyOffset);
    familyList.controller!.jumpTo(0);
    await tester.pumpAndSettle();
    expect(find.text('بطاقة الأدوية والرعاية السريعة'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Home reuses mounted dose cards on a long reverse drag', (tester) async {
    _phoneViewport(tester);
    final store = _MemoryKeyValueStore();
    await _saveProfile(store);
    await SharedPreferencesMedicineStorage(store: store).saveMedicines([
      for (var index = 0; index < 48; index++)
        _medicine().copyWith(brandName: 'Medicine $index'),
    ]);
    await tester.pumpWidget(_app(store: store, clock: () => DateTime(2026, 12, 11, 18)));
    await tester.pumpAndSettle();
    final home = find.byKey(const PageStorageKey('wasfa-today-scroll'));
    final controller = tester.widget<ScrollView>(home).controller!;
    var doseBuilds = 0;
    var headerBuilds = 0;
    final previousCallback = debugOnRebuildDirtyWidget;
    debugOnRebuildDirtyWidget = (element, builtOnce) {
      previousCallback?.call(element, builtOnce);
      final widget = element.widget;
      if (widget.runtimeType.toString() == '_DoseItemCard') doseBuilds++;
      if (widget is DrugSafetyAlertsPanel ||
          widget.key == const Key('home-header-paint') ||
          widget.key == const Key('home-adherence-paint')) {
        headerBuilds++;
      }
    };
    try {
      final gesture = await tester.startGesture(const Offset(185, 505));
      Future<void> drag(double dy, int steps) async {
        for (var i = 0; i < steps; i++) {
          await gesture.moveBy(Offset(0, dy));
          await tester.pump(const Duration(milliseconds: 16));
        }
      }

      await drag(-82, 55);
      expect(controller.offset, greaterThan(4000));
      expect(doseBuilds, greaterThan(10), reason: 'new rows are built on first visit');
      expect(headerBuilds, 0);
      doseBuilds = 0;
      await drag(82, 55);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(controller.offset, lessThan(100));
      expect(controller.positions, hasLength(1));
      expect(doseBuilds, 0, reason: 'returning to visited rows must reuse their elements');
      expect(headerBuilds, 0);
      expect(tester.takeException(), isNull);
    } finally {
      debugOnRebuildDirtyWidget = previousCallback;
    }
  });

  testWidgets(
    'all four tabs retain their scrolled positions across a real timer tick',
    (tester) async {
      _phoneViewport(tester);
      final store = _MemoryKeyValueStore();
      await _saveProfile(store);
      await SharedPreferencesMedicineStorage(store: store).saveMedicines([
        for (var i = 0; i < 10; i++) _medicine().copyWith(brandName: 'Med $i'),
      ]);
      await tester.pumpWidget(_app(store: store));
      await tester.pumpAndSettle();

      const tabs = {
        'الرئيسية': 'wasfa-today-scroll',
        'أدويتي': 'wasfa-medicines-scroll',
        'التزامي': 'wasfa-adherence-scroll',
        'أسرتي': 'wasfa-family-scroll',
        'حسابي': 'account-scroll',
      };
      final positions = <String, (ScrollController, double)>{};
      for (final entry in tabs.entries) {
        await tester.tap(find.text(entry.key));
        await tester.pumpAndSettle();
        final view = find.byKey(PageStorageKey(entry.value));
        final controller = tester.widget<ScrollView>(view).controller!;
        await tester.dragFrom(
          tester.getTopLeft(view) + const Offset(180, 420),
          const Offset(0, -190),
        );
        await tester.pumpAndSettle();
        expect(controller.offset, greaterThan(0), reason: entry.key);
        positions[entry.key] = (controller, controller.offset);
      }

      final reads = store.escalationReads;
      await tester.pump(const Duration(minutes: 1));
      await tester.pumpAndSettle();
      expect(store.escalationReads, greaterThan(reads));
      for (final entry in positions.entries) {
        await tester.tap(find.text(entry.key));
        await tester.pumpAndSettle();
        final view = find.byKey(PageStorageKey(tabs[entry.key]!));
        final controller = tester.widget<ScrollView>(view).controller!;
        expect(controller, same(entry.value.$1));
        expect(
          controller.offset,
          closeTo(entry.value.$2, 0.01),
          reason: entry.key,
        );
      }
    },
  );

  testWidgets(
    'Home keeps one vertical position through a bidirectional drag and a care update',
    (tester) async {
      _phoneViewport(tester);
      final store = _MemoryKeyValueStore();
      await _saveProfile(store);
      final now = DateTime(2026, 12, 11, 18);
      final taken = _medicine().copyWith(brandName: 'A Taken medicine');
      final overdue = _medicine().copyWith(brandName: 'Overdue medicine');
      await SharedPreferencesMedicineStorage(store: store).saveMedicines([
        taken,
        overdue,
        for (var i = 0; i < 24; i++)
          _medicine().copyWith(brandName: 'Medicine $i'),
      ]);
      await DoseAdherenceStore(store: store).markTaken(
        DoseTracking.doseOccurrenceKey(taken.persistenceKey, now, '09:00'),
        at: now,
      );
      final contacts = _MemoryFamilyContactsStorage()
        ..contacts = const [
          FamilyContact(name: 'منى', phone: '01012345678', isPrimary: true),
        ];
      final requests = <http.Request>[];
      final client = MockClient((request) async {
        requests.add(request);
        return http.Response('{"messages":[{"id":"wamid.scroll"}]}', 200);
      });
      addTearDown(client.close);
      await tester.pumpWidget(
        _app(
          store: store,
          contacts: contacts,
          escalationHttpClient: client,
          clock: () => now,
        ),
      );
      await tester.pumpAndSettle();
      final home = find.byKey(const PageStorageKey('wasfa-today-scroll'));
      final controller = tester.widget<ScrollView>(home).controller!;
      final safety = find.descendant(
        of: home,
        matching: find.byType(DrugSafetyAlertsPanel, skipOffstage: false),
        skipOffstage: false,
      );
      final safetyElement = tester.element(safety);
      final alert = find.byKey(
        const Key('caregiver-alert-status'),
        skipOffstage: false,
      );
      expect(
        find.byType(CaregiverMissedDoseCard, skipOffstage: false),
        findsOneWidget,
      );
      expect(alert, findsNothing);
      expect(controller.positions, hasLength(1));
      final position = controller.position;

      final gesture = await tester.startGesture(const Offset(185, 500));
      Future<void> drag(double dy, int steps) async {
        for (var index = 0; index < steps; index++) {
          final before = position.pixels;
          await gesture.moveBy(Offset(0, dy));
          await tester.pump(const Duration(milliseconds: 40));
          final delta = position.pixels - before;
          expect(
            delta * dy,
            lessThanOrEqualTo(0.1),
            reason: 'reversed at $before',
          );
          expect(
            delta.abs(),
            lessThanOrEqualTo(dy.abs() + 0.1),
            reason: 'jumped at $before',
          );
          expect(controller.positions.single, same(position));
        }
      }

      await drag(-60, 39);
      expect(position.pixels, greaterThan(2100));
      expect(tester.element(safety), same(safetyElement));

      await const AutoEscalationSettings(
        enabled: true,
        channel: WhatsAppChannel.metaCloudApi,
        caregiverPhone: '201012345678',
        metaPhoneNumberId: '12345',
        metaAccessToken: 'mock-token',
      ).save(store);
      final beforeTick = position.pixels;
      await tester.pump(const Duration(minutes: 1));
      await tester.pump();
      expect(requests, isEmpty, reason: 'periodic dose scanning waits for drag end');
      expect(position.pixels, closeTo(beforeTick, 0.1));
      expect(alert, findsNothing);

      await drag(60, 24);
      await tester.pump(const Duration(milliseconds: 200));
      final beforeRelease = position.pixels;
      await gesture.up();
      await tester.pumpAndSettle();
      expect(position.pixels, closeTo(beforeRelease, 1));
      expect(position.pixels, greaterThan(0));
      expect(requests, hasLength(1));
      expect(find.text('تم تناولها'), findsWidgets);
      expect(alert, findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Family always offers simulation and guides users without a caregiver',
    (tester) async {
      final store = _MemoryKeyValueStore();
      await _saveProfile(store);
      await tester.pumpWidget(_app(store: store));
      await tester.pumpAndSettle();
      await _openFamily(tester);
      final simulate = find.text('محاكاة تأخير وإرسال تلقائي الآن');
      await tester.scrollUntilVisible(
        simulate.hitTestable(),
        190,
        scrollable: find
            .descendant(
              of: find.byKey(const PageStorageKey('wasfa-family-scroll')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.pumpAndSettle();
      await tester.tap(simulate.hitTestable());
      await tester.pumpAndSettle();
      expect(
        find.text('عيّن متابعاً أساسياً برقم هاتف صالح أولاً.'),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'Family sends an actual Meta simulation request and displays the result',
    (tester) async {
      final store = _MemoryKeyValueStore();
      await _saveProfile(store);
      await const AutoEscalationSettings(
        channel: WhatsAppChannel.metaCloudApi,
        enabled: true,
        caregiverPhone: '201012345678',
        metaPhoneNumberId: '12345',
        metaAccessToken: 'mock-token',
      ).save(store);
      final contacts = _MemoryFamilyContactsStorage()
        ..contacts = const [
          FamilyContact(name: 'منى', phone: '01012345678', isPrimary: true),
        ];
      final response = Completer<http.Response>();
      final requests = <http.Request>[];
      final client = MockClient((request) {
        requests.add(request);
        return response.future;
      });
      addTearDown(client.close);
      await tester.pumpWidget(
        _app(store: store, contacts: contacts, escalationHttpClient: client),
      );
      await tester.pumpAndSettle();
      await _openFamily(tester);

      final simulate = find.text('محاكاة تأخير وإرسال تلقائي الآن');
      await tester.scrollUntilVisible(
        simulate.hitTestable(),
        190,
        scrollable: find
            .descendant(
              of: find.byKey(const PageStorageKey('wasfa-family-scroll')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.pumpAndSettle();
      await tester.tap(simulate.hitTestable());
      await tester.pump();
      expect(requests, hasLength(1));
      expect(
        requests.single.url,
        Uri.parse('https://graph.facebook.com/v21.0/12345/messages'),
      );
      expect(requests.single.headers['authorization'], 'Bearer mock-token');
      final body = jsonDecode(requests.single.body) as Map<String, dynamic>;
      expect(body['text']['body'], startsWith('محاكاة تجريبية من وصفة لعدم وجود جرعات متأخرة حالياً.'));
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(
                FilledButton,
                'محاكاة تأخير وإرسال تلقائي الآن',
              ),
            )
            .onPressed,
        isNull,
      );
      expect(find.byType(CircularProgressIndicator), findsOneWidget);

      response.complete(
        http.Response('{"messages":[{"id":"wamid.simulation"}]}', 200),
      );
      await tester.pumpAndSettle();
      expect(
        find.textContaining('قبلت Meta إرسال التنبيه إلى منى الساعة'),
        findsOneWidget,
      );
      expect(find.textContaining('wamid.simulation'), findsOneWidget);
      expect(requests, hasLength(1));
    },
  );

  testWidgets('Family button sends actual overdue doses through Meta', (tester) async {
    _phoneViewport(tester);
    final store = _MemoryKeyValueStore();
    final auth = AuthService(storage: store);
    await auth.createAccount(name: 'Nora Amin', email: 'nora@example.test', password: 'test1234');
    await auth.flushPersistence();
    auth.dispose();
    await SharedPreferencesMedicineStorage(store: store).saveMedicines([
      _medicine().copyWith(brandName: 'Pantoprazole'),
      _medicine().copyWith(brandName: 'Primperan'),
    ]);
    await const AutoEscalationSettings(
      enabled: true,
      thresholdMinutes: 120,
      channel: WhatsAppChannel.metaCloudApi,
      caregiverPhone: '201012345678',
      metaPhoneNumberId: '12345',
      metaAccessToken: 'mock-token',
    ).save(store);
    final contacts = _MemoryFamilyContactsStorage()
      ..contacts = const [FamilyContact(name: 'منى', phone: '01012345678', isPrimary: true)];
    final requests = <http.Request>[];
    final client = MockClient((request) async {
      requests.add(request);
      return http.Response('{"messages":[{"id":"wamid.actual"}]}', 200);
    });
    addTearDown(client.close);
    await tester.pumpWidget(_app(
      store: store, contacts: contacts, escalationHttpClient: client,
      clock: () => DateTime(2026, 12, 11, 10, 10),
    ));
    await tester.pumpAndSettle();
    expect(requests, isEmpty);
    await _openFamily(tester);
    final simulate = find.text('محاكاة تأخير وإرسال تلقائي الآن');
    await tester.scrollUntilVisible(
      simulate.hitTestable(), 190,
      scrollable: find.descendant(
        of: find.byKey(const PageStorageKey('wasfa-family-scroll')),
        matching: find.byType(Scrollable),
      ).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(simulate.hitTestable());
    await tester.pumpAndSettle();
    expect(requests, hasLength(1));
    final message = jsonDecode(requests.single.body)['text']['body'] as String;
    for (final content in ['Nora Amin', 'Pantoprazole', 'Primperan', '9:00 ص']) {
      expect(message, contains(content));
    }
    expect(message, isNot(contains('محاكاة')));
    expect(find.textContaining('wamid.actual'), findsOneWidget);
  });

  testWidgets(
    'WhatsApp settings use a keyboard-safe sheet with equal actions',
    (tester) async {
      _phoneViewport(tester);
      final store = _MemoryKeyValueStore();
      await _saveProfile(store);
      await tester.pumpWidget(_app(store: store));
      await tester.pumpAndSettle();
      await _openFamily(tester);
      final settings = find.text('إعداد الإرسال التلقائي');
      await tester.scrollUntilVisible(
        settings.hitTestable(),
        190,
        scrollable: find
            .descendant(
              of: find.byKey(const PageStorageKey('wasfa-family-scroll')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.pumpAndSettle();
      await tester.tap(settings.hitTestable());
      await tester.pumpAndSettle();
      final sheet = find.byType(BottomSheet);
      expect(sheet, findsOneWidget);
      expect(find.byType(AlertDialog), findsNothing);
      expect(
        find.descendant(of: sheet, matching: find.text('قناة الإرسال')),
        findsOneWidget,
      );

      tester.view.viewInsets = const FakeViewPadding(bottom: 295);
      await tester.pumpAndSettle();
      final scroller = find.descendant(
        of: sheet,
        matching: find.byType(Scrollable),
      );
      final save = find.widgetWithText(FilledButton, 'احفظ');
      await tester.scrollUntilVisible(
        save.hitTestable(),
        160,
        scrollable: scroller.first,
      );
      await tester.pumpAndSettle();
      final cancel = find.widgetWithText(OutlinedButton, 'إلغاء');
      expect(tester.getSize(save).width, tester.getSize(cancel).width);
      expect(tester.getBottomLeft(save).dy, lessThanOrEqualTo(700 - 295));
      expect(tester.takeException(), isNull);
    },
  );

  for (final locale in ['ar', 'en']) {
    testWidgets(
      'both status badges preserve their full text at 360px in $locale',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(360, 800);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetPhysicalSize);
        final store = _MemoryKeyValueStore();
        const contact = FamilyContact(
          name: 'تجربة أحمد',
          phone: '01012345678',
          isPrimary: true,
        );
        await const AutoEscalationSettings(
          enabled: true,
          caregiverPhone: '201012345678',
          metaPhoneNumberId: '12345',
          metaAccessToken: 'mock-token',
        ).save(store);
        final receipt = EscalationReceipt(
          AlertResult.accepted,
          contact.name,
          DateTime(2026, 12, 11, 17, 59),
          channel: WhatsAppChannel.metaCloudApi,
        );
        final label = receipt.label(locale == 'ar');
        expect(label, contains(locale == 'ar' ? '5:59 م' : '5:59 PM'));
        if (locale == 'en') expect(label, contains('\u2068تجربة أحمد\u2069'));
        await tester.pumpWidget(
          MaterialApp(
            locale: Locale(locale),
            supportedLocales: const [Locale('ar'), Locale('en')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            theme: WasfaTheme.light,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context)
                  .copyWith(textScaler: TextScaler.linear(1.65)),
              child: child!,
            ),
            home: Scaffold(
              body: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Column(
                  children: [
                    CaregiverMissedDoseCard(
                      item: TodayDoseItem(
                        medicine: _medicine(),
                        time: receipt.at,
                        key: 'test',
                        status: DoseStatus.overdue,
                      ),
                      contact: contact,
                      onWhatsApp: () {},
                      onCall: () {},
                      escalationStatus: label,
                    ),
                    EscalationSettingsCard(
                      store: store,
                      contact: contact,
                      globalEnabled: true,
                      onSaved: () async {},
                      simulate: (_, _) async => receipt,
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        for (final (key, expectedText) in [
          ('caregiver-alert-status', label),
          (
            'family-escalation-status',
            locale == 'ar'
                ? 'مفعّل — يرسل واتساب تلقائياً بدون تدخل'
                : 'On — sends WhatsApp automatically',
          ),
        ]) {
          final badge = find.byKey(Key(key));
          await tester.ensureVisible(badge);
          await tester.pumpAndSettle();
          final text = find.descendant(
            of: badge,
            matching: find.text(expectedText),
          );
          final paragraph = tester.renderObject<RenderParagraph>(text);
          expect(paragraph.didExceedMaxLines, isFalse, reason: expectedText);
          final bounds = tester.getRect(text);
          final badgeBounds = tester.getRect(badge);
          expect(bounds.left, greaterThan(badgeBounds.left));
          expect(bounds.right, lessThan(badgeBounds.right));
          final boxes = paragraph.getBoxesForSelection(
            TextSelection(baseOffset: 0, extentOffset: expectedText.length),
          );
          for (final box in boxes) {
            expect(
              bounds.left + box.left,
              greaterThanOrEqualTo(badgeBounds.left - 0.1),
            );
            expect(
              bounds.left + box.right,
              lessThanOrEqualTo(badgeBounds.right + 0.1),
            );
          }
        }
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('caregiver missed-dose card offers WhatsApp and call actions', (
    tester,
  ) async {
    var messages = 0;
    var calls = 0;
    final medicine = _medicine();
    final item = TodayDoseItem(
      medicine: medicine,
      time: DateTime(2026, 12, 11, 9),
      key: 'dose',
      status: DoseStatus.overdue,
    );
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('ar'),
        supportedLocales: const [Locale('ar'), Locale('en')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        theme: WasfaTheme.light,
        home: Scaffold(
          body: CaregiverMissedDoseCard(
            item: item,
            contact: const FamilyContact(
              name: 'منى',
              phone: '01012345678',
              isPrimary: true,
            ),
            onWhatsApp: () => messages++,
            onCall: () => calls++,
          ),
        ),
      ),
    );
    expect(find.textContaining('دواء تجريبي'), findsOneWidget);
    final whatsapp = find.widgetWithText(FilledButton, 'أبلغ منى عبر واتساب');
    final call = find.widgetWithText(OutlinedButton, 'اتصال مباشر');
    expect(tester.getSize(whatsapp), tester.getSize(call));
    expect(tester.getSize(call).height, 48);
    await tester.tap(find.text('أبلغ منى عبر واتساب'));
    await tester.tap(find.text('اتصال مباشر'));
    expect(messages, 1);
    expect(calls, 1);
    expect(tester.takeException(), isNull);
  });
}

void _phoneViewport(WidgetTester tester) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(390, 700);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetViewInsets);
}

Future<void> _saveProfile(_MemoryKeyValueStore store) async {
  final auth = AuthService(storage: store);
  await auth.continueAsGuest(guestName: 'ضيف');
  await auth.flushPersistence();
  auth.dispose();
}

Future<void> _openFamily(WidgetTester tester) async {
  await tester.tap(find.text('أسرتي'));
  await tester.pumpAndSettle();
}

WasfaApp _app({
  _MemoryKeyValueStore? store,
  _MemoryFamilyContactsStorage? contacts,
  http.Client? escalationHttpClient,
  DateTime Function() clock = DateTime.now,
}) {
  final knowledge = DrugKnowledgeService(entries: const []);
  return WasfaApp(
    localKeyValueStore: store ?? _MemoryKeyValueStore(),
    familyContactsStorage: contacts ?? _MemoryFamilyContactsStorage(),
    escalationHttpClient: escalationHttpClient,
    clock: clock,
    notificationGateway: const NoopNotificationGateway(),
    familyShareGateway: const _NoopFamilyShareGateway(),
    drugKnowledgeService: knowledge,
    drugInteractionService: DrugInteractionService(
      knowledge: knowledge,
      rules: const [],
    ),
  );
}

PrescriptionMedicine _medicine() => const PrescriptionMedicine(
  brandName: 'دواء تجريبي',
  activeIngredientGuess: '',
  dosage: 'قرص واحد',
  frequency: 'مرة يومياً',
  mealTiming: 'بعد الأكل',
  duration: '7 أيام',
  simpleArabicInstruction: 'اتبع تعليمات الطبيب.',
  confidence: 'high',
  uncertainFields: [],
);

class _MemoryKeyValueStore implements LocalKeyValueStore {
  final Map<String, String> values = {};
  int escalationReads = 0;

  @override
  Future<String?> read(String key) async {
    if (key == AutoEscalationSettings.storageKey) escalationReads++;
    return values[key];
  }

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

class _MemoryFamilyContactsStorage implements FamilyContactsStorage {
  List<FamilyContact> contacts = [];

  @override
  Future<List<FamilyContact>> load() async => List.of(contacts);

  @override
  Future<void> save(List<FamilyContact> contacts) async {
    this.contacts = List.of(contacts);
  }
}

class _NoopFamilyShareGateway implements FamilyShareGateway {
  const _NoopFamilyShareGateway();

  @override
  Future<void> call(String phone) async {}

  @override
  Future<void> copy(String message) async {}

  @override
  Future<bool> openWhatsApp({
    required String phone,
    required String message,
  }) async => true;

  @override
  Future<bool> share(String message) async => true;
}
