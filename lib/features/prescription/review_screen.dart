import 'package:wasfa/widgets/wasfa_message.dart';

import 'dart:async';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../medicines/medicine_details_sheet.dart';

import '../../app/app_strings.dart';
import '../../widgets/medicine_catalogue_strip.dart';
import '../../app/wasfa_settings.dart';
import '../../core/ai/prescription_models.dart';
import '../../core/medicines/drug_interaction_service.dart';
import '../../core/medicines/drug_knowledge_service.dart';
import '../../core/medicines/egyptian_drug_service.dart';
import '../../core/medicines/openfda_service.dart';
import '../../core/medicines/drug_grounding_service.dart';
import '../../core/storage/local_key_value_store.dart';
import '../../core/voice/medicine_voice_text.dart';
import '../../core/voice/voice_assistant_service.dart';
import '../reminders/reminder_settings_storage.dart';
import '../reminders/schedule_editor.dart';
import '../../theme/wasfa_theme.dart';
import '../../widgets/app_preferences_actions.dart';
import '../../widgets/drug_safety_alerts_panel.dart';
import '../../widgets/voice_read_button.dart';

class _CancelledReading implements Exception {
  const _CancelledReading();
}

typedef ReadPrescriptionWithProgress = Future<PrescriptionReading> Function(
  VoidCallback onReading,
  Future<void> abortTrigger,
);
typedef ReadPrescriptionWithRetryProgress =
    Future<PrescriptionReading> Function(
      VoidCallback onReading,
      VoidCallback onRetrying,
      Future<void> abortTrigger,
    );

class PrescriptionReviewScreen extends StatefulWidget {
  const PrescriptionReviewScreen({
    required this.onConfirmed,
    required this.onTryExample,
    this.image,
    this.initialReading,
    this.readPrescription,
    this.readWithProgress,
    this.readWithRetryProgress,
    this.reminderSettingsStorage,
    this.previouslySaved = const [],
    this.loadDrugKnowledge,
    this.loadDrugInteractions,
    this.loadDrugGrounding,
    this.voiceAssistantService,
    super.key,
  });

  final ValueChanged<List<PrescriptionMedicine>> onConfirmed;
  final VoidCallback onTryExample;
  final ReminderSettingsStorage? reminderSettingsStorage;
  final File? image;
  final PrescriptionReading? initialReading;
  final Future<PrescriptionReading> Function()? readPrescription;
  final ReadPrescriptionWithProgress? readWithProgress;
  final ReadPrescriptionWithRetryProgress? readWithRetryProgress;
  final List<PrescriptionMedicine> previouslySaved;
  final Future<DrugKnowledgeService> Function()? loadDrugKnowledge;
  final Future<DrugInteractionService> Function()? loadDrugInteractions;
  final Future<DrugGroundingService> Function()? loadDrugGrounding;
  final VoiceAssistantService? voiceAssistantService;

  @override
  State<PrescriptionReviewScreen> createState() =>
      _PrescriptionReviewScreenState();
}

class _PrescriptionReviewScreenState extends State<PrescriptionReviewScreen> {
  late Future<PrescriptionReading> _readingFuture;
  List<PrescriptionMedicine>? _medicines;
  Future<List<DrugSafetyAlert>>? _safetyAlertsFuture;
  List<String> _readabilityWarnings = const [];
  int _loadingStep = 1;
  int _progress = 15;
  bool _retryingServer = false;
  Timer? _loadingTimer;
  Timer? _completionTimer;
  Completer<void>? _completion;
  Completer<void>? _readAbort;
  Map<String, MedicationReminderSettings> _savedSchedules = const {};
  final Map<String, MedicationReminderSettings> _drafts = {};
  bool _confirming = false;

  final _scrollController = ScrollController();
  DrugGroundingService? _detailsGrounding;

  @override
  void initState() {
    super.initState();
    _readingFuture = _createReadingFuture();
  }

