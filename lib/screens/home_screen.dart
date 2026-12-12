import 'package:wasfa/widgets/wasfa_message.dart';

import 'dart:async';

import 'package:flutter/foundation.dart'
    show listEquals, setEquals, ValueListenable;
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

import '../app/app_strings.dart';
import '../app/wasfa_settings.dart';
import '../core/ai/prescription_models.dart';
import '../core/medicines/drug_interaction_service.dart';
import '../core/medicines/drug_knowledge_service.dart';
import '../core/medicines/drug_grounding_service.dart';
import '../core/voice/medicine_voice_text.dart';
import '../core/voice/voice_assistant_service.dart';
import '../features/family/family_contacts_storage.dart';
import '../features/family/auto_whatsapp_escalation_service.dart';
import '../features/family/escalation_monitor.dart';
import '../features/family/escalation_settings_card.dart';
import '../features/family/background_escalation.dart';
import '../core/storage/local_key_value_store.dart';
import '../core/storage/account_store.dart';
import '../features/family/family_share_service.dart';
import '../features/auth/auth_service.dart';
import '../features/medicines/medicine_storage.dart';
import '../features/medicines/medicine_details_sheet.dart';
import '../features/reminders/dose_tracking.dart';
import '../features/reminders/dose_schedule.dart';
import '../features/reminders/schedule_editor.dart';
import '../features/reminders/reminder_notification_service.dart';
import '../features/reminders/reminder_settings_storage.dart';
import '../features/prescription/review_screen.dart';
import '../theme/wasfa_theme.dart';
import 'settings_screen.dart';
import '../widgets/drug_safety_alerts_panel.dart';
import '../widgets/voice_read_button.dart';
import '../widgets/status_badge.dart';
import '../widgets/wasfa_brand_mark.dart';
import '../widgets/wasfa_filter_chips.dart';
import '../widgets/medicine_catalogue_strip.dart';
import '../core/utils/time_format.dart';
import '../core/utils/bidi_text.dart';


part 'home/adherence_tab.dart';
part 'home/home_dialogs.dart';
part 'home/home_widgets.dart';
class HomeScreen extends StatefulWidget {
  const HomeScreen({
    required this.medicines,
    required this.authService,
    required this.familyContactsStorage,
    required this.medicineStorage,
    required this.takenKeys,
    required this.reminderSettingsStorage,
    required this.doseAdherenceStore,
    required this.reminderNotificationService,
    required this.familyShareService,
    required this.careProfileStorage,
    required this.voiceAssistantService,
    required this.loadDrugInteractions,
    this.loadDrugKnowledge,
    this.loadDrugGrounding,
    required this.onScan,
    required this.onCameraScan,
    required this.onGalleryScan,
    required this.onTryExample,
    this.onClearLocalData,
    this.onSignOut,
    this.postSignOutRoute = '/auth',
    this.accountIsActive,
    this.synced,
    this.onDisposed,
    this.escalationHttpClient,
    this.clock = DateTime.now,
    super.key,
  });

  final ValueNotifier<List<PrescriptionMedicine>> medicines;
  final AuthService authService;
  final FamilyContactsStorage familyContactsStorage;
  final MedicineStorage medicineStorage;
  final ValueNotifier<Set<String>> takenKeys;
  final ReminderSettingsStorage reminderSettingsStorage;
  final DoseAdherenceStore doseAdherenceStore;
  final ReminderNotificationService reminderNotificationService;
  final FamilyShareService familyShareService;
  final CareProfileStorage careProfileStorage;
  final VoiceAssistantService voiceAssistantService;
  final Future<DrugInteractionService> Function() loadDrugInteractions;
  final Future<DrugKnowledgeService> Function()? loadDrugKnowledge;
  final Future<DrugGroundingService> Function()? loadDrugGrounding;
  final VoidCallback onScan;
  final VoidCallback onCameraScan;
  final VoidCallback onGalleryScan;
  final VoidCallback onTryExample;
  final Future<void> Function()? onClearLocalData;
  final Future<void> Function()? onSignOut;
  final String postSignOutRoute;
  final bool Function()? accountIsActive;
  final ValueListenable<int>? synced;
  final VoidCallback? onDisposed;
  final http.Client? escalationHttpClient;
  final DateTime Function() clock;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  final TextEditingController _searchController = TextEditingController();
  final Set<String> _takenMedicineKeys = {};
  Set<String> _takenFromHistory = const {};
  late Future<List<FamilyContact>> _familyContactsFuture;
  late Future<CareProfile> _careProfileFuture;
  late Future<List<DrugSafetyAlert>> _safetyAlertsFuture;
  Map<String, MedicationReminderSettings> _reminderSettings = const {};
  List<DoseRecord> _doseRecords = const [];
  bool _phaseFourLoadFailed = false;
  bool _reminderDataLoaded = false;
  Future<void> _escalationUpdates = Future.value();
  final _careAlert =
      ValueNotifier<({TodayDoseItem? dose, EscalationReceipt? receipt})>((
        dose: null,
        receipt: null,
      ));
  ({TodayDoseItem? dose, EscalationReceipt? receipt})? _pendingCareAlert;
  late final List<ScrollController> _scrollControllers;
  final _selectedTab = ValueNotifier(0);
  List<TodayDoseItem> _todayDoses = const [];
  WeeklyAdherence? _adherence;
  List<DateTime> _adherenceDays = const [];
  late final AppLifecycleListener _lifecycle;
  Timer? _escalationTimer;
  bool _periodicEscalationPending = false;
  List<PrescriptionMedicine> _matchingMedicines = const [];
  List<_DoseItemCard> _doseCards = const [];
  Map<String, int> _doseIndices = const {};
  bool _globalRemindersEnabled = true;
  bool _changingReminders = false;
  Set<String> _knownMedicineKeys = const {};
  _DoseFilter _doseFilter = _DoseFilter.all;
  _DoseFilter _medicineFilter = _DoseFilter.all;
  bool _catalogueOpened = false;
  String _searchQuery = '';

