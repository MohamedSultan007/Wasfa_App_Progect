import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:wasfa/core/ai/prescription_models.dart';
import 'package:wasfa/core/medicines/drug_interaction_service.dart';
import 'package:wasfa/core/medicines/drug_knowledge_service.dart';
import 'package:wasfa/core/storage/local_key_value_store.dart';
import 'package:wasfa/features/family/family_contacts_storage.dart';
import 'package:wasfa/features/reminders/dose_schedule.dart';
import 'package:wasfa/features/reminders/dose_tracking.dart';
import 'package:wasfa/features/reminders/notification_gateway.dart';
import 'package:wasfa/features/reminders/reminder_settings_storage.dart';
import 'package:wasfa/features/reminders/schedule_editor.dart';
import 'package:wasfa/screens/home_screen.dart';
import 'package:wasfa/theme/wasfa_theme.dart';
import 'package:wasfa/wasfa_app.dart';

void main() {
  test(
    'formats sub-hour, exact and mixed overdue durations in both locales',
    () {
      for (final (minutes, ar, en) in [
        (0, 'متأخرة من 0 دقيقة', '0 min overdue'),
        (45, 'متأخرة من 45 دقيقة', '45 min overdue'),
        (60, 'متأخرة من ساعة', '1h overdue'),
        (120, 'متأخرة من ساعتين', '2h overdue'),
        (283, 'متأخرة من 4 ساعات و43 دقيقة', '4h 43m overdue'),
        (661, 'متأخرة من 11 ساعة ودقيقة', '11h 1m overdue'),
      ]) {
        final elapsed = Duration(minutes: minutes);
        expect(formatOverdueDuration(elapsed, isArabic: true), ar);
        expect(formatOverdueDuration(elapsed, isArabic: false), en);
      }
    },
  );

  testWidgets(
    'sheet edits existing time, adds a time and protects the last enabled slot',
    (tester) async {
      MedicationReminderSettings? saved;
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
            child: child!,
          ),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async {
                  saved = await showScheduleEditor(
                    context,
                    medicine: _medicine,
                    initial: MedicationReminderSettings.defaultsFor(_medicine),
                  );
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      final remove = find.widgetWithIcon(
        IconButton,
        Icons.remove_circle_outline,
      );
      expect(tester.widget<IconButton>(remove).onPressed, isNull);
      Future<void> pick(Finder opener, TimeOfDay time) async {
        await _tap(tester, opener);
        expect(find.byType(WasfaTimePickerDialog), findsOneWidget);
        final pickerContext = tester.element(find.byType(WasfaTimePickerDialog));
        expect(MediaQuery.alwaysUse24HourFormatOf(pickerContext), isFalse);
        Navigator.of(pickerContext).pop(time);
        await tester.pumpAndSettle();
      }

      await pick(find.text('9:00 AM'), const TimeOfDay(hour: 8, minute: 15));
      await pick(find.text('Add time'), const TimeOfDay(hour: 18, minute: 45));
      expect(find.text('8:15 AM'), findsOneWidget);
      expect(find.text('6:45 PM'), findsOneWidget);
      await _tap(tester, remove.first);
      expect(tester.widget<IconButton>(remove).onPressed, isNull);
      await _tap(tester, find.byType(Switch));
      await _tap(tester, remove);
      expect(remove, findsNothing);
      await _tap(tester, find.byType(Switch));
      expect(find.text('9:00 AM'), findsOneWidget);
      await _tap(tester, find.text('3 times daily'));
      await _tap(tester, find.text('Save'));
      expect(saved?.times, ['08:00', '14:00', '21:00']);
      expect(saved?.enabled, isTrue);
    },
  );

  testWidgets(
    'Review drafts activate at confirmation and both tabs reschedule the saved medicine',
    (tester) async {
      final store = _Store();
      final gateway = _Gateway();
      final knowledge = DrugKnowledgeService(entries: const []);
      await tester.pumpWidget(
        WasfaApp(
          localKeyValueStore: store,
          notificationGateway: gateway,
          drugKnowledgeService: knowledge,
          drugInteractionService: DrugInteractionService(
            knowledge: knowledge,
            rules: const [],
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 1100));
      await tester.pumpAndSettle();
      await _tap(tester, find.text('Scan prescription now'));
      await _tap(tester, find.text('Try a sample prescription'));
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -550));
      await tester.pumpAndSettle();
      await _tap(tester, find.text('Edit times'));
      await _tap(tester, find.text('Before bed'));
      await _tap(tester, find.text('Save'));
      final storage = ReminderSettingsStorage(store: store);
      expect((await storage.loadDrafts()).values.single.times, ['22:00']);
      expect(await storage.load(), isEmpty);
      expect(gateway.times, isEmpty);
      await _tap(tester, find.text('Confirm these are my medicines'));
      expect((await storage.load()).values.single.times, ['22:00']);
      expect(gateway.times.values, ['22:00']);
      await _tap(tester, find.text('My Meds'));
      await _tap(tester, find.text('10:00 PM'));
      await _tap(tester, find.text('Twice daily'));
      await _tap(tester, find.text('Save'));
      expect(gateway.times.values, ['09:00', '21:00']);
      // Let the save confirmation clear before tapping the next dose underneath it.
      ScaffoldMessenger.of(tester.element(find.byType(SnackBar)))
          .removeCurrentSnackBar();
      await tester.pumpAndSettle();
      await _tap(tester, find.text('Home'));
      final today = find.byKey(const PageStorageKey('wasfa-today-scroll'));
      final scroll = find
          .descendant(of: today, matching: find.byType(Scrollable))
          .first;
      final doseChip = find.widgetWithText(ActionChip, '9:00 PM').hitTestable();
      await tester.scrollUntilVisible(doseChip, 180, scrollable: scroll);
      await tester.pumpAndSettle();
      await tester.tap(doseChip);
      await tester.pumpAndSettle();
      await _tap(tester, find.byType(Switch).last);
      await _tap(tester, find.text('Save'));
      expect((await storage.load()).values.single.enabled, isFalse);
      expect(gateway.times, isEmpty);
      expect(tester.takeException(), isNull);
    },
  );

  for (final dark in [false, true]) {
    testWidgets(
      'care card renders accessible colors, sent status and actions (dark $dark)',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            theme: dark ? WasfaTheme.dark : WasfaTheme.light,
            home: Scaffold(
              body: CaregiverMissedDoseCard(
                item: TodayDoseItem(
                  medicine: _medicine,
                  time: DateTime.now().subtract(const Duration(minutes: 283)),
                  key: 'occurrence',
                  status: DoseStatus.overdue,
                ),
                contact: const FamilyContact(
                  name: 'Nora',
                  phone: '01012345678',
                  isPrimary: true,
                ),
                onWhatsApp: () {},
                onCall: () {},
                escalationStatus: 'Alert sent to Nora',
              ),
            ),
          ),
        );
        expect(
          tester.widget<Card>(find.byType(Card)).color,
          WasfaPalette(dark).warningSurface,
        );
        expect(find.textContaining('4h 43m overdue'), findsOneWidget);
        expect(find.text('Alert sent to Nora'), findsOneWidget);
        expect(find.text('Direct call'), findsOneWidget);
        final button = tester.widget<FilledButton>(
          find.widgetWithText(FilledButton, 'Notify Nora on WhatsApp'),
        );
        expect(
          button.style!.backgroundColor!.resolve({}),
          WasfaPalette(dark).actionPrimaryBg,
        );
        expect(button.style!.foregroundColor!.resolve({}), WasfaPalette(dark).actionPrimaryFg);
        expect(tester.takeException(), isNull);
      },
    );
  }
}