  Future<PrescriptionReading> _createReadingFuture() async {
    final abort = _readAbort = Completer<void>();
    try {
      final reading = widget.initialReading;
      final retryable = widget.readWithRetryProgress;
      final phased = retryable == null
          ? widget.readWithProgress
          : (VoidCallback onReading, Future<void> abortTrigger) => retryable(
              () {
                if (!mounted || abort.isCompleted) return;
                if (_retryingServer) {
                  setState(() => _retryingServer = false);
                  return;
                }
                onReading();
              },
              () {
                if (mounted && !abort.isCompleted) {
                  setState(() => _retryingServer = true);
                }
              },
              abortTrigger,
            );
      if (phased != null && reading == null) {
        await WidgetsBinding.instance.endOfFrame;
        if (!mounted || abort.isCompleted) throw const _CancelledReading();
      }
      final result =
          reading ??
          await (phased == null
              ? Future<PrescriptionReading>.sync(() {
                  _startReadingProgress(abort);
                  return widget.readPrescription!();
                })
              : phased(() => _startReadingProgress(abort), abort.future));
      if (!mounted || abort.isCompleted) return result;
      if (reading == null) _showProgress(3, 90);
      if (phased != null) await WidgetsBinding.instance.endOfFrame;
      if (!mounted || abort.isCompleted) return result;
      final storage = widget.reminderSettingsStorage;
      final scheduleData = storage == null
          ? null
          : Future.wait([storage.load(), storage.loadDrafts()]);
      final prepareReview = () async {
        final knowledge = phased == null
            ? null
            : await widget.loadDrugKnowledge?.call();
        if (!mounted || abort.isCompleted) return;
        final enriched = knowledge?.enrichReading(result) ?? result;
        _medicines = List.of(enriched.medicines);
        _readabilityWarnings = enriched.readabilityWarnings;
        _refreshSafetyAlerts();
        // The alert panel still owns its error UI. Keep a successful reading usable.
        await _safetyAlertsFuture?.then<void>(
          (_) {},
          onError: (Object _, StackTrace _) {},
        );
      }();
      await Future.wait<void>([
        prepareReview,
        if (scheduleData != null)
          scheduleData.then((saved) {
            if (!mounted || abort.isCompleted) return;
            _savedSchedules = saved[0];
            _drafts.addAll(saved[1]);
          }),
      ]);
      if (!mounted || abort.isCompleted || phased == null) return result;
      _showProgress(4, 100);
      final completion = _completion = Completer<void>();
      _completionTimer = Timer(
        const Duration(milliseconds: 280),
        completion.complete,
      );
      await completion.future;
      return result;
    } finally {
      _loadingTimer?.cancel();
    }
  }

  void _showProgress(int step, int progress) {
    if (!mounted) return;
    _loadingTimer?.cancel();
    setState(() {
      _loadingStep = step;
      _progress = progress;
    });
  }

  void _startReadingProgress(Completer<void> abort) {
    if (!mounted || abort.isCompleted) return;
    // A legacy reader can begin synchronously during initState.
    _loadingStep = 2;
    _progress = 40;
    _loadingTimer?.cancel();
    _loadingTimer = Timer.periodic(const Duration(milliseconds: 500), (timer) {
      if (!mounted || abort.isCompleted || _progress >= 78) {
        timer.cancel();
        return;
      }
      setState(() {
        _progress = (40 + 38 * timer.tick / (timer.tick + 20)).ceil();
      });
    });
    if (widget.readWithProgress != null || widget.readWithRetryProgress != null) {
      setState(() {});
    }
  }

  void _stopReading() {
    _loadingTimer?.cancel();
    _completionTimer?.cancel();
    if (_readAbort case final abort? when !abort.isCompleted) abort.complete();
    if (_completion case final completion? when !completion.isCompleted) {
      completion.complete();
    }
  }