  @override
  void initState() {
    super.initState();
    _scrollControllers = List.generate(5, (_) => ScrollController());
    widget.authService.addListener(_handleAuthUpdate);
    widget.synced?.addListener(_handleCloudUpdate);
    widget.medicines.addListener(_handleMedicinesUpdate);
    widget.takenKeys.addListener(_handleTakenKeysUpdate);
    _takenMedicineKeys.addAll(widget.takenKeys.value);
    _familyContactsFuture = widget.familyContactsStorage.load();
    _careProfileFuture = widget.careProfileStorage.load();
    _safetyAlertsFuture = _analyzeSafety(widget.medicines.value);
    _updateMedicineSearch();
    _lifecycle = AppLifecycleListener(
      onResume: () {
        _startEscalationChecks();
        if (_reminderDataLoaded) unawaited(_syncReminderSettings(force: true));
      },
      onPause: () => _escalationTimer?.cancel(),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(_loadReminderData());
      _startEscalationChecks();
    });
  }

  @override
  void dispose() {
    widget.authService.removeListener(_handleAuthUpdate);
    widget.synced?.removeListener(_handleCloudUpdate);
    widget.medicines.removeListener(_handleMedicinesUpdate);
    widget.takenKeys.removeListener(_handleTakenKeysUpdate);
    _escalationTimer?.cancel();
    _lifecycle.dispose();
    _searchController.dispose();
    _selectedTab.dispose();
    _careAlert.dispose();
    for (final controller in _scrollControllers) {
      controller.dispose();
    }
    widget.onDisposed?.call();
    super.dispose();
  }

  bool get _accountActive => widget.accountIsActive?.call() ?? true;

  void _handleCloudUpdate() {
    if (!mounted || !_accountActive) return;
    setState(() {
      _familyContactsFuture = widget.familyContactsStorage.load();
    });
    unawaited(_reloadDoseHistory());
  }

  Future<void> _reloadDoseHistory() async {
    try {
      final records = await widget.doseAdherenceStore.load(
        today: widget.clock(),
      );
      if (!mounted || !_accountActive) return;
      final medicines = widget.medicines.value;
      final schedules = await widget.reminderSettingsStorage.load();
      if (!mounted ||
          !_accountActive ||
          !identical(medicines, widget.medicines.value)) {
        return;
      }
      if (listEquals(
            records.map((record) => record.toJson().toString()).toList(),
            _doseRecords.map((record) => record.toJson().toString()).toList(),
          ) &&
          _sameSchedules(schedules)) {
        return;
      }
      setState(() {
        _doseRecords = records;
        _updateDoseLists();
      });
      await _syncReminderSettings();
    } on Exception catch (error) {
      debugPrint('Wasfa could not reload account data: ${error.runtimeType}');
    }
  }

  bool _sameSchedules(Map<String, MedicationReminderSettings> schedules) =>
      schedules.length == _reminderSettings.length &&
      schedules.entries.every((entry) {
        final previous = _reminderSettings[entry.key];
        return previous?.enabled == entry.value.enabled &&
            previous?.courseStartDate == entry.value.courseStartDate &&
            listEquals(previous?.times, entry.value.times);
      });

  void _handleAuthUpdate() {
    if (mounted) setState(() {});
  }

  void _handleMedicinesUpdate() {
    if (!mounted) return;
    setState(() {
      _safetyAlertsFuture = _analyzeSafety(widget.medicines.value);
      _updateMedicineSearch();
      _updateDoseLists();
    });
    if (_reminderDataLoaded) {
      unawaited(
        _syncReminderSettings().catchError((
          Object error,
          StackTrace stackTrace,
        ) {
          FlutterError.reportError(
            FlutterErrorDetails(
              exception: error,
              stack: stackTrace,
              library: 'Wasfa medicine reminder synchronization',
            ),
          );
        }),
      );
    }
  }

  void _handleTakenKeysUpdate() {
    if (!mounted || setEquals(_takenMedicineKeys, widget.takenKeys.value)) {
      return;
    }
    setState(() {
      _takenMedicineKeys
        ..clear()
        ..addAll(widget.takenKeys.value);
      _updateDoseLists();
    });
  }

  Future<List<DrugSafetyAlert>> _analyzeSafety(
    List<PrescriptionMedicine> medicines,
  ) async {
    final service = await widget.loadDrugInteractions();
    return service.analyze(medicines: medicines);
  }

  void _toggleTaken(PrescriptionMedicine medicine) {
    late final bool shouldTake;
    setState(() {
      final wasLocallyTaken = _takenMedicineKeys.remove(
        medicine.persistenceKey,
      );
      shouldTake =
          !wasLocallyTaken &&
          !_takenFromHistory.contains(medicine.persistenceKey);
      if (shouldTake) _takenMedicineKeys.add(medicine.persistenceKey);
      _updateDoseLists();
    });
    final keys = Set<String>.unmodifiable(_takenMedicineKeys);
    widget.takenKeys.value = keys;
    unawaited(
      widget.medicineStorage.saveTakenKeys(keys).catchError((
        Object error,
        StackTrace stackTrace,
      ) {
        FlutterError.reportError(
          FlutterErrorDetails(
            exception: error,
            stack: stackTrace,
            library: 'Wasfa daily dose persistence',
          ),
        );
      }),
    );
    unawaited(_setAllTodayDosesTaken(medicine, shouldTake));
  }

  Future<void> _setAllTodayDosesTaken(
    PrescriptionMedicine medicine,
    bool taken,
  ) async {
    final items = _todayItems(medicines: [medicine], now: widget.clock());
    for (final item in items) {
      if (taken) {
        await widget.doseAdherenceStore.markTaken(item.key, at: widget.clock());
      } else {
        await widget.doseAdherenceStore.undo(item.key, today: widget.clock());
      }
    }
    final records = await widget.doseAdherenceStore.load(today: widget.clock());
    if (!mounted) return;
    setState(() {
      _doseRecords = records;
      _updateDoseLists();
    });
    unawaited(_checkEscalation());
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context);
    final tabs = [
      strings.text('tab.home'),
      strings.text('tab.medicines'),
      strings.text('tab.adherence'),
      strings.text('tab.family'),
      strings.text('tab.account'),
    ];

    final tabPages = [
      _homeTab(),
      _medicinesTab(),
      _adherenceTab(),
      _familyTab(),
      _accountTab(),
    ].map((tab) => RepaintBoundary(child: tab)).toList();
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: ValueListenableBuilder<int>(
          valueListenable: _selectedTab,
          builder: (context, selected, _) =>
              IndexedStack(index: selected, children: tabPages),
        ),
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Container(
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surface,
            border: Border(
              top: BorderSide(color: WasfaPalette.of(context).surfaceSoft),
            ),
          ),
          margin: EdgeInsets.zero,
          padding: const EdgeInsets.all(4),
          child: ValueListenableBuilder<int>(
            valueListenable: _selectedTab,
            builder: (context, selected, _) => Row(
              children: [
                for (var index = 0; index < tabs.length; index++)
                  Expanded(
                    child: _NavigationDestination(
                      label: tabs[index],
                      icon: switch (index) {
                        0 => Icons.home_rounded,
                        1 => Icons.medication_outlined,
                        2 => Icons.insights_rounded,
                        3 => Icons.group_outlined,
                        _ => Icons.person_outline_rounded,
                      },
                      selected: selected == index,
                      onTap: () {
                        HapticFeedback.selectionClick();
                        FocusManager.instance.primaryFocus?.unfocus();
                        _openTab(index);
                      },
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _openTab(int index) {
    if (index == 1 && !_catalogueOpened) {
      setState(() => _catalogueOpened = true);
    }
    _selectedTab.value = index;
  }

  Widget _homeTab() {
    final strings = AppStrings.of(context);
    final theme = Theme.of(context);

    final header = <Widget>[
      const SizedBox(height: 12),
      RepaintBoundary(child: _heroCard()),
      const SizedBox(height: 12),
      _quickServices(),
      const SizedBox(height: 14),
      RepaintBoundary(
        child: DrugSafetyAlertsPanel(
          alerts: _safetyAlertsFuture,
          showLoading: false,
        ),
      ),
      const SizedBox(height: 4),
      Row(
        children: [
          Expanded(
            child: Text(
              strings.text('home.today'),
              style: theme.textTheme.titleLarge,
            ),
          ),
          _todaySummaryButton(),
          TextButton(
            onPressed: () => _openTab(1),
            child: Text(strings.text('home.showAll')),
          ),
        ],
      ),
      _doseFilters(),
      const SizedBox(height: 12),
    ];
    final cards = _doseCards;
    final indices = _doseIndices;
    final empty = cards.isEmpty;

    // Keep the async header and footer mounted. Putting them in the dose
    // delegate made its estimated extent depend on which cards were cached.
    return NotificationListener<ScrollEndNotification>(
      onNotification: (notification) {
        if (notification.depth == 0 &&
            (_pendingCareAlert != null || _periodicEscalationPending)) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            _flushCareAlert();
            if (_periodicEscalationPending) _checkPeriodicEscalation();
          });
        }
        return false;
      },
      child: ScrollConfiguration(
        behavior: ScrollConfiguration.of(context).copyWith(overscroll: false),
        child: CustomScrollView(
          key: const PageStorageKey('wasfa-today-scroll'),
          controller: _scrollControllers[0],
          primary: false,
          scrollCacheExtent: const ScrollCacheExtent.pixels(3000),
          slivers: [
            SliverToBoxAdapter(
              child: RepaintBoundary(
                key: const Key('home-header-paint'),
                child: _homeHeader(),
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 0),
              sliver: SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: header,
                ),
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              sliver: SliverList.builder(
                itemCount: cards.length,
                addRepaintBoundaries: true,
                addAutomaticKeepAlives: true,
                findChildIndexCallback: (key) =>
                    key is ValueKey<String> ? indices[key.value] : null,
                itemBuilder: (context, index) => cards[index],
              ),
            ),
            SliverPadding(
              padding: EdgeInsets.fromLTRB(
                20,
                0,
                20,
                104 + MediaQuery.paddingOf(context).bottom,
              ),
              sliver: SliverToBoxAdapter(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (empty) _todayEmptyState(widget.medicines.value.isEmpty),
                    RepaintBoundary(child: _missedDoseCard(compact: true)),
                    if (!empty && _phaseFourLoadFailed) _todayEmptyState(false),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _loadReminderData() async {
    try {
      final globalEnabled = await widget.reminderSettingsStorage
          .loadGlobalEnabled();
      final medicines = widget.medicines.value;
      final settings = await widget.reminderSettingsStorage.syncMedicines(
        medicines,
      );
      final records = await widget.doseAdherenceStore.load(
        today: widget.clock(),
      );
      if (!mounted) return;
      setState(() {
        _reminderSettings = Map.unmodifiable(settings);
        _doseRecords = records;
        _phaseFourLoadFailed = false;
        _reminderDataLoaded = true;
        _globalRemindersEnabled = globalEnabled;
        _updateDoseLists();
        _knownMedicineKeys = medicines
            .map((medicine) => medicine.persistenceKey)
            .toSet();
      });
      await _syncReminderSettings(force: true);
      unawaited(_checkEscalation());
      if (mounted && !identical(medicines, widget.medicines.value)) {
        await _syncReminderSettings();
      }
    } on Exception catch (error, stackTrace) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stackTrace,
          library: 'Wasfa reminder restore',
        ),
      );
      if (mounted) setState(() => _phaseFourLoadFailed = true);
    }
  }

  Future<void> _scheduleSync = Future.value();

  Future<void> _syncReminderSettings({bool force = false}) {
    final next = _scheduleSync.then((_) => _reconcileReminders(force: force));
    _scheduleSync = next.catchError((Object _) {});
    return next;
  }

  Future<void> _reconcileReminders({required bool force}) async {
    if (!mounted || !_accountActive) return;
    final medicines = widget.medicines.value;
    final previous = _reminderSettings;
    final settings = await widget.reminderSettingsStorage.syncMedicines(
      medicines,
    );
    if (!mounted) return;
    final currentKeys = settings.keys.toSet();
    final removed = _knownMedicineKeys.difference(currentKeys);
    final added = medicines.where((medicine) {
      final key = medicine.persistenceKey;
      final before = previous[key];
      final after = settings[key];
      if (after == null) return true;
      return !_knownMedicineKeys.contains(key) ||
          before?.enabled != after.enabled ||
          before?.courseStartDate != after.courseStartDate ||
          !listEquals(before?.times, after.times);
    }).toList();
    final changed = removed.isNotEmpty || added.isNotEmpty;
    if (!force && !changed) return;
    final languageCode = AppStrings.of(context).languageCode;
    if (changed) {
      setState(() {
        _reminderSettings = settings;
        _knownMedicineKeys = currentKeys;
        _updateDoseLists();
      });
    }
    await widget.reminderNotificationService.rescheduleAll(
      medicines: medicines,
      settings: settings,
      enabled: _globalRemindersEnabled,
      languageCode: languageCode,
    );
    if (changed) await _refreshEscalation();
  }

  void _startEscalationChecks() {
    _escalationTimer?.cancel();
    if (!_accountActive) return;
    if (widget.reminderSettingsStorage.store is AccountStore) {
      unawaited(_reloadDoseHistory());
    }
    _checkPeriodicEscalation();
    _escalationTimer = Timer.periodic(
      const Duration(minutes: 1),
      (_) => _checkPeriodicEscalation(),
    );
  }

  bool get _homeIsScrolling {
    final controller = _scrollControllers.first;
    return controller.hasClients &&
        controller.position.isScrollingNotifier.value;
  }

  void _checkPeriodicEscalation() {
    _periodicEscalationPending = _homeIsScrolling;
    if (!_periodicEscalationPending) unawaited(_checkEscalation());
  }

  Future<void> _checkEscalation() async {
    try {
      await _refreshEscalation();
    } on Exception catch (error) {
      debugPrint('Wasfa caregiver follow-up failed: ${error.runtimeType}');
    }
  }

  Future<void> _refreshEscalation() {
    // Serialize alarm updates when a schedule and the master switch change together.
    final refresh = _escalationUpdates.then((_) => _updateEscalationState());
    _escalationUpdates = refresh.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    return refresh;
  }

  Future<void> _updateEscalationState() async {
    if (!mounted || !_accountActive || !_reminderDataLoaded) return;
    final store = widget.reminderSettingsStorage.store;
    final configuration = await AutoEscalationSettings.load(store);
    if (!mounted || !_accountActive) return;
    final contacts = configuration.enabled && _globalRemindersEnabled
        ? await _familyContactsFuture
        : const <FamilyContact>[];
    if (!mounted || !_accountActive) return;

    final now = widget.clock();
    final records = configuration.enabled && _globalRemindersEnabled
        ? await widget.doseAdherenceStore.load(today: now)
        : _doseRecords;
    if (!mounted || !_accountActive) return;
    final service = AutoWhatsAppEscalationService(
      store: store,
      client: widget.escalationHttpClient,
    );
    try {
      final monitor = EscalationMonitor(
        service: service,
        notifications: widget.reminderNotificationService,
      );
      final receipts = await monitor.refresh(
        configuration: configuration,
        globalEnabled: _globalRemindersEnabled,
        medicines: widget.medicines.value,
        schedules: _reminderSettings,
        records: records,
        takenKeys: Set.of(_takenMedicineKeys),
        now: now,
        user: widget.authService.currentUser,
        contact: contacts.where((contact) => contact.isPrimary).firstOrNull,
        languageCode: AppStrings.of(context).languageCode,
      );
      if (!mounted || !_accountActive) return;
      final dose = DoseTracking.forDay(
        medicines: widget.medicines.value,
        settings: _reminderSettings,
        records: records,
        day: now,
        now: now,
        legacyTakenMedicineKeys: _takenMedicineKeys,
      ).where((item) => item.status == DoseStatus.overdue).firstOrNull;
      final receipt = dose == null ? null : receipts[dose.key];
      _pendingCareAlert = (dose: dose, receipt: receipt);
      _flushCareAlert();
    } finally {
      service.close();
    }
  }

  void _flushCareAlert() {
    if (_homeIsScrolling) return;
    final next = _pendingCareAlert;
    if (next == null) return;
    _pendingCareAlert = null;
    final previous = _careAlert.value;
    if (previous.dose?.key != next.dose?.key ||
        !identical(previous.dose?.medicine, next.dose?.medicine) ||
        previous.receipt != next.receipt) {
      _careAlert.value = next;
    }
  }

  Widget _todaySummaryButton() {
    final settings = WasfaSettingsScope.of(context);
    final strings = AppStrings.of(context);
    return ValueListenableBuilder<List<PrescriptionMedicine>>(
      valueListenable: widget.medicines,
      builder: (context, medicines, _) {
        if (medicines.isEmpty) return const SizedBox.shrink();
        return Align(
          alignment: AlignmentDirectional.centerStart,
          child: VoiceReadButton.lazy(
            service: widget.voiceAssistantService,
            compact: true,
            cardId: 'today:summary',
            buildText: () => medicines
                .map(
                  (medicine) => medicineVoiceText(
                    medicine,
                    languageCode: strings.languageCode,
                    unknownPurpose: strings.text('purpose.unknown'),
                  ),
                )
                .join('\n'),
            languageCode: settings.locale.languageCode,
            slowerForLargeText: settings.textSize != WasfaTextSize.balanced,
          ),
        );
      },
    );
  }

  List<TodayDoseItem> _todayItems({
    required List<PrescriptionMedicine> medicines,
    required DateTime now,
  }) => DoseTracking.forDay(
    medicines: medicines,
    settings: _reminderSettings,
    records: _doseRecords,
    day: now,
    now: now,
    legacyTakenMedicineKeys: _takenMedicineKeys,
  );

  void _updateDoseLists() {
    final now = widget.clock();
    final medicines = widget.medicines.value;
    _todayDoses = _todayItems(medicines: medicines, now: now);
    final pending = {
      for (final item in _todayDoses)
        if (item.status != DoseStatus.taken) item.medicine.persistenceKey,
    };
    _takenFromHistory = {
      for (final item in _todayDoses)
        if (item.status == DoseStatus.taken &&
            !pending.contains(item.medicine.persistenceKey))
          item.medicine.persistenceKey,
    };
    _adherence = WeeklyAdherence.calculate(
      medicines: medicines,
      settings: _reminderSettings,
      records: _doseRecords,
      today: now,
    );
    final day = DateTime(now.year, now.month, now.day);
    if (_adherenceDays.lastOrNull != day) {
      _adherenceDays = List.generate(
        7,
        (index) => DateTime(day.year, day.month, day.day - 6 + index),
      );
    }
    _applyDoseFilter();
  }

  void _applyDoseFilter() {
    final filteredDoses = _todayDoses
        .where(
          (item) => switch (_doseFilter) {
            _DoseFilter.all => true,
            _DoseFilter.upcoming => item.status == DoseStatus.upcoming,
            _DoseFilter.overdue => item.status == DoseStatus.overdue,
            _DoseFilter.taken => item.status == DoseStatus.taken,
            _DoseFilter.review => _needsReview(item.medicine),
          },
        )
        .toList(growable: false);
    final previousCards = _doseCards;
    final previousIndices = _doseIndices;
    _doseCards = filteredDoses
        .map((item) {
          final previous = previousIndices[item.key];
          if (previous != null) {
            final card = previousCards[previous];
            final old = card.item;
            if (identical(old.medicine, item.medicine) &&
                old.time == item.time &&
                old.status == item.status &&
                old.takenAt == item.takenAt) {
              return card;
            }
          }
          return _DoseItemCard(
            voice: widget.voiceAssistantService,
            key: ValueKey(item.key),
            item: item,
            onToggleTaken: () => _toggleDose(item),
            onSkip: () => _toggleDose(item, skip: true),
            onEdit: () => _openReminderEditor(item.medicine),
            onDetails: () => showMedicineDetailsSheet(
              context,
              medicine: item.medicine,
              times:
                  (_reminderSettings[item.medicine.persistenceKey] ??
                          MedicationReminderSettings.defaultsFor(item.medicine))
                      .times,
              loadGrounding: widget.loadDrugGrounding,
            ),
          );
        })
        .toList(growable: false);
    _doseIndices = {
      for (var index = 0; index < filteredDoses.length; index++)
        filteredDoses[index].key: index,
    };
  }

  void _updateMedicineSearch() {
    final query = _searchQuery.toLowerCase();
    _matchingMedicines = widget.medicines.value
        .where(
          (medicine) =>
              medicine.brandName.toLowerCase().contains(query) ||
              medicine.activeIngredientGuess.toLowerCase().contains(query),
        )
        .toList(growable: false);
  }

  Widget _todayEmptyState(bool noMedicines) {
    final strings = AppStrings.of(context);
    if (_phaseFourLoadFailed) {
      return Card(
        child: ListTile(
          title: Text(strings.text('reminder.restoreError')),
          trailing: TextButton(
            onPressed: () => unawaited(_loadReminderData()),
            child: Text(strings.text('common.retry')),
          ),
        ),
      );
    }
    return _EmptyCard(
      icon: noMedicines
          ? Icons.medication_outlined
          : Icons.check_circle_outline_rounded,
      title: strings.text(noMedicines ? 'home.emptyTitle' : 'reminder.noDoses'),
      description: strings.text(noMedicines ? 'home.emptyBody' : 'home.notice'),
    );
  }

  Future<void> _toggleDose(TodayDoseItem item, {bool skip = false}) async {
    final settled =
        item.status == DoseStatus.taken || item.status == DoseStatus.skipped;
    final wasLegacyTaken = _takenMedicineKeys.contains(
      item.medicine.persistenceKey,
    );
    final previousItems = wasLegacyTaken
        ? _todayItems(medicines: [item.medicine], now: widget.clock())
        : const <TodayDoseItem>[];
    _takenMedicineKeys.remove(item.medicine.persistenceKey);
    if (wasLegacyTaken) {
      for (final dose in previousItems) {
        if (dose.key != item.key) {
          await widget.doseAdherenceStore.markTaken(dose.key, at: dose.time);
        }
      }
    }
    if (settled) {
      await widget.doseAdherenceStore.undo(item.key, today: widget.clock());
    } else if (skip) {
      await widget.doseAdherenceStore.markSkipped(item.key, at: widget.clock());
    } else {
      await widget.doseAdherenceStore.markTaken(item.key, at: widget.clock());
    }
    final records = await widget.doseAdherenceStore.load(today: widget.clock());
    if (!mounted) return;
    _doseRecords = records;

    final medicineItems = _todayItems(
      medicines: [item.medicine],
      now: widget.clock(),
    );
    if (medicineItems.every((dose) => dose.status == DoseStatus.taken)) {
      _takenMedicineKeys.add(item.medicine.persistenceKey);
    } else {
      _takenMedicineKeys.remove(item.medicine.persistenceKey);
    }
    setState(_updateDoseLists);
    _publishTakenKeys();
    unawaited(_checkEscalation());
  }

  String _weekdayLabel(DateTime date, bool isArabic) {
    const english = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];
    const arabic = ['ن', 'ث', 'ر', 'خ', 'ج', 'س', 'ح'];
    final index = date.weekday - 1;
    return isArabic ? arabic[index] : english[index];
  }

  Widget _missedDoseCard({required bool compact}) {
    return ValueListenableBuilder(
      valueListenable: _careAlert,
      builder: (context, alert, _) {
        final item = alert.dose;
        if (item == null) return const SizedBox.shrink();
        return FutureBuilder<List<FamilyContact>>(
          future: _familyContactsFuture,
          builder: (context, snapshot) {
            final contact = snapshot.data
                ?.where((entry) => entry.isPrimary)
                .firstOrNull;
            if (contact == null) return const SizedBox.shrink();
            return CaregiverMissedDoseCard(
              item: item,
              contact: contact,
              compact: compact,
              escalationStatus: alert.receipt?.label(
                AppStrings.of(context).isArabic,
              ),
              onEdit: () => _openReminderEditor(item.medicine),
              onWhatsApp: () => _sendMissedDose(contact, item),
              onCall: () => _callFamilyMember(contact),
            );
          },
        );
      },
    );
  }

  Future<void> _sendMissedDose(
    FamilyContact contact,
    TodayDoseItem item,
  ) async {
    final strings = AppStrings.of(context);
    final message = FamilyShareService.missedDoseMessage(
      patientName: _displayName(strings),
      medicineName: strings.medicineValue(
        item.medicine.brandName,
        keepName: true,
      ),
      scheduledAt: item.time,
      languageCode: strings.languageCode,
    );
    try {
      await widget.familyShareService.sendMissedDose(
        contact: contact,
        message: message,
      );
    } on Exception catch (error, stackTrace) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stackTrace,
          library: 'Wasfa missed-dose family message',
        ),
      );
      if (mounted) {
        showWasfaMessage(context, Text(strings.text('family.shareError')));
      }
    }
  }

  Future<void> _callFamilyMember(FamilyContact contact) async {
    try {
      await widget.familyShareService.call(contact);
    } on Exception catch (error, stackTrace) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stackTrace,
          library: 'Wasfa family phone call',
        ),
      );
      if (mounted) {
        showWasfaMessage(
          context,
          Text(AppStrings.of(context).text('family.shareError')),
        );
      }
    }
  }

  Widget _homeHeader() {
    final strings = AppStrings.of(context);
    final theme = Theme.of(context);
    final p = WasfaPalette.of(context);
    final settings = WasfaSettingsScope.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const WasfaBrandMark(size: 92),
              const Spacer(),
              _HeaderAction(
                tooltip: strings.text('common.language'),
                label: strings.isArabic ? 'EN' : 'AR',
                onTap: settings.toggleLocale,
              ),
              const SizedBox(width: 8),
              _HeaderAction(
                tooltip: strings.text('common.theme'),
                icon: theme.brightness == Brightness.dark
                    ? Icons.light_mode_outlined
                    : Icons.dark_mode_outlined,
                onTap: settings.toggleTheme,
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Text(
                strings.isArabic ? 'أهلاً، ' : 'Hi, ',
                style: theme.textTheme.bodyMedium?.copyWith(color: p.inkMuted),
              ),
              Expanded(
                child: Text(
                  _displayName(strings),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleMedium?.copyWith(
                    color: p.inkPrimary,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _heroCard() {
    final strings = AppStrings.of(context);
    final p = WasfaPalette.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: BoxDecoration(
        color: p.accentLime,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        runSpacing: 8,
        children: [
          Text(
            strings.text('home.heroTitle'),
            style: Theme.of(context).textTheme.titleMedium
                ?.copyWith(color: p.inkBlack),
          ),
          FilledButton(
            onPressed: widget.onCameraScan,
            style: FilledButton.styleFrom(
              backgroundColor: p.inkBlack,
              foregroundColor: p.white,
              minimumSize: const Size(0, 44),
              padding: const EdgeInsets.symmetric(horizontal: 16),
              shape: const StadiumBorder(),
            ),
            child: Text(strings.text('home.heroAction')),
          ),
        ],
      ),
    );
  }

  Widget _quickServices() {
    final strings = AppStrings.of(context);
    final palette = WasfaPalette.of(context);
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        spacing: 8,
        children: [
          for (final (key, icon, action) in [
            (
              'home.galleryService',
              Icons.photo_library_outlined,
              widget.onGalleryScan,
            ),
            (
              'home.manualService',
              Icons.edit_note_outlined,
              _addManualMedicine,
            ),
            (
              'home.exampleService',
              Icons.description_outlined,
              widget.onTryExample,
            ),
            ('tab.adherence', Icons.insights_rounded, () => _openTab(2)),
            ('home.familyTile', Icons.people_outline, () => _openTab(3)),
          ])
            TextButton(
              style: TextButton.styleFrom(
                backgroundColor: palette.surfaceSoft,
                foregroundColor: palette.inkPrimary,
                shape: const StadiumBorder(),
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 10,
                ),
                minimumSize: const Size(0, 42),
              ),
              onPressed: action,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(icon, size: 18),
                  const SizedBox(width: 6),
                  Text(
                    strings.text(key),
                    maxLines: 1,
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      color: palette.inkPrimary,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _doseFilters() {
    final strings = AppStrings.of(context);
    final choices = [
      (_DoseFilter.all, strings.text('home.filterAll')),
      (_DoseFilter.upcoming, strings.text('home.filterUpcoming')),
      (_DoseFilter.overdue, strings.text('reminder.statusOverdue')),
      (_DoseFilter.taken, strings.text('home.filterTaken')),
      (_DoseFilter.review, strings.text('home.filterReview')),
    ];
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        spacing: 8,
        children: [
          for (final (filter, label) in choices)
            WasfaFilterChip(
              label: Text(label),
              selected: _doseFilter == filter,
              onSelected: (_) => setState(() {
                _doseFilter = filter;
                _applyDoseFilter();
              }),
            ),
        ],
      ),
    );
  }

  Widget _medicinesTab() {
    final strings = AppStrings.of(context);
    final theme = Theme.of(context);
    final medicines = widget.medicines.value;
    final matching = _matchingMedicines
        .where(
          (medicine) => switch (_medicineFilter) {
            _DoseFilter.all => true,
            _DoseFilter.overdue => _todayDoses.any(
              (dose) =>
                  dose.status == DoseStatus.overdue &&
                  identical(dose.medicine, medicine),
            ),
            _DoseFilter.review => _needsReview(medicine),
            _DoseFilter.taken =>
              _takenMedicineKeys.contains(medicine.persistenceKey) ||
                  _takenFromHistory.contains(medicine.persistenceKey),
            _DoseFilter.upcoming =>
              !_takenMedicineKeys.contains(medicine.persistenceKey) &&
                  !_takenFromHistory.contains(medicine.persistenceKey),
          },
        )
        .toList(growable: false);
    final header = <Widget>[
      Text(
        strings.text('medicines.title'),
        style: theme.textTheme.headlineLarge,
      ),
      const SizedBox(height: 18),
      DrugSafetyAlertsPanel(alerts: _safetyAlertsFuture),
      const SizedBox(height: 12),
      TextField(
        controller: _searchController,
        onChanged: (value) => setState(() {
          _searchQuery = value.trim();
          _updateMedicineSearch();
        }),
        decoration: InputDecoration(
          hintText: strings.text('medicines.search'),
          prefixIcon: const Icon(Icons.search_rounded),
          suffixIcon: _searchQuery.isEmpty
              ? null
              : IconButton(
                  tooltip: strings.text('common.cancel'),
                  onPressed: () {
                    _searchController.clear();
                    setState(() {
                      _searchQuery = '';
                      _updateMedicineSearch();
                    });
                  },
                  icon: const Icon(Icons.close_rounded),
                ),
        ),
      ),
      const SizedBox(height: 12),
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (final (filter, key) in [
              (_DoseFilter.all, 'home.filterAll'),
              (_DoseFilter.upcoming, 'home.filterUpcoming'),
              (_DoseFilter.taken, 'home.filterTaken'),
              (_DoseFilter.review, 'home.filterReview'),
            ])
              Padding(
                padding: const EdgeInsetsDirectional.only(end: 8),
                child: WasfaFilterChip(
                  label: Text(strings.text(key)),
                  selected: _medicineFilter == filter,
                  onSelected: (_) => setState(() => _medicineFilter = filter),
                ),
              ),
          ],
        ),
      ),
      const SizedBox(height: 16),
    ];
    final occurrences = <String, int>{};
    Widget medicineCard(int index) {
      final medicine = matching[index];
      final key = medicine.persistenceKey;
      final occurrence = occurrences.update(
        key,
        (value) => value + 1,
        ifAbsent: () => 0,
      );
      return RepaintBoundary(
        key: ValueKey((key, occurrence)),
        child: Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: MedicineCatalogueSummary(
            medicine: medicine,
            loadGrounding: _catalogueOpened ? widget.loadDrugGrounding : null,
            builder: (context, details) => _TodayMedicineCard(
              details: details,
              medicine: medicine,
              taken:
                  _takenMedicineKeys.contains(key) ||
                  _takenFromHistory.contains(key),
              needsReview: _needsReview(medicine),
              showActions: true,
              cardId: 'medicines:$key:$index',
              voiceAssistantService: widget.voiceAssistantService,
              onToggleTaken: () => _toggleTaken(medicine),
              onEdit: () => _editMedicine(medicine),
              onDelete: () => _deleteMedicine(medicine),
              reminderSettings:
                  _reminderSettings[key] ??
                  MedicationReminderSettings.defaultsFor(medicine),
              onEditReminders: () => _openReminderEditor(medicine),
              onDetails: () => showMedicineDetailsSheet(
                context,
                medicine: medicine,
                times:
                    (_reminderSettings[key] ??
                            MedicationReminderSettings.defaultsFor(medicine))
                        .times,
                loadGrounding: widget.loadDrugGrounding,
              ),
            ),
          ),
        ),
      );
    }

    return CustomScrollView(
      key: const PageStorageKey('wasfa-medicines-scroll'),
      controller: _scrollControllers[1],
      primary: false,
      slivers: [
        SliverPadding(
          padding: EdgeInsets.fromLTRB(
            20,
            20,
            20,
            104 + MediaQuery.paddingOf(context).bottom,
          ),
          sliver: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ...header,
                if (matching.isEmpty)
                  _EmptyCard(
                    icon: Icons.medication_outlined,
                    title: strings.text('medicines.empty'),
                    description: strings.text(
                      medicines.isEmpty ? 'home.emptyBody' : 'medicines.search',
                    ),
                  ),
                for (var index = 0; index < matching.length; index++)
                  medicineCard(index),
              ],
            ),
          ),
        ),
      ],
    );
  }

  Widget _familyTab() {
    final strings = AppStrings.of(context);
    final theme = Theme.of(context);
    final semantic = theme.extension<WasfaSemanticColors>()!;
    final header = <Widget>[
      Text(strings.text('family.title'), style: theme.textTheme.headlineLarge),
      const SizedBox(height: 8),
      Text(
        strings.text('family.description'),
        style: theme.textTheme.bodyLarge,
      ),
      const SizedBox(height: 18),
      Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: semantic.serviceAmber,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: theme.colorScheme.outlineVariant),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              Icons.chat_bubble_outline_rounded,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                strings.text('family.whatsappReady'),
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurface,
                ),
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: 12),
      _emergencyMedicationCard(),
      const SizedBox(height: 16),
      OutlinedButton.icon(
        onPressed: _addFamilyMember,
        icon: const Icon(Icons.person_add_alt_1_rounded),
        label: Text(strings.text('family.add')),
      ),
      const SizedBox(height: 12),
    ];
    return CustomScrollView(
      key: const PageStorageKey('wasfa-family-scroll'),
      controller: _scrollControllers[3],
      primary: false,
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
          sliver: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: header,
            ),
          ),
        ),
        SliverPadding(
          padding: EdgeInsets.fromLTRB(
            20,
            0,
            20,
            104 + MediaQuery.paddingOf(context).bottom,
          ),
          sliver: _familyContactsList(),
        ),
      ],
    );
  }

  Future<void> _saveEscalationSettings() async {
    final store = widget.reminderSettingsStorage.store;
    try {
      if (store is SharedPreferencesLocalKeyValueStore ||
          (store is AccountStore && store.usesDeviceStorage)) {
        await registerBackgroundEscalation();
      }
    } finally {
      await _refreshEscalation();
    }
  }

  Future<EscalationReceipt?> _simulateEscalation(
    AutoEscalationSettings configuration,
    FamilyContact contact,
  ) async {
    final user = widget.authService.currentUser;
    if (user == null || !_globalRemindersEnabled || !_accountActive) {
      return null;
    }
    final now = widget.clock();
    final schedules = await widget.reminderSettingsStorage.load();
    final records = await widget.doseAdherenceStore.load(today: now);
    if (!mounted ||
        !_accountActive ||
        widget.authService.currentUser?.uid != user.uid) {
      return null;
    }
    final service = AutoWhatsAppEscalationService(
      store: widget.reminderSettingsStorage.store,
      client: widget.escalationHttpClient,
    );
    try {
      return await EscalationMonitor(
        service: service,
        notifications: widget.reminderNotificationService,
      ).simulate(
        configuration: configuration,
        contact: contact,
        user: user,
        languageCode: AppStrings.of(context).languageCode,
        now: now,
        medicines: widget.medicines.value,
        schedules: schedules,
        records: records,
        takenKeys: Set.of(_takenMedicineKeys),
      );
    } finally {
      service.close();
    }
  }

  Widget _familyContactsList() {
    final strings = AppStrings.of(context);
    final theme = Theme.of(context);
    Widget escalationCard({
      FamilyContact? contact,
      Widget? header,
      Widget? manualAction,
    }) => EscalationSettingsCard(
      store: widget.reminderSettingsStorage.store,
      contact: contact,
      globalEnabled: _globalRemindersEnabled,
      onSaved: _saveEscalationSettings,
      simulate: _simulateEscalation,
      header: header,
      manualAction: manualAction,
    );
    return FutureBuilder<List<FamilyContact>>(
      future: _familyContactsFuture,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting &&
            !snapshot.hasData) {
          return const SliverToBoxAdapter(
            child: Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: CircularProgressIndicator(),
              ),
            ),
          );
        }
        if (snapshot.hasError) {
          return SliverToBoxAdapter(
            child: Column(
              children: [
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      children: [
                        Text(
                          strings.text('family.loadError'),
                          style: theme.textTheme.bodyLarge,
                        ),
                        TextButton(
                          onPressed: () => setState(() {
                            _familyContactsFuture = widget.familyContactsStorage
                                .load();
                          }),
                          child: Text(strings.text('common.retry')),
                        ),
                      ],
                    ),
                  ),
                ),
                escalationCard(),
              ],
            ),
          );
        }

        final contacts = snapshot.data ?? const <FamilyContact>[];
        final primary = contacts
            .where((contact) => contact.isPrimary)
            .firstOrNull;
        Widget contactCard(FamilyContact contact, int index) {
          final header = ListTile(
            contentPadding: EdgeInsets.zero,
            leading: CircleAvatar(
              backgroundColor: theme.colorScheme.primaryContainer,
              child: Icon(
                Icons.person_outline_rounded,
                color: theme.colorScheme.primary,
              ),
            ),
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(contact.name, style: theme.textTheme.titleLarge),
                if (contact.isPrimary)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      strings.text('family.primary'),
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.primary,
                      ),
                    ),
                  ),
              ],
            ),
            subtitle: Text(
              [
                if (contact.relationship.isNotEmpty)
                  strings.relationship(contact.relationship),
                contact.phone,
              ].join(' · '),
            ),
            trailing: PopupMenuButton<String>(
              tooltip: strings.text('family.edit'),
              onSelected: (choice) {
                if (choice == 'edit') {
                  _editFamilyMember(contact);
                } else if (choice == 'remove') {
                  _removeFamilyMember(contact);
                } else if (choice == 'primary') {
                  _setPrimaryContact(contact);
                }
              },
              itemBuilder: (context) => [
                PopupMenuItem(
                  value: 'edit',
                  child: Text(strings.text('family.edit')),
                ),
                PopupMenuItem(
                  value: 'primary',
                  child: Text(strings.text('family.makePrimary')),
                ),
                PopupMenuItem(
                  value: 'remove',
                  child: Text(strings.text('family.remove')),
                ),
              ],
            ),
          );
          final manual = OutlinedButton.icon(
            onPressed: () => _sendMedicationSummary(contact),
            icon: const Icon(Icons.share_outlined),
            label: Text(strings.text('family.sendSummary')),
          );
          return RepaintBoundary(
            key: ValueKey((contact.phone, index)),
            child: Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: identical(contact, primary)
                  ? escalationCard(
                      contact: contact,
                      header: header,
                      manualAction: manual,
                    )
                  : Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [header, manual],
                        ),
                      ),
                    ),
            ),
          );
        }

        return SliverToBoxAdapter(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (contacts.isEmpty)
                _EmptyCard(
                  icon: Icons.group_outlined,
                  title: strings.text('family.empty'),
                  description: strings.text('family.description'),
                ),
              for (final (index, contact) in contacts.indexed)
                contactCard(contact, index),
              if (primary == null) escalationCard(),
            ],
          ),
        );
      },
    );
  }

  Widget _emergencyMedicationCard() {
    final strings = AppStrings.of(context);
    final theme = Theme.of(context);
    return FutureBuilder<CareProfile>(
      future: _careProfileFuture,
      builder: (context, profileSnapshot) =>
          ValueListenableBuilder<List<PrescriptionMedicine>>(
            valueListenable: widget.medicines,
            builder: (context, medicines, _) {
              final profile = profileSnapshot.data ?? const CareProfile();
              return Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.medical_information_outlined,
                            color: theme.colorScheme.primary,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              strings.text('family.emergencyCard'),
                              style: theme.textTheme.titleMedium,
                            ),
                          ),
                          IconButton(
                            tooltip: strings.text('family.editHealth'),
                            onPressed: _editCareProfile,
                            icon: const Icon(Icons.edit_outlined),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        medicines.isEmpty
                            ? strings.text('family.noCurrentMedicines')
                            : medicines
                                  .map(
                                    (medicine) =>
                                        '• ${strings.medicineValue(medicine.brandName, keepName: true)} — ${strings.medicineValue(medicine.dosage)}',
                                  )
                                  .join('\n'),
                        style: theme.textTheme.bodyMedium,
                      ),
                      if (profile.allergies.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        Text(
                          '${strings.text('family.allergies')}: '
                          '${profile.allergies}',
                        ),
                      ],
                      if (profile.chronicConditions.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          '${strings.text('family.conditions')}: '
                          '${profile.chronicConditions}',
                        ),
                      ],
                      if (profile.emergencyPhone.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          '${strings.text('family.emergencyNumber')}: '
                          '${profile.emergencyPhone}',
                        ),
                      ],
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        onPressed: () =>
                            _shareEmergencyCard(profile, medicines),
                        icon: const Icon(Icons.ios_share_outlined),
                        label: Text(strings.text('family.shareCareCard')),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
    );
  }

  Future<void> _sendMedicationSummary(FamilyContact contact) async {
    final strings = AppStrings.of(context);
    try {
      final alerts = await _safetyAlertsFuture;
      final now = widget.clock();
      final daily = _todayItems(medicines: widget.medicines.value, now: now);
      final dailyAdherence = daily.isEmpty
          ? 0.0
          : daily.where((dose) => dose.status == DoseStatus.taken).length /
                daily.length;
      final weekly = WeeklyAdherence.calculate(
        medicines: widget.medicines.value,
        settings: _reminderSettings,
        records: _doseRecords,
        today: now,
      );
      final message = FamilyShareService.medicationSummary(
        patientName: _displayName(strings),
        medicines: widget.medicines.value,
        dailyAdherence: dailyAdherence,
        weeklyAdherence: weekly.ratio,
        activeInteractionAlerts: alerts
            .map((alert) => alert.titleFor(strings.languageCode))
            .toList(),
        languageCode: strings.languageCode,
        scheduleByMedicine: {
          for (final medicine in widget.medicines.value)
            medicine.persistenceKey:
                (_reminderSettings[medicine.persistenceKey] ??
                        MedicationReminderSettings.defaultsFor(medicine))
                    .times,
        },
      );
      await widget.familyShareService.sendSummary(
        contact: contact,
        message: message,
      );
    } on Exception catch (error, stackTrace) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stackTrace,
          library: 'Wasfa medication summary share',
        ),
      );
      if (mounted) {
        showWasfaMessage(context, Text(strings.text('family.shareError')));
      }
    }
  }

  Future<void> _shareEmergencyCard(
    CareProfile profile,
    List<PrescriptionMedicine> medicines,
  ) async {
    final strings = AppStrings.of(context);
    try {
      final alerts = await _safetyAlertsFuture;
      final weekly = WeeklyAdherence.calculate(
        medicines: medicines,
        settings: _reminderSettings,
        records: _doseRecords,
        today: DateTime.now(),
      );
      final message = FamilyShareService.careCardSummary(
        patientName: _displayName(strings),
        profile: profile,
        medicines: medicines,
        weeklyAdherence: weekly.ratio,
        languageCode: strings.languageCode,
        scheduleByMedicine: {
          for (final medicine in medicines)
            medicine.persistenceKey:
                (_reminderSettings[medicine.persistenceKey] ??
                        MedicationReminderSettings.defaultsFor(medicine))
                    .times,
        },
      );
      final completeMessage = alerts.isEmpty
          ? message
          : '$message\n\n${strings.text('safety.title')}:\n'
                '${alerts.map((alert) => '• ${alert.titleFor(strings.languageCode)}').join('\n')}';
      await widget.familyShareService.shareText(completeMessage);
    } on Exception catch (error, stackTrace) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stackTrace,
          library: 'Wasfa quick care card share',
        ),
      );
      if (mounted) {
        showWasfaMessage(context, Text(strings.text('family.shareError')));
      }
    }
  }

  Future<void> _editCareProfile() async {
    final initial = await widget.careProfileStorage.load();
    if (!mounted) return;
    final updated = await showDialog<CareProfile>(
      context: context,
      builder: (context) => _CareProfileDialog(initial: initial),
    );
    if (updated == null) return;
    await widget.careProfileStorage.save(updated);
    if (!mounted) return;
    setState(() {
      _careProfileFuture = Future.value(updated);
    });
  }

  String _displayName(AppStrings strings) {
    final user = widget.authService.currentUser;
    return strings.displayName(
      user?.displayName,
      isGuest: user?.isGuest ?? true,
    );
  }

  Future<void> _changeGlobalReminders(bool enabled) async {
    if (_changingReminders) return;
    final strings = AppStrings.of(context);
    setState(() => _changingReminders = true);
    try {
      await widget.reminderSettingsStorage.saveGlobalEnabled(enabled);
      if (!mounted) return;
      setState(() => _globalRemindersEnabled = enabled);
      final permitted = await widget.reminderNotificationService.rescheduleAll(
        medicines: widget.medicines.value,
        settings: _reminderSettings,
        enabled: enabled,
        languageCode: strings.languageCode,
      );
      await _refreshEscalation();
      if (!permitted && mounted) {
        showWasfaMessage(
          context,
          Text(strings.text('reminder.permissionError')),
        );
      }
    } on Exception {
      if (mounted) {
        showWasfaMessage(
          context,
          Text(strings.text('account.reminderSaveError')),
        );
      }
    } finally {
      if (mounted) setState(() => _changingReminders = false);
    }
  }

  Future<void> _manageSchedules() async {
    final medicine = await showModalBottomSheet<PrescriptionMedicine>(
      context: context,
      showDragHandle: true,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (context) {
        final strings = AppStrings.of(context);
        return SizedBox(
          height: MediaQuery.sizeOf(context).height * 0.55,
          child: ListView(
            primary: false,
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
            children: [
              Text(
                strings.text('account.manageSchedules'),
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 12),
              if (widget.medicines.value.isEmpty)
                Text(strings.text('medicines.empty')),
              for (final med in widget.medicines.value)
                ListTile(
                  title: Text(
                    strings.medicineValue(med.brandName, keepName: true),
                  ),
                  subtitle: Text(
                    ClockDisplay.schedule(
                      (_reminderSettings[med.persistenceKey] ??
                              MedicationReminderSettings.defaultsFor(med))
                          .times,
                      isArabic: strings.isArabic,
                    ),
                  ),
                  trailing: const Icon(Icons.edit_outlined),
                  onTap: () => Navigator.pop(context, med),
                ),
            ],
          ),
        );
      },
    );
    if (medicine != null && mounted) await _openReminderEditor(medicine);
  }

  Widget _accountTab() {
    final strings = AppStrings.of(context);
    final theme = Theme.of(context);
    final user = widget.authService.currentUser;
    final guest = user?.isGuest ?? true;
    final clear = widget.onClearLocalData;
    final rows = <Widget>[
      Text(strings.text('account.title'), style: theme.textTheme.headlineLarge),
      const SizedBox(height: 16),
      Card(
        color: WasfaPalette.of(context).dark
            ? WasfaPalette.of(context).surfaceSoft
            : theme.colorScheme.primary,
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          key: const Key('edit-account-profile'),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 8,
          ),
          leading: CircleAvatar(
            backgroundColor: WasfaPalette.of(context).surfaceSoft,
            child: Text(
              _displayName(strings).characters.first,
              style: theme.textTheme.titleLarge?.copyWith(
                color: WasfaPalette.of(context).inkPrimary,
              ),
            ),
          ),
          title: Text(
            _displayName(strings),
            style: theme.textTheme.titleLarge?.copyWith(
              color: (theme.brightness == Brightness.dark
                  ? theme.colorScheme.onSurface
                  : theme.colorScheme.onPrimary),
            ),
          ),
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                guest
                    ? strings.text('account.guestMode')
                    : user?.email ?? strings.text('account.editProfile'),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: (theme.brightness == Brightness.dark
                      ? theme.colorScheme.onSurface
                      : theme.colorScheme.onPrimary),
                ),
              ),
              const SizedBox(height: 8),
              _SyncBadge(
                cloud:
                    !guest &&
                    widget.authService.usesCloudAuth &&
                    user?.uid != null,
                refreshed: (widget.synced?.value ?? 0) > 0,
              ),
            ],
          ),
          trailing: Icon(
            Icons.edit_outlined,
            color: (theme.brightness == Brightness.dark
                ? theme.colorScheme.onSurface
                : theme.colorScheme.onPrimary),
          ),
          onTap: _openAccountInformation,
        ),
      ),
      const SizedBox(height: 12),
      Card(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SwitchListTile(
              key: const Key('global-reminders'),
              title: Text(
                strings.text('reminder.sectionTitle'),
                style: theme.textTheme.titleMedium,
              ),
              value: _globalRemindersEnabled,
              onChanged: _reminderDataLoaded && !_changingReminders
                  ? _changeGlobalReminders
                  : null,
            ),
            const Divider(),
            _AccountMenuRow(
              title: strings.text('account.manageSchedules'),
              icon: Icons.schedule_outlined,
              onTap: _manageSchedules,
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: OutlinedButton.icon(
                onPressed: _testNotificationNow,
                icon: const Icon(Icons.notifications_active_outlined),
                label: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    strings.text('reminder.testNow'),
                    maxLines: 1,
                    softWrap: false,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: 12),
      Card(
        child: Column(
          children: [
            _AccountMenuRow(
              title: strings.text('common.language'),
              icon: Icons.language_rounded,
              value: strings.isArabic ? 'العربية' : 'English',
              onTap: WasfaSettingsScope.of(context).toggleLocale,
            ),
            const Divider(),
            _AccountMenuRow(
              title: strings.text('account.display'),
              icon: Icons.contrast_rounded,
              value: strings.text(
                theme.brightness == Brightness.dark
                    ? 'common.dark'
                    : 'common.light',
              ),
              onTap: () => Navigator.of(context).pushNamed('/settings'),
            ),
          ],
        ),
      ),
      const SizedBox(height: 20),
      Text(
        strings.text('account.dataSafety'),
        style: theme.textTheme.titleMedium,
      ),
      const SizedBox(height: 8),
      Card(
        child: Column(
          children: [
            _AccountMenuRow(
              title: strings.text('account.disclaimer'),
              icon: Icons.health_and_safety_outlined,
              onTap: _showMedicalDisclaimer,
            ),
            if (clear != null)
              _AccountMenuRow(
                title: strings.text('common.clearLocalData'),
                icon: Icons.delete_sweep_outlined,
                onTap: () => confirmClearLocalData(context, clear),
              ),
          ],
        ),
      ),
      const SizedBox(height: 16),
      Card(
        child: _AccountMenuRow(
          title: strings.text(guest ? 'account.signIn' : 'account.logout'),
          icon: guest ? Icons.login_rounded : Icons.logout_rounded,
          destructive: !guest,
          onTap: guest
              ? () => Navigator.of(context).pushNamed('/auth')
              : _signOut,
        ),
      ),
    ];
    return CustomScrollView(
      key: const PageStorageKey<String>('account-scroll'),
      controller: _scrollControllers[4],
      primary: false,
      slivers: [
        SliverPadding(
          padding: EdgeInsets.fromLTRB(
            20,
            20,
            20,
            104 + MediaQuery.viewPaddingOf(context).bottom,
          ),
          sliver: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final (index, row) in rows.indexed)
                  RepaintBoundary(key: ValueKey(index), child: row),
              ],
            ),
          ),
        ),
      ],
    );
  }

  bool _needsReview(PrescriptionMedicine medicine) =>
      medicine.confidence != 'high' || medicine.uncertainFields.isNotEmpty;

  Future<void> _addManualMedicine() async {
    final medicine = await showDialog<PrescriptionMedicine>(
      context: context,
      builder: (context) => const MedicineEditDialog(),
    );
    if (medicine == null || !mounted) return;
    var enriched = medicine;
    final loadKnowledge = widget.loadDrugKnowledge;
    if (loadKnowledge != null) {
      enriched = (await loadKnowledge()).enrichMedicine(medicine);
    }
    if (!mounted) return;

    final updatedMedicines = [...widget.medicines.value, enriched];
    _replaceMedicines(updatedMedicines);
    unawaited(_groundMedicineInBackground(enriched));

    try {
      final service = await widget.loadDrugInteractions();
      final alerts = service.analyze(medicines: updatedMedicines);
      if (!mounted) return;
      setState(() {
        _safetyAlertsFuture = Future.value(alerts);
      });
      final newAlerts = alerts
          .where(
            (alert) =>
                normalizeMedicineName(alert.medicineA) ==
                    normalizeMedicineName(enriched.brandName) ||
                normalizeMedicineName(alert.medicineB) ==
                    normalizeMedicineName(enriched.brandName),
          )
          .toList(growable: false);
      if (newAlerts.isNotEmpty) {
        await showDrugSafetyAlertDetails(context, newAlerts);
      }
    } on Exception catch (error, stackTrace) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stackTrace,
          library: 'Wasfa manual medicine safety check',
        ),
      );
      if (mounted) {
        showWasfaMessage(
          context,
          Text(AppStrings.of(context).text('safety.error')),
        );
      }
    }
  }

  Future<void> _groundMedicineInBackground(
    PrescriptionMedicine medicine,
  ) async {
    final loadGrounding = widget.loadDrugGrounding;
    if (loadGrounding == null) return;
    try {
      final grounding = await loadGrounding();
      final result = await grounding.ground(
        medicine.groundingBrand,
        activeIngredientGuess: medicine.groundingIngredient,
        form: medicine.dosageForm,
      );
      if (!mounted) return;
      final updated = medicine.copyWith(
        activeIngredientGuess: result.activeIngredient.isEmpty
            ? medicine.activeIngredientGuess
            : result.activeIngredient,
        purposeAr: result.purposeAr.isEmpty
            ? medicine.purposeAr
            : result.purposeAr,
        purposeEn: result.purposeEn.isEmpty
            ? medicine.purposeEn
            : result.purposeEn,
        price: result.price,
        interactions: result.interactions,
      );
      _replaceMedicines([
        for (final current in widget.medicines.value)
          if (identical(current, medicine)) updated else current,
      ]);
    } on Exception catch (error, stackTrace) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stackTrace,
          library: 'Wasfa background drug grounding',
        ),
      );
      if (mounted) {
        showWasfaMessage(
          context,
          Text(AppStrings.of(context).text('grounding.error')),
        );
      }
    }
  }

  Future<void> _editMedicine(PrescriptionMedicine medicine) async {
    final updated = await showDialog<PrescriptionMedicine>(
      context: context,
      builder: (context) => MedicineEditDialog(medicine: medicine),
    );
    if (updated == null || !mounted) return;
    _replaceMedicines([
      for (final current in widget.medicines.value)
        if (identical(current, medicine)) updated else current,
    ]);
    final wasTaken = _takenMedicineKeys.remove(medicine.persistenceKey);
    if (wasTaken) _takenMedicineKeys.add(updated.persistenceKey);
    _publishTakenKeys();
    setState(() {});
  }

  Future<void> _openReminderEditor(PrescriptionMedicine medicine) async {
    final current =
        _reminderSettings[medicine.persistenceKey] ??
        MedicationReminderSettings.defaultsFor(medicine);
    final strings = AppStrings.of(context);
    final updated = await showScheduleEditor(
      context,
      medicine: medicine,
      initial: current,
      onTest: _testNotificationNow,
    );
    if (updated == null || !mounted) return;
    try {
      await widget.reminderSettingsStorage.setMedicine(
        medicine.persistenceKey,
        updated,
      );
      if (!mounted) return;
      setState(() {
        _reminderSettings = {
          ..._reminderSettings,
          medicine.persistenceKey: updated,
        };
        _updateDoseLists();
      });
      final remindersEnabled = await widget.reminderNotificationService
          .rescheduleAll(
            medicines: widget.medicines.value,
            settings: _reminderSettings,
            enabled: _globalRemindersEnabled,
            languageCode: strings.languageCode,
          );
      await _refreshEscalation();
      if (!mounted) return;
      showWasfaMessage(
        context,
        Text(
          remindersEnabled
              ? strings.text('reminder.saved')
              : strings.text('reminder.permissionError'),
        ),
      );
    } on Exception catch (error, stackTrace) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stackTrace,
          library: 'Wasfa reminder settings save',
        ),
      );
      if (mounted) {
        showWasfaMessage(context, Text(strings.text('reminder.saveError')));
      }
    }
  }

  Future<void> _testNotificationNow() async {
    final strings = AppStrings.of(context);
    try {
      final scheduled = await widget.reminderNotificationService
          .scheduleTestNotification(languageCode: strings.languageCode);
      if (mounted) {
        showWasfaMessage(
          context,
          Text(
            scheduled
                ? strings.text('reminder.testScheduled')
                : strings.text('reminder.permissionError'),
          ),
        );
      }
    } on Exception catch (error, stackTrace) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stackTrace,
          library: 'Wasfa notification test',
        ),
      );
      if (mounted) {
        showWasfaMessage(
          context,
          Text(strings.text('reminder.permissionError')),
        );
      }
    }
  }

  Future<void> _deleteMedicine(PrescriptionMedicine medicine) async {
    final strings = AppStrings.of(context);
    final shouldDelete = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(strings.text('review.deleteTitle')),
        content: Text(strings.text('review.deleteBody')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(strings.text('common.cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(strings.text('review.delete')),
          ),
        ],
      ),
    );
    if (shouldDelete != true || !mounted) return;
    _replaceMedicines(
      widget.medicines.value.where((item) => !identical(item, medicine)),
    );
    _takenMedicineKeys.remove(medicine.persistenceKey);
    _publishTakenKeys();
    setState(() {});
  }

  void _replaceMedicines(Iterable<PrescriptionMedicine> medicines) {
    widget.medicines.value = List.unmodifiable(medicines);
  }

  void _publishTakenKeys() {
    final keys = Set<String>.unmodifiable(_takenMedicineKeys);
    widget.takenKeys.value = keys;
    unawaited(
      widget.medicineStorage.saveTakenKeys(keys).catchError((
        Object error,
        StackTrace stackTrace,
      ) {
        FlutterError.reportError(
          FlutterErrorDetails(
            exception: error,
            stack: stackTrace,
            library: 'Wasfa daily dose persistence',
          ),
        );
      }),
    );
  }

  Future<void> _addFamilyMember() async {
    final member = await showDialog<FamilyContact>(
      context: context,
      builder: (context) => const _FamilyMemberDialog(),
    );
    if (member == null || !mounted) return;
    setState(() {
      _familyContactsFuture = _familyContactsFuture.then((contacts) async {
        final makePrimary = member.isPrimary || contacts.isEmpty;
        final updated = [
          for (final contact in contacts)
            contact.isPrimary && makePrimary
                ? FamilyContact(
                    name: contact.name,
                    phone: contact.phone,
                    relationship: contact.relationship,
                  )
                : contact,
          FamilyContact(
            name: member.name,
            phone: member.phone,
            relationship: member.relationship,
            isPrimary: makePrimary,
          ),
        ];
        return _saveFamilyContacts(updated);
      });
    });
  }

  Future<void> _editFamilyMember(FamilyContact contact) async {
    final updatedContact = await showDialog<FamilyContact>(
      context: context,
      builder: (context) => _FamilyMemberDialog(contact: contact),
    );
    if (updatedContact == null || !mounted) return;
    setState(() {
      _familyContactsFuture = _familyContactsFuture.then((contacts) async {
        final makePrimary = updatedContact.isPrimary;
        return _saveFamilyContacts([
          for (final current in contacts)
            if (current == contact)
              FamilyContact(
                name: updatedContact.name,
                phone: updatedContact.phone,
                relationship: updatedContact.relationship,
                isPrimary: makePrimary,
              )
            else if (makePrimary && current.isPrimary)
              FamilyContact(
                name: current.name,
                phone: current.phone,
                relationship: current.relationship,
              )
            else
              current,
        ]);
      });
    });
  }

  Future<void> _setPrimaryContact(FamilyContact contact) async {
    if (!mounted) return;
    setState(() {
      _familyContactsFuture = _familyContactsFuture.then((contacts) async {
        return _saveFamilyContacts([
          for (final current in contacts)
            FamilyContact(
              name: current.name,
              phone: current.phone,
              relationship: current.relationship,
              isPrimary: current == contact,
            ),
        ]);
      });
    });
  }

  Future<List<FamilyContact>> _saveFamilyContacts(
    List<FamilyContact> contacts,
  ) async {
    await widget.familyContactsStorage.save(contacts);
    return List.unmodifiable(contacts);
  }

  Future<void> _removeFamilyMember(FamilyContact member) async {
    final shouldRemove = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(AppStrings.of(context).text('family.remove')),
        content: Text(member.name),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(AppStrings.of(context).text('common.cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(AppStrings.of(context).text('family.remove')),
          ),
        ],
      ),
    );
    if (shouldRemove != true || !mounted) return;
    setState(() {
      _familyContactsFuture = _familyContactsFuture.then((contacts) async {
        final updated = contacts.where((contact) => contact != member).toList();
        if (!updated.any((contact) => contact.isPrimary) &&
            updated.isNotEmpty) {
          final first = updated.first;
          updated[0] = FamilyContact(
            name: first.name,
            phone: first.phone,
            relationship: first.relationship,
            isPrimary: true,
          );
        }
        return _saveFamilyContacts(updated);
      });
    });
  }

  Future<void> _openAccountInformation() async {
    final initial = await _careProfileFuture;
    if (!mounted) return;
    await Navigator.of(context).push(
      PageRouteBuilder<void>(
        transitionDuration: const Duration(milliseconds: 220),
        reverseTransitionDuration: const Duration(milliseconds: 220),
        pageBuilder: (context, animation, secondaryAnimation) =>
            AccountInformationScreen(
              authService: widget.authService,
              initialProfile: initial,
              saveCareProfile: (profile) async {
                await widget.careProfileStorage.save(profile);
                if (!mounted) return;
                setState(() {
                  _careProfileFuture = Future.value(profile);
                });
              },
            ),
        transitionsBuilder: (context, animation, secondaryAnimation, child) {
          if (MediaQuery.disableAnimationsOf(context)) return child;
          final curved = CurvedAnimation(
            parent: animation,
            curve: Curves.easeOutCubic,
            reverseCurve: Curves.easeInCubic,
          );
          return FadeTransition(
            opacity: curved,
            child: SlideTransition(
              position: Tween<Offset>(
                begin: const Offset(0, 0.035),
                end: Offset.zero,
              ).animate(curved),
              child: child,
            ),
          );
        },
      ),
    );
  }

  void _showMedicalDisclaimer() {
    final strings = AppStrings.of(context);
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        icon: const Icon(Icons.health_and_safety_outlined),
        title: Text(strings.text('account.disclaimer')),
        scrollable: true,
        content: Text(strings.text('account.disclaimerBody')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(strings.text('common.back')),
          ),
        ],
      ),
    );
  }

  Future<void> _signOut() async {
    final strings = AppStrings.of(context);
    final shouldSignOut = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(strings.text('account.logoutTitle')),
        content: Text(strings.text('account.logoutBody')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(strings.text('common.cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(strings.text('account.logout')),
          ),
        ],
      ),
    );
    if (shouldSignOut != true || !mounted) return;
    try {
      await (widget.onSignOut?.call() ?? widget.authService.signOut());
      if (mounted) {
        Navigator.of(context).pushNamedAndRemoveUntil(
          widget.postSignOutRoute,
          (_) => false,
        );
      }
    } on Exception {
      if (mounted) {
        showWasfaMessage(context, Text(strings.text('auth.unavailable')));
      }
    }
  }
}
