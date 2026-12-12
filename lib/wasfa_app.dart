import 'dart:async';

import 'package:flutter/services.dart' show SystemUiOverlayStyle;

import 'dart:io';
import 'dart:convert';

import 'package:flutter/foundation.dart' show setEquals;

import 'package:image_picker/image_picker.dart';
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

import 'app/app_strings.dart';
import 'app/wasfa_settings.dart';
import 'core/ai/gemini_prescription_service.dart';
import 'core/ai/prescription_models.dart';
import 'core/medicines/drug_interaction_service.dart';
import 'core/medicines/drug_knowledge_service.dart';
import 'core/medicines/drug_grounding_service.dart';
import 'core/medicines/egyptian_drug_service.dart';
import 'core/medicines/openfda_service.dart';
import 'core/storage/local_key_value_store.dart';
import 'core/storage/account_store.dart';
import 'core/voice/voice_assistant_service.dart';
import 'features/auth/auth_screen.dart';
import 'features/auth/auth_service.dart';
import 'features/family/background_escalation.dart';
import 'features/family/auto_whatsapp_escalation_service.dart';
import 'features/family/family_contacts_storage.dart';
import 'features/family/family_share_service.dart';
import 'features/medicines/medicine_storage.dart';
import 'features/reminders/dose_tracking.dart';
import 'features/reminders/notification_gateway.dart';
import 'features/reminders/reminder_notification_service.dart';
import 'features/reminders/reminder_settings_storage.dart';
import 'features/prescription/review_screen.dart';
import 'features/scan/scan_screen.dart';
import 'screens/home_screen.dart';
import 'screens/settings_screen.dart';
import 'screens/splash_screen.dart';
import 'screens/welcome_screen.dart';
import 'theme/wasfa_theme.dart';

class WasfaApp extends StatefulWidget {
  const WasfaApp({
    super.key,
    this.prescriptionService,
    this.imagePicker,
    this.authService,
    this.authBackend,
    this.accountCloud,
    this.requireCloudAuth = false,
    this.familyContactsStorage,
    this.localKeyValueStore,
    this.medicineStorage,
    this.drugKnowledgeService,
    this.drugInteractionService,
    this.drugGroundingService,
    this.voiceAssistantService,
    this.reminderNotificationService,
    this.notificationGateway,
    this.familyShareService,
    this.familyShareGateway,
    this.escalationHttpClient,
    this.clock = DateTime.now,
  });

  final ImagePicker? imagePicker;
  final GeminiPrescriptionService? prescriptionService;
  final AuthService? authService;
  final AuthBackend? authBackend;
  final AccountCloud? accountCloud;
  final bool requireCloudAuth;
  final FamilyContactsStorage? familyContactsStorage;
  final LocalKeyValueStore? localKeyValueStore;
  final MedicineStorage? medicineStorage;
  final DrugKnowledgeService? drugKnowledgeService;
  final DrugInteractionService? drugInteractionService;
  final DrugGroundingService? drugGroundingService;
  final VoiceAssistantService? voiceAssistantService;
  final ReminderNotificationService? reminderNotificationService;
  final NotificationGateway? notificationGateway;
  final FamilyShareService? familyShareService;
  final FamilyShareGateway? familyShareGateway;
  final http.Client? escalationHttpClient;
  final DateTime Function() clock;

  @override
  State<WasfaApp> createState() => _WasfaAppState();
}

class _WasfaAppState extends State<WasfaApp> {
  late final GeminiPrescriptionService _prescriptionService;
  late final bool _ownsPrescriptionService;
  late final AuthService _authService;
  late final bool _ownsAuthService;
  late final LocalKeyValueStore _localKeyValueStore;
  late final WasfaSettings _settings;
  VoiceAssistantService? _ownedVoiceService;
  VoiceAssistantService get _voiceAssistantService =>
      widget.voiceAssistantService ??
      (_ownedVoiceService ??= VoiceAssistantService());
  late final ImagePicker _imagePicker = widget.imagePicker ?? ImagePicker();
  bool _scanRouteOpen = false;
  bool _showIntroduction = false;
  static const _onboardingKey = 'wasfa.onboarding.v1';
  ReminderSettingsStorage get _reminderSettingsStorage => _session.reminders;