  void _refreshSafetyAlerts() {
    final load = widget.loadDrugInteractions;
    if (load == null) {
      _safetyAlertsFuture = null;
      return;
    }
    final medicines = List<PrescriptionMedicine>.unmodifiable(
      _medicines ?? const [],
    );
    _safetyAlertsFuture = load().then(
      (service) => service.analyze(
        medicines: medicines,
        previouslySaved: widget.previouslySaved,
      ),
    );
  }

  void _retryReading() {
    _stopReading();
    setState(() {
      _loadingStep = 1;
      _progress = 15;
      _retryingServer = false;
      _medicines = null;
      _readabilityWarnings = const [];
      _readingFuture = _createReadingFuture();
    });
  }

  @override
  void dispose() {
    _scrollController.dispose();
    _detailsGrounding?.close();
    _stopReading();
    super.dispose();
  }

  Future<void> _editMedicine(int index) async {
    final initialList = _medicines;
    if (initialList == null || index < 0 || index >= initialList.length) return;
    final existing = initialList[index];
    final updated = await showDialog<PrescriptionMedicine>(
      context: context,
      builder: (context) => MedicineEditDialog(medicine: existing),
    );
    if (updated == null || !mounted) return;
    final enriched = await _enrichMedicine(updated);
    if (!mounted) return;
    final currentList = _medicines;
    if (currentList == null) return;
    final targetIndex = currentList.indexWhere(
      (item) => identical(item, existing),
    );
    final resolvedIndex = targetIndex >= 0
        ? targetIndex
        : (index >= 0 && index < currentList.length ? index : -1);
    if (resolvedIndex < 0) return;
    setState(() {
      final draft = _drafts[existing.persistenceKey];
      if (draft != null) _drafts[enriched.persistenceKey] = draft;
      currentList[resolvedIndex] = enriched;
      _refreshSafetyAlerts();
    });
  }

  MedicationReminderSettings _scheduleFor(PrescriptionMedicine medicine) =>
      _drafts[medicine.persistenceKey] ??
      _savedSchedules[medicine.persistenceKey] ??
      MedicationReminderSettings.defaultsFor(medicine);

  Future<void> _editSchedule(PrescriptionMedicine medicine) async {
    final updated = await showScheduleEditor(
      context,
      medicine: medicine,
      initial: _scheduleFor(medicine),
    );
    if (updated == null || !mounted) return;
    try {
      await widget.reminderSettingsStorage?.saveDraft(
        medicine.persistenceKey,
        updated,
      );
      if (mounted) setState(() => _drafts[medicine.persistenceKey] = updated);
    } on Exception {
      if (mounted) _showScheduleError();
    }
  }

  Future<void> _confirm(List<PrescriptionMedicine> medicines) async {
    if (_confirming) return;
    setState(() => _confirming = true);
    try {
      await widget.reminderSettingsStorage?.confirmDrafts({
        for (final medicine in medicines)
          medicine.persistenceKey: ?_drafts[medicine.persistenceKey],
      });
      if (mounted) widget.onConfirmed(List.unmodifiable(medicines));
    } on Exception {
      if (mounted) _showScheduleError();
    } finally {
      if (mounted) setState(() => _confirming = false);
    }
  }

  void _showScheduleError() {
    showWasfaMessage(
      context,
      Text(AppStrings.of(context).text('reminder.saveError')),
    );
  }