Future<void> _tap(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

const _medicine = PrescriptionMedicine(
  brandName: 'Sample medicine',
  activeIngredientGuess: '',
  dosage: 'Sample dose',
  frequency: 'Once daily',
  mealTiming: 'After food',
  duration: '7 days',
  simpleArabicInstruction: 'Example instruction.',
  confidence: 'high',
  uncertainFields: [],
);

class _Store implements LocalKeyValueStore {
  final _values = {
    'wasfa.settings.v1': '{"languageCode":"en","themeMode":"light","textSize":0,"highContrast":false}',
    'wasfa.profile.v1': '{"displayName":"Guest","isGuest":true}',
  };
  @override
  Future<String?> read(String key) async => _values[key];
  @override
  Future<void> write(String key, String value) async => _values[key] = value;
  @override
  Future<void> remove(String key) async => _values.remove(key);
  @override
  Future<void> clearWasfaData() async => _values.clear();
}

class _Gateway extends NoopNotificationGateway {
  final times = <int, String>{};
  @override
  Future<void> schedule({
    required ReminderNotification notification,
    required DateTime scheduledAt,
    required ReminderScheduleMode mode,
    required bool repeatsDaily,
  }) async {
    if (repeatsDaily) {
      times[notification.id] =
          jsonDecode(notification.payload)['time'] as String;
    }
  }

  @override
  Future<void> cancel(int id) async => times.remove(id);
}