  late final FamilyShareService _familyShareService;
  late final Future<DrugKnowledgeService> _drugKnowledgeFuture =
      widget.drugKnowledgeService == null
      ? DrugKnowledgeService.fromAsset()
      : Future.value(widget.drugKnowledgeService!);
  late final Future<DrugInteractionService> _drugInteractionFuture =
      widget.drugInteractionService == null
      ? _drugKnowledgeFuture.then(
          (knowledge) => DrugInteractionService.fromAsset(knowledge: knowledge),
        )
      : Future.value(widget.drugInteractionService!);
  late final Future<DrugGroundingService> _drugGroundingFuture;
  late final bool _ownsDrugGroundingService;
  Future<void>? _restoreFuture;
  late _WasfaSession _session;
  ValueNotifier<List<PrescriptionMedicine>> get _medicines =>
      _session.medicines;
  final _retiredSessions = <_WasfaSession>{};

  @override
  void initState() {
    super.initState();
    if (widget.localKeyValueStore == null && Platform.isAndroid) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_registerEscalationWorker());
      });
    }
    _ownsPrescriptionService = widget.prescriptionService == null;
    _prescriptionService =
        widget.prescriptionService ?? GeminiPrescriptionService();
    _localKeyValueStore =
        widget.localKeyValueStore ?? SharedPreferencesLocalKeyValueStore();
    _settings = WasfaSettings(storage: _localKeyValueStore);
    _ownsAuthService = widget.authService == null;
    _authService =
        widget.authService ??
        AuthService(
          storage: _localKeyValueStore,
          backend: widget.authBackend,
          requireBackend: widget.requireCloudAuth,
        );
    _session = _makeSession(null);
    _familyShareService =
        widget.familyShareService ??
        FamilyShareService(
          gateway:
              widget.familyShareGateway ?? const PlatformFamilyShareGateway(),
        );
    _ownsDrugGroundingService = widget.drugGroundingService == null;
    _drugGroundingFuture = Future.value(
      widget.drugGroundingService ??
          DrugGroundingService(
            egyptian: EgyptianDrugService(),
            openFda: OpenFdaService(),
            store: _localKeyValueStore,
          ),
    );
  }

  @override
  void dispose() {
    _session.dispose();
    for (final session in _retiredSessions) {
      session.dispose();
    }
    _settings.dispose();
    if (_ownsPrescriptionService) _prescriptionService.close();
    if (_ownsAuthService) _authService.dispose();
    _ownedVoiceService?.dispose();
    if (_ownsDrugGroundingService) {
      unawaited(_drugGroundingFuture.then((service) => service.close()));
    }
    super.dispose();
  }

  Future<void> _registerEscalationWorker() async {
    try {
      await registerBackgroundEscalation();
    } on Exception catch (error) {
      debugPrint(
        'Wasfa could not schedule caregiver follow-up: ${error.runtimeType}',
      );
    }
  }

  Future<String> _destinationAfterRestore() async {
    try {
      await (_restoreFuture ??= _restoreAppData());
    } on Exception {
      _restoreFuture = null;
      rethrow;
    }
    if (_authService.currentUser != null) return '/today';
    return _showIntroduction ? '/welcome' : '/auth';
  }

  Future<void> _restoreAppData() async {
    await _settings.restore();
    await _authService.restoreProfile();
    await _activateSession();
    final isDeviceStorage =
        _localKeyValueStore is SharedPreferencesLocalKeyValueStore;
    _showIntroduction =
        _authService.currentUser == null &&
        (isDeviceStorage ||
            await _localKeyValueStore.read(_onboardingKey) != 'complete');
  }

  void _finishIntroduction() {
    _showIntroduction = false;
    if (_localKeyValueStore is! SharedPreferencesLocalKeyValueStore) {
      unawaited(_localKeyValueStore.write(_onboardingKey, 'complete'));
    }
  }

  _WasfaSession _makeSession(String? uid) {
    final cloud = widget.accountCloud;
    final store = uid == null
        ? _localKeyValueStore
        : AccountStore(root: _localKeyValueStore, uid: uid, cloud: cloud);
    return _WasfaSession(
      uid: uid,
      store: store,
      medicineStorage: uid == null ? widget.medicineStorage : null,
      familyContactsStorage: uid == null ? widget.familyContactsStorage : null,
      notificationGateway: widget.notificationGateway,
      notificationService: widget.reminderNotificationService,
    );
  }

  Future<void> _activateSession() async {
    final user = _authService.currentUser;
    final nextMarker =
        user?.uid ?? (user == null ? signedOutAccount : guestAccount);
    final savedMarker = _authService.usesCloudAuth
        ? await _localKeyValueStore.read(activeAccountKey)
        : null;
    final missingSession =
        user == null && savedMarker != null && savedMarker != signedOutAccount;
    if (user?.uid != _session.uid || missingSession) {
      final previous = _session;
      final restoringSameAccount =
          !previous.hasHome && savedMarker == nextMarker;
      if (!restoringSameAccount) await _deactivateSession();
      if (!mounted) return;
      _session = _makeSession(user?.uid);
      _retire(previous);
    }
    final session = _session;
    await session.reload(_drugKnowledgeFuture);
    if (!mounted || !identical(session, _session)) return;
    if (_authService.usesCloudAuth) {
      await _authService.flushPersistence();
      if (!mounted || !identical(session, _session)) return;
      await _localKeyValueStore.write(activeAccountKey, nextMarker);
    }
    session.startSync(_drugKnowledgeFuture);
  }

  Future<void> _deactivateSession() async {
    final previous = _session;
    previous.active = false;
    if (_authService.usesCloudAuth) {
      await _localKeyValueStore.write(activeAccountKey, signedOutAccount);
    }
    try {
      await previous.notifications.cancelAll();
    } on Exception catch (error) {
      debugPrint('Wasfa notification cleanup failed: ${error.runtimeType}');
    }
    previous.stopSync();
    await previous.flushLocal();
  }

  void _retire(_WasfaSession previous) {
    if (previous.hasHome) {
      _retiredSessions.add(previous);
    } else {
      previous.dispose();
    }
  }

  Future<void> _finishAuthentication(BuildContext context) async {
    await _activateSession();
    if (_localKeyValueStore is SharedPreferencesLocalKeyValueStore) {
      unawaited(_registerEscalationWorker());
    }
    if (context.mounted) {
      Navigator.of(context).pushNamedAndRemoveUntil('/today', (_) => false);
    }
  }

  Future<void> _signOut() async {
    await _deactivateSession();
    try {
      await _authService.signOut();
      await _authService.flushPersistence();
    } on Exception {
      if (mounted) {
        _session.active = true;
        _retiredSessions.remove(_session);
        await _activateSession();
      }
      rethrow;
    }
    if (mounted) {
      final previous = _session;
      _session = _makeSession(null);
      _retire(previous);
    }
  }

  void _confirmMedicines(
    BuildContext context,
    List<PrescriptionMedicine> medicines,
    _WasfaSession session,
  ) {
    if (!identical(session, _session) || !session.active) return;
    _medicines.value = List.unmodifiable([..._medicines.value, ...medicines]);
    Navigator.of(context).popUntil((route) => route.settings.name == '/today');
  }

  Future<void> _clearLocalData() async {
    final session = _session;
    await _settings.flushPersistence();
    await _authService.flushPersistence();
    if (_localKeyValueStore is SharedPreferencesLocalKeyValueStore) {
      await cancelBackgroundEscalation();
    }
    await _signOut();
    await _settings.reset(persist: false);
    await AutoEscalationSettings.clearMetaToken(session.store);
    await session.store.clearWasfaData();
  }

  void _openPhotoReview(BuildContext context, File image) {
    final session = _session;
    Navigator.of(context).push(
      _animatedRoute(
        builder: (reviewContext) => PrescriptionReviewScreen(
          image: image,
          previouslySaved: session.medicines.value,
          reminderSettingsStorage: session.reminders,
          loadDrugKnowledge: () => _drugKnowledgeFuture,
          loadDrugGrounding: () => _drugGroundingFuture,
          loadDrugInteractions: () => _drugInteractionFuture,
          voiceAssistantService: _voiceAssistantService,
          readWithRetryProgress: (onReading, onRetrying, abortTrigger) async {
            final reading = _prescriptionService.readPrescription(
              image,
              languageCode: _settings.locale.languageCode,
              onReading: onReading,
              onRetrying: onRetrying,
              abortTrigger: abortTrigger,
            );
            // Assemble the offline results in review, where checks can run
            // alongside schedule restoration and the last progress stage.
            return reading;
          },
          onConfirmed: (medicines) =>
              _confirmMedicines(reviewContext, medicines, session),
          onTryExample: () => _openExample(reviewContext),
        ),
      ),
    );
  }

  void _openExample(BuildContext context) {
    final session = _session;
    Navigator.of(context).push(
      _animatedRoute(
        builder: (reviewContext) => PrescriptionReviewScreen(
          initialReading: demoPrescription(
            languageCode: _settings.locale.languageCode,
          ),
          previouslySaved: session.medicines.value,
          reminderSettingsStorage: session.reminders,
          loadDrugKnowledge: () => _drugKnowledgeFuture,
          loadDrugGrounding: () => _drugGroundingFuture,
          loadDrugInteractions: () => _drugInteractionFuture,
          voiceAssistantService: _voiceAssistantService,
          onConfirmed: (medicines) =>
              _confirmMedicines(reviewContext, medicines, session),
          onTryExample: () => _openExample(reviewContext),
        ),
      ),
    );
  }

  Widget _scanScreen(
    BuildContext context, {
    Future<PrescriptionImageSelection>? pendingSelection,
  }) => ScanScreen(
    imagePicker: _imagePicker,
    pendingSelection: pendingSelection,
    onReadRequested: (image) => _openPhotoReview(context, image),
    onTryExample: () => _openExample(context),
  );

  Future<void> _scanFromUserAction(
    BuildContext context,
    ImageSource source,
  ) async {
    if (_scanRouteOpen) return;
    _scanRouteOpen = true;
    try {
      final selection = pickPrescriptionImage(_imagePicker, source);
      await Navigator.of(context).push(
        _animatedRoute(
          settings: const RouteSettings(name: '/scan'),
          builder: (context) =>
              _scanScreen(context, pendingSelection: selection),
        ),
      );
    } finally {
      _scanRouteOpen = false;
    }
  }

  PageRouteBuilder<void> _animatedRoute({
    required WidgetBuilder builder,
    RouteSettings? settings,
  }) {
    return PageRouteBuilder<void>(
      settings: settings,
      transitionDuration: const Duration(milliseconds: 220),
      reverseTransitionDuration: const Duration(milliseconds: 220),
      pageBuilder: (context, animation, secondaryAnimation) => builder(context),
      transitionsBuilder: _buildTransition,
    );
  }

  Route<void> _onGenerateRoute(RouteSettings settings) {
    return _animatedRoute(
      settings: settings,
      builder: (context) => _buildRoutePage(settings.name, context),
    );
  }

  Widget _home(BuildContext context, _WasfaSession session) {
    session.hasHome = true;
    return HomeScreen(
      medicines: session.medicines,
      authService: _authService,
      onClearLocalData: _clearLocalData,
      onSignOut: _signOut,
      accountIsActive: () => session.active,
      synced: session.synced,
      onDisposed: () {
        session.hasHome = false;
        if (_retiredSessions.remove(session)) session.dispose();
      },
      familyContactsStorage: session.familyContactsStorage,
      medicineStorage: session.medicineStorage,
      takenKeys: session.takenKeys,
      reminderSettingsStorage: session.reminders,
      doseAdherenceStore: session.doses,
      reminderNotificationService: session.notifications,
      familyShareService: _familyShareService,
      escalationHttpClient: widget.escalationHttpClient,
      clock: widget.clock,
      careProfileStorage: session.careProfile,
      voiceAssistantService: _voiceAssistantService,
      loadDrugInteractions: () => _drugInteractionFuture,
      loadDrugKnowledge: () => _drugKnowledgeFuture,
      loadDrugGrounding: () => _drugGroundingFuture,
      onScan: () => Navigator.of(context).pushNamed('/scan'),
      onCameraScan: () => _scanFromUserAction(context, ImageSource.camera),
      onGalleryScan: () => _scanFromUserAction(context, ImageSource.gallery),
      onTryExample: () => _openExample(context),
      postSignOutRoute:
          _localKeyValueStore is SharedPreferencesLocalKeyValueStore
          ? '/welcome'
          : '/auth',
    );
  }

  Widget _buildRoutePage(String? name, BuildContext context) {
    final session = _session;
    return switch (name) {
      '/' => SplashScreen(destination: _destinationAfterRestore),
      '/welcome' => WelcomeScreen(
        onContinue: () {
          _finishIntroduction();
          Navigator.of(context).pushReplacementNamed('/auth');
        },
      ),
      '/auth' => AuthScreen(
        authService: _authService,
        onAuthenticated: () => _finishAuthentication(context),
      ),
      '/today' => _home(context, _session),
      '/scan' => _scanScreen(context),
      '/settings' => SettingsScreen(
        onClearLocalData: _clearLocalData,
        onTestNotification: () =>
            session.notifications.scheduleTestNotification(
              languageCode: _settings.locale.languageCode,
            ),
      ),
      '/demo-result' => PrescriptionReviewScreen(
        initialReading: demoPrescription(
          languageCode: _settings.locale.languageCode,
        ),
        previouslySaved: _medicines.value,
        reminderSettingsStorage: _reminderSettingsStorage,
        loadDrugKnowledge: () => _drugKnowledgeFuture,
        loadDrugGrounding: () => _drugGroundingFuture,
        loadDrugInteractions: () => _drugInteractionFuture,
        voiceAssistantService: _voiceAssistantService,
        onConfirmed: (medicines) =>
            _confirmMedicines(context, medicines, session),
        onTryExample: () => _openExample(context),
      ),
      _ => Scaffold(
        body: Center(
          child: Text(AppStrings.of(context).text('common.pageUnavailable')),
        ),
      ),
    };
  }

  Widget _buildTransition(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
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
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _settings,
      builder: (context, _) {
        return MaterialApp(
          title: 'Wasfa',
          scrollBehavior: const _WasfaScrollBehavior(),
          debugShowCheckedModeBanner: false,
          locale: _settings.locale,
          supportedLocales: const [Locale('ar', 'EG'), Locale('en')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          theme: _settings.highContrast
              ? WasfaTheme.highContrast
              : WasfaTheme.light,
          darkTheme: _settings.highContrast
              ? WasfaTheme.highContrastDark
              : WasfaTheme.dark,
          themeMode: _settings.themeMode,
          themeAnimationDuration:
              WidgetsBinding
                  .instance
                  .platformDispatcher
                  .accessibilityFeatures
                  .disableAnimations
              ? Duration.zero
              : const Duration(milliseconds: 220),
          // Android may supply an initial route even when initialRoute is '/'.
          // All cold starts pass through profile restoration on the splash.
          onGenerateInitialRoutes: (_) => [
            _onGenerateRoute(const RouteSettings(name: '/')),
          ],
          onGenerateRoute: _onGenerateRoute,
          builder: (context, child) {
            final systemScale = MediaQuery.of(context).textScaler.scale(1);
            return WasfaSettingsScope(
              settings: _settings,
              child: Directionality(
                textDirection: _settings.locale.languageCode == 'ar'
                    ? TextDirection.rtl
                    : TextDirection.ltr,
                child: MediaQuery(
                  data: MediaQuery.of(context).copyWith(
                    textScaler: TextScaler.linear(
                      (systemScale * _settings.textSize.scale)
                          .clamp(1, 3)
                          .toDouble(),
                    ),
                  ),
                  child: AnnotatedRegion<SystemUiOverlayStyle>(
                    value: WasfaPalette.of(context).overlay,
                    child: child ?? const SizedBox.shrink(),
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }
}

class _WasfaScrollBehavior extends MaterialScrollBehavior {
  const _WasfaScrollBehavior();

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) =>
      const ClampingScrollPhysics(parent: AlwaysScrollableScrollPhysics());

  @override
  Widget buildOverscrollIndicator(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) => getPlatform(context) == TargetPlatform.android
      ? child
      : super.buildOverscrollIndicator(context, child, details);
}

class _WasfaSession {
  _WasfaSession({
    required this.uid,
    required this.store,
    MedicineStorage? medicineStorage,
    FamilyContactsStorage? familyContactsStorage,
    ReminderNotificationService? notificationService,
    NotificationGateway? notificationGateway,
  }) : medicineStorage =
           medicineStorage ?? SharedPreferencesMedicineStorage(store: store),
       familyContactsStorage =
           familyContactsStorage ??
           SharedPreferencesFamilyContactsStorage(store: store) {
    doses = DoseAdherenceStore(store: store);
    reminders = ReminderSettingsStorage(store: store);
    careProfile = CareProfileStorage(store: store);
    notifications =
        notificationService ??
        ReminderNotificationService(
          gateway: notificationGateway ?? FlutterLocalNotificationGateway(),
          accountUid: uid,
          isActive: () => active,
          onDoseTaken: (key, at) => doses.markTaken(key, at: at),
        );
    medicines.addListener(_persist);
  }

  final String? uid;
  final LocalKeyValueStore store;
  final MedicineStorage medicineStorage;
  final FamilyContactsStorage familyContactsStorage;
  final medicines = ValueNotifier<List<PrescriptionMedicine>>(const []);
  final takenKeys = ValueNotifier<Set<String>>(const {});
  final synced = ValueNotifier<int>(0);
  late final DoseAdherenceStore doses;
  late final ReminderSettingsStorage reminders;
  late final CareProfileStorage careProfile;
  late final ReminderNotificationService notifications;
  bool active = true;
  bool hasHome = false;
  bool _loading = false;
  int _medicineRevision = 0;
  StreamSubscription<void>? _subscription;
  Timer? _retry;
  Future<void> _saveQueue = Future.value();

  void _persist() {
    if (_loading || !active) return;
    final snapshot = medicines.value;
    _medicineRevision++;
    _saveQueue = _saveQueue
        .then((_) => medicineStorage.saveMedicines(snapshot))
        .catchError((Object error) {
          debugPrint('Wasfa medicine storage failed: ${error.runtimeType}');
        });
  }

  Future<void> flushLocal() => _saveQueue;

  Future<void> reload(Future<DrugKnowledgeService> knowledge) async {
    await _saveQueue;
    final revision = _medicineRevision;
    final snapshot = await medicineStorage.load();
    final medicinesToShow = snapshot.medicines.isEmpty
        ? snapshot.medicines
        : List<PrescriptionMedicine>.unmodifiable(
            snapshot.medicines.map((await knowledge).enrichMedicine),
          );
    if (!active || revision != _medicineRevision) return;
    _loading = true;
    try {
      if (jsonEncode(
            medicines.value.map((medicine) => medicine.toJson()).toList(),
          ) !=
          jsonEncode(
            medicinesToShow.map((medicine) => medicine.toJson()).toList(),
          )) {
        medicines.value = medicinesToShow;
      }
      if (!setEquals(takenKeys.value, snapshot.takenKeys)) {
        takenKeys.value = snapshot.takenKeys;
      }
    } finally {
      _loading = false;
    }
  }

  void startSync(Future<DrugKnowledgeService> knowledge) {
    final account = store;
    if (account is! AccountStore || _subscription != null) return;
    _subscription = account.updates.listen((_) async {
      try {
        await reload(knowledge);
        if (active) synced.value++;
      } on Exception catch (error) {
        debugPrint('Wasfa cloud data could not refresh: ${error.runtimeType}');
      }
    });
    unawaited(account.sync(pull: true));
    _retry = Timer.periodic(const Duration(seconds: 30), (_) {
      if (active) unawaited(account.sync(pull: true));
    });
  }

  void stopSync() {
    _retry?.cancel();
    unawaited(_subscription?.cancel());
    _subscription = null;
  }

  void dispose() {
    active = false;
    stopSync();
    if (store case final AccountStore account) account.close();
    medicines.dispose();
    takenKeys.dispose();
    synced.dispose();
  }
}