  Future<void> _addMedicine() async {
    final medicine = await showDialog<PrescriptionMedicine>(
      context: context,
      builder: (context) => const MedicineEditDialog(),
    );
    if (medicine == null || !mounted) return;
    final enriched = await _enrichMedicine(medicine);
    if (!mounted) return;
    final updatedMedicines = [...?_medicines, enriched];
    setState(() {
      _medicines = updatedMedicines;
      _refreshSafetyAlerts();
    });
    unawaited(_groundMedicineInBackground(enriched));

    final loadInteractions = widget.loadDrugInteractions;
    if (loadInteractions == null) return;
    try {
      final service = await loadInteractions();
      final alerts = service.analyze(
        medicines: updatedMedicines,
        previouslySaved: widget.previouslySaved,
      );
      if (!mounted) return;
      setState(() => _safetyAlertsFuture = Future.value(alerts));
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
          library: 'Wasfa review manual medicine safety check',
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
      final index = _medicines?.indexWhere(
        (current) => identical(current, medicine),
      );
      if (index == null || index < 0) return;
      setState(() {
        _medicines![index] = medicine.copyWith(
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
        _refreshSafetyAlerts();
      });
    } on Exception catch (error, stackTrace) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stackTrace,
          library: 'Wasfa review background drug grounding',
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

  Future<PrescriptionMedicine> _enrichMedicine(
    PrescriptionMedicine medicine,
  ) async {
    final load = widget.loadDrugKnowledge;
    if (load == null) return medicine;
    return (await load()).enrichMedicine(medicine);
  }

  Future<void> _showMedicineDetails(PrescriptionMedicine medicine) =>
      showMedicineDetailsSheet(
        context,
        medicine: medicine,
        times: _scheduleFor(medicine).times,
        loadGrounding:
            widget.loadDrugGrounding ??
            () async => (_detailsGrounding ??= DrugGroundingService(
              egyptian: EgyptianDrugService(),
              openFda: OpenFdaService(),
              store: SharedPreferencesLocalKeyValueStore(),
            )),
      );

  Future<void> _removeMedicine(int index) async {
    final strings = AppStrings.of(context);
    final shouldRemove = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(strings.text('review.deleteTitle')),
        content: Text(strings.text('review.deleteBody')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(strings.text('common.back')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(strings.text('review.delete')),
          ),
        ],
      ),
    );
    if (shouldRemove != true || !mounted) return;
    setState(() {
      _medicines!.removeAt(index);
      _refreshSafetyAlerts();
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final strings = AppStrings.of(context);

    return Scaffold(
      appBar: AppBar(
        title: Text(strings.text('review.title')),
        actions: [
          AppPreferencesActions(
            onOpenSettings: () => Navigator.of(context).pushNamed('/settings'),
          ),
        ],
      ),
      body: SafeArea(
        child: FutureBuilder<PrescriptionReading>(
          future: _readingFuture,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return _LoadingReview(
                step: _loadingStep,
                progress: _progress,
                retryingServer: _retryingServer,
                onCancel: () {
                  final navigator = Navigator.of(context);
                  if (!navigator.canPop()) return;
                  _stopReading();
                  navigator.pop();
                },
              );
            }
            if (snapshot.hasError) {
              return _ErrorReview(
                message: strings.medicineValue(
                  snapshot.error.toString(),
                  fallback: strings.text('review.error'),
                ),
                onRetry:
                    widget.readPrescription == null &&
                        widget.readWithProgress == null &&
                        widget.readWithRetryProgress == null
                    ? null
                    : _retryReading,
                onTryExample: widget.onTryExample,
              );
            }

            final medicines = _medicines ?? const <PrescriptionMedicine>[];
            final header = <Widget>[
              Text(
                strings.text('review.intro'),
                style: theme.textTheme.bodyMedium,
              ),
              const SizedBox(height: 16),
              _MedicalDisclaimer(theme: theme),
              if (_safetyAlertsFuture case final alerts?) ...[
                const SizedBox(height: 12),
                DrugSafetyAlertsPanel(alerts: alerts),
              ],
              if (widget.image != null) ...[
                const SizedBox(height: 20),
                _PrescriptionImage(image: widget.image!, theme: theme),
              ],
              if (_readabilityWarnings.isNotEmpty) ...[
                const SizedBox(height: 16),
                for (final warning in _readabilityWarnings)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: _ReviewNotice(
                      icon: Icons.warning_amber_rounded,
                      message: strings.medicineValue(
                        warning,
                        fallback: strings.text('review.originalWarning'),
                      ),
                    ),
                  ),
              ],
              const SizedBox(height: 20),
              Text(
                strings.text('review.medicines'),
                style: theme.textTheme.headlineMedium,
              ),
              const SizedBox(height: 16),
              if (medicines.isEmpty)
                _ReviewNotice(
                  icon: Icons.info_outline,
                  message: strings.text('review.empty'),
                ),
            ];
            return Column(
              children: [
                Expanded(
                  child: CustomScrollView(
                    key: const PageStorageKey('wasfa-review-scroll'),
                    controller: _scrollController,
                    primary: false,
                    slivers: [
                      SliverPadding(
                        padding: const EdgeInsets.fromLTRB(20, 12, 20, 104),
                        sliver: SliverToBoxAdapter(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              ...header,
                              for (final (index, medicine) in medicines.indexed)
                                RepaintBoundary(
                                  key: ValueKey((
                                    medicine.persistenceKey,
                                    index,
                                  )),
                                  child: Padding(
                                    padding: const EdgeInsets.only(bottom: 16),
                                    child: _MedicineCard(
                                      medicine: medicine,
                                      voiceAssistantService:
                                          widget.voiceAssistantService,
                                      schedule: _scheduleFor(medicine),
                                      onEditSchedule: () =>
                                          _editSchedule(medicine),
                                      onEdit: () => _editMedicine(index),
                                      onDelete: () => _removeMedicine(index),
                                      onDetails: () =>
                                          _showMedicineDetails(medicine),
                                    ),
                                  ),
                                ),
                              ConstrainedBox(
                                constraints: const BoxConstraints(
                                  minHeight: 64,
                                ),
                                child: OutlinedButton.icon(
                                  onPressed: _addMedicine,
                                  icon: const Icon(
                                    Icons.add_circle_outline,
                                    size: 28,
                                  ),
                                  label: Text(strings.text('review.add')),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                  child: SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      onPressed: medicines.isEmpty || _confirming
                          ? null
                          : () => _confirm(medicines),
                      icon: const Icon(Icons.check_circle_outline, size: 22),
                      label: Text(strings.text('review.confirm')),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _LoadingReview extends StatelessWidget {
  const _LoadingReview({
    required this.step,
    required this.progress,
    required this.retryingServer,
    required this.onCancel,
  });

  final int step;
  final int progress;
  final bool retryingServer;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context);
    final theme = Theme.of(context);
    final reduced = MediaQuery.disableAnimationsOf(context);
    final stage = strings.text(
      retryingServer ? 'review.serverRetry' : 'review.loadingStep$step',
    );
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Icon(Icons.document_scanner_outlined, size: 36),
                  const SizedBox(height: 16),
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      stage,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.titleLarge,
                    ),
                  ),
                  const SizedBox(height: 16),
                  TweenAnimationBuilder<double>(
                    tween: Tween(end: progress / 100),
                    duration: reduced
                        ? Duration.zero
                        : const Duration(milliseconds: 250),
                    builder: (context, value, _) => Column(
                      children: [
                        LinearProgressIndicator(
                          value: value,
                          semanticsLabel: stage,
                        ),
                        const SizedBox(height: 8),
                        Text('${(value * 100).round()}%'),
                      ],
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    strings.text('review.loadingBody'),
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium,
                  ),
                  const SizedBox(height: 12),
                  TextButton(
                    onPressed: onCancel,
                    child: Text(strings.text('common.cancel')),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ErrorReview extends StatelessWidget {
  const _ErrorReview({
    required this.message,
    required this.onRetry,
    required this.onTryExample,
  });

  final String message;
  final VoidCallback? onRetry;
  final VoidCallback onTryExample;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final strings = AppStrings.of(context);
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.document_scanner_outlined,
              size: 44,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(height: 16),
            Text(
              message,
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyLarge,
            ),
            const SizedBox(height: 24),
            if (onRetry case final retry?) ...[
              SizedBox(
                width: double.infinity,
                height: 54,
                child: ElevatedButton(
                  onPressed: retry,
                  child: Text(strings.text('review.retry')),
                ),
              ),
              const SizedBox(height: 12),
            ],
            SizedBox(
              width: double.infinity,
              height: 54,
              child: OutlinedButton.icon(
                onPressed: onTryExample,
                icon: const Icon(Icons.visibility_outlined, size: 22),
                label: Text(strings.text('scan.example')),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PrescriptionImage extends StatelessWidget {
  const _PrescriptionImage({required this.image, required this.theme});

  final File image;
  final ThemeData theme;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          AppStrings.of(context).text('review.image'),
          style: theme.textTheme.titleLarge,
        ),
        const SizedBox(height: 8),
        Semantics(
          label: AppStrings.of(context).text('review.image'),
          image: true,
          child: Container(
            height: 260,
            decoration: BoxDecoration(
              color: theme.colorScheme.surface,
              border: Border.all(color: theme.colorScheme.outline, width: 1.5),
              borderRadius: BorderRadius.circular(20),
            ),
            clipBehavior: Clip.antiAlias,
            child: InteractiveViewer(
              minScale: 1,
              maxScale: 4,
              child: Image.file(
                image,
                width: double.infinity,
                height: 260,
                fit: BoxFit.contain,
                errorBuilder: (context, error, stackTrace) => Center(
                  child: Text(AppStrings.of(context).text('review.imageError')),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _MedicalDisclaimer extends StatelessWidget {
  const _MedicalDisclaimer({required this.theme});

  final ThemeData theme;

  @override
  Widget build(BuildContext context) {
    final colors = theme.extension<WasfaSemanticColors>()!;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: colors.warningContainer,
        border: Border.all(color: theme.colorScheme.outlineVariant),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
            Icons.medical_information_outlined,
            size: 28,
            color: colors.onWarningContainer,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              AppStrings.of(context).text('review.disclaimer'),
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colors.onWarningContainer,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ReviewNotice extends StatelessWidget {
  const _ReviewNotice({required this.icon, required this.message});

  final IconData icon;
  final String message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<WasfaSemanticColors>()!;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colors.warningContainer,
        border: Border.all(color: theme.colorScheme.outlineVariant),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 28, color: colors.onWarningContainer),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: colors.onWarningContainer,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MedicineCard extends StatelessWidget {
  const _MedicineCard({
    required this.medicine,
    required this.onEdit,
    required this.schedule,
    required this.onEditSchedule,
    required this.onDelete,
    required this.onDetails,
    this.voiceAssistantService,
  });

  final PrescriptionMedicine medicine;
  final VoidCallback onEdit;
  final MedicationReminderSettings schedule;
  final VoidCallback onEditSchedule;
  final VoidCallback onDelete;
  final VoidCallback onDetails;
  final VoiceAssistantService? voiceAssistantService;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final strings = AppStrings.of(context);
    final shouldCheckWithPharmacist =
        medicine.confidence != 'high' || medicine.uncertainFields.isNotEmpty;
    final badgeLabel = shouldCheckWithPharmacist
        ? strings.text('review.confirmPharmacist')
        : strings.text(
            medicine.confidence == 'medium'
                ? 'review.mediumConfidence'
                : 'review.highConfidence',
          );
    final semanticColors = theme.extension<WasfaSemanticColors>()!;
    final languageCode = strings.isArabic ? 'ar' : 'en';
    final simpleExplanation = strings.explanation(medicine);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Icon(
                  Icons.medication_outlined,
                  size: 24,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    strings.medicineValue(medicine.brandName, keepName: true),
                    style: theme.textTheme.titleLarge,
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  constraints: const BoxConstraints(maxWidth: 160),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  decoration: BoxDecoration(
                    color: shouldCheckWithPharmacist
                        ? semanticColors.warningContainer
                        : theme.colorScheme.primaryContainer,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    badgeLabel,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: shouldCheckWithPharmacist
                          ? semanticColors.onWarningContainer
                          : theme.colorScheme.onPrimaryContainer,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (medicine.price case final price?) ...[
              CatalogueLabel(
                color: WasfaPalette.of(context).surfaceSoft,
                text:
                    '${strings.text('medicine.price')}: ${formatEgp(price, strings)}',
              ),
              const SizedBox(height: 8),
            ],
            LayoutBuilder(
              builder: (context, constraints) {
                final itemWidth = constraints.maxWidth > 440
                    ? (constraints.maxWidth - 10) / 2
                    : constraints.maxWidth;
                final fields = <(String, String)>[
                  (
                    strings.text('review.ingredient'),
                    strings.medicineValue(
                      medicine.activeIngredientGuess,
                      keepName: true,
                    ),
                  ),
                  (
                    strings.text('review.dosage'),
                    strings.medicineValue(medicine.dosage),
                  ),
                  (
                    strings.text('review.frequency'),
                    strings.schedule(medicine.frequency),
                  ),
                  (
                    strings.text('review.meal'),
                    strings.medicineValue(medicine.mealTiming),
                  ),
                  (
                    strings.text('review.duration'),
                    strings.medicineValue(medicine.duration),
                  ),
                  if (medicine.foodAdviceFor(languageCode).trim().isNotEmpty)
                    (
                      strings.text('review.foodAdvice'),
                      strings.medicineValue(
                        medicine.foodAdviceFor(languageCode),
                      ),
                    ),
                ];
                return Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    for (final field in fields)
                      SizedBox(
                        width: itemWidth,
                        child: _MedicineDetail(
                          label: field.$1,
                          value: field.$2,
                        ),
                      ),
                  ],
                );
              },
            ),
            const SizedBox(height: 10),
            _MedicineDetail(
              label: strings.text('review.simple'),
              value: simpleExplanation,
            ),
            ScheduleActions(times: schedule.times, onEdit: onEditSchedule),
            if (voiceAssistantService case final voice?) ...[
              const SizedBox(height: 8),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: VoiceReadButton(
                  service: voice,
                  cardId: 'review:${medicine.persistenceKey}',
                  text: medicineVoiceText(
                    medicine,
                    languageCode: languageCode,
                    unknownPurpose: strings.text('purpose.unknown'),
                  ),
                  languageCode: languageCode,
                  slowerForLargeText:
                      WasfaSettingsScope.of(context).textSize !=
                      WasfaTextSize.balanced,
                ),
              ),
            ],
            const SizedBox(height: 8),
            Wrap(
              spacing: 12,
              runSpacing: 8,
              children: [
                ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 56),
                  child: OutlinedButton.icon(
                    onPressed: onDetails,
                    icon: const Icon(Icons.info_outline_rounded, size: 24),
                    label: Text(strings.text('review.details')),
                  ),
                ),
                ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 56),
                  child: OutlinedButton.icon(
                    onPressed: onEdit,
                    icon: const Icon(Icons.edit_outlined, size: 24),
                    label: Text(strings.text('review.edit')),
                  ),
                ),
                ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 56),
                  child: TextButton.icon(
                    onPressed: onDelete,
                    icon: const Icon(Icons.delete_outline, size: 24),
                    label: Text(strings.text('review.delete')),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _MedicineDetail extends StatelessWidget {
  const _MedicineDetail({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(label, style: theme.textTheme.labelMedium),
          const SizedBox(height: 4),
          Text(value, style: theme.textTheme.bodyMedium),
        ],
      ),
    );
  }
}

class MedicineEditDialog extends StatefulWidget {
  const MedicineEditDialog({this.medicine, super.key});

  final PrescriptionMedicine? medicine;

  @override
  State<MedicineEditDialog> createState() => _MedicineEditDialogState();
}

class _MedicineEditDialogState extends State<MedicineEditDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  late final TextEditingController _dosageController;
  late final TextEditingController _frequencyController;
  late String _mealTiming;
  bool _mealTimingInitialized = false;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController();
    _dosageController = TextEditingController();
    _frequencyController = TextEditingController();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_mealTimingInitialized) return;
    final strings = AppStrings.of(context);
    final medicine = widget.medicine;
    _nameController.text = strings.medicineValue(
      medicine?.brandName ?? '',
      keepName: true,
    );
    _dosageController.text = strings.medicineValue(medicine?.dosage ?? '');
    _frequencyController.text = strings.medicineValue(
      medicine?.frequency ?? '',
    );
    _mealTiming = medicine == null
        ? strings.text('meal.unspecified')
        : strings.medicineValue(medicine.mealTiming);
    _mealTimingInitialized = true;
  }

  @override
  void dispose() {
    _nameController.dispose();
    _dosageController.dispose();
    _frequencyController.dispose();
    super.dispose();
  }

  void _save() {
    if (!_formKey.currentState!.validate()) return;

    final existing = widget.medicine;
    final brandName = _nameController.text.trim();
    final dosage = _dosageController.text.trim();
    final frequency = _frequencyController.text.trim();
    final strings = AppStrings.of(context);
    final unreadable = strings.isArabic ? unclearValue : unreadableValueEn;
    final separator = strings.isArabic ? '، ' : ', ';
    Navigator.pop(
      context,
      existing == null
          ? PrescriptionMedicine(
              brandName: brandName,
              activeIngredientGuess: unreadable,
              dosage: dosage,
              frequency: frequency.isEmpty ? unreadable : frequency,
              mealTiming: _mealTiming,
              duration: unreadable,
              simpleArabicInstruction: [
                dosage,
                if (frequency.isNotEmpty) frequency,
                _mealTiming,
              ].join(separator),
              confidence: 'low',
              uncertainFields: const [
                'activeIngredientGuess',
                'duration',
                'simpleArabicInstruction',
              ],
            )
          : existing.copyWith(
              brandName:
                  brandName ==
                      strings.medicineValue(existing.brandName, keepName: true)
                  ? existing.brandName
                  : brandName,
              dosage: dosage == strings.medicineValue(existing.dosage)
                  ? existing.dosage
                  : dosage,
              frequency: frequency == strings.medicineValue(existing.frequency)
                  ? existing.frequency
                  : frequency.isEmpty
                  ? unreadable
                  : frequency,
              mealTiming:
                  _mealTiming == strings.medicineValue(existing.mealTiming)
                  ? existing.mealTiming
                  : _mealTiming,
            ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context);
    final mealTimings = {
      ...(strings.isArabic ? allowedMealTimings : allowedMealTimingsEn),
      _mealTiming,
    };
    return AlertDialog(
      title: Text(
        strings.text(
          widget.medicine == null ? 'review.addTitle' : 'review.editTitle',
        ),
      ),
      content: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextFormField(
                key: const Key('edit-medicine-name'),
                controller: _nameController,
                autofocus: true,
                decoration: InputDecoration(
                  labelText: strings.text('review.name'),
                ),
                validator: (value) => value == null || value.trim().isEmpty
                    ? strings.text('review.enterName')
                    : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                key: const Key('edit-medicine-dosage'),
                controller: _dosageController,
                decoration: InputDecoration(
                  labelText: strings.text('review.dosage'),
                ),
                validator: (value) => value == null || value.trim().isEmpty
                    ? strings.text('review.enterDosage')
                    : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                key: const Key('edit-medicine-frequency'),
                controller: _frequencyController,
                decoration: InputDecoration(
                  labelText: strings.text('review.frequency'),
                ),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: _mealTiming,
                decoration: InputDecoration(
                  labelText: strings.text('review.meal'),
                ),
                items: [
                  for (final timing in mealTimings)
                    DropdownMenuItem(value: timing, child: Text(timing)),
                ],
                onChanged: (value) {
                  if (value != null) setState(() => _mealTiming = value);
                },
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(strings.text('common.cancel')),
        ),
        FilledButton(
          onPressed: _save,
          child: Text(
            strings.text(
              widget.medicine == null
                  ? 'review.addAction'
                  : 'review.saveAction',
            ),
          ),
        ),
      ],
    );
  }
}
