import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../app/app_strings.dart';
import '../../theme/wasfa_theme.dart';
import '../../widgets/medicine_catalogue_strip.dart';
import '../../core/ai/prescription_models.dart';
import '../../core/utils/time_format.dart';
import '../../core/medicines/drug_grounding_service.dart';

const _openingTime = Duration(milliseconds: 220);

Future<void> showMedicineDetailsSheet(
  BuildContext context, {
  required PrescriptionMedicine medicine,
  required List<String> times,
  Future<DrugGroundingService> Function()? loadGrounding,
}) => showModalBottomSheet<void>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  showDragHandle: true,
  sheetAnimationStyle: MediaQuery.disableAnimationsOf(context)
      ? AnimationStyle.noAnimation
      : const AnimationStyle(duration: _openingTime),
  builder: (context) => _MedicineDetailsSheet(
    medicine: medicine,
    times: times,
    loadGrounding: loadGrounding,
  ),
);

class _MedicineDetailsSheet extends StatefulWidget {
  const _MedicineDetailsSheet({
    required this.medicine,
    required this.times,
    required this.loadGrounding,
  });

  final PrescriptionMedicine medicine;
  final List<String> times;
  final Future<DrugGroundingService> Function()? loadGrounding;

  @override
  State<_MedicineDetailsSheet> createState() => _MedicineDetailsSheetState();
}

class _MedicineDetailsSheetState extends State<_MedicineDetailsSheet> {
  Timer? _opening;
  DrugDetails? _details;
  bool _failed = false;
  bool get _isClosing => !mounted || ModalRoute.of(context)?.isActive != true;
  List<String> get _formClues => widget.medicine.formClues;

  @override
  void initState() {
    super.initState();
    if (widget.loadGrounding != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!_isClosing) unawaited(_prepareLiveDetails());
      });
    }
  }

  Future<void> _prepareLiveDetails() async {
    final medicine = widget.medicine;
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    final service = await _loadService();
    if (_isClosing || service == null) return;

    final cached = service.cachedDetails(
      medicine.groundingBrand,
      medicine.groundingIngredient,
      formClues: _formClues,
    );
    if (cached != null) {
      setState(() => _details = cached);
      return;
    }
    _opening = Timer(reducedMotion ? Duration.zero : _openingTime, () {
      if (!_isClosing) unawaited(_loadLiveDetails(service));
    });
  }

  Future<DrugGroundingService?> _loadService() async {
    try {
      return await widget.loadGrounding!();
    } on Exception {
      if (!_isClosing) setState(() => _failed = true);
      return null;
    }
  }

  Future<void> _loadLiveDetails(DrugGroundingService service) async {
    final medicine = widget.medicine;
    try {
      final details = await service
          .details(
            medicine.groundingBrand,
            medicine.groundingIngredient,
            formClues: _formClues,
          )
          .timeout(const Duration(seconds: 13));
      if (!_isClosing) setState(() => _details = details);
    } on Exception {
      if (!_isClosing) setState(() => _failed = true);
    }
  }

  @override
  void dispose() {
    _opening?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context);
    final theme = Theme.of(context);
    final medicine = widget.medicine;
    final details = _details;
    final live = details?.info;
    final labelNotes = {
      if (live != null)
        for (final label in [live.indications, live.warnings])
          if (label.trim().isNotEmpty)
            strings.medicineValue(
              label.trim(),
              fallback: strings.text('review.labelLanguage'),
            ),
    };
    final ingredient = live?.activeIngredient.isNotEmpty == true
        ? live!.activeIngredient
        : medicine.groundingIngredient;
    final price = live?.price ?? medicine.price;
    final schedule = widget.times.isEmpty
        ? strings.schedule(medicine.frequency)
        : ClockDisplay.schedule(widget.times, isArabic: strings.isArabic);
    return RepaintBoundary(
      child: SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                strings.medicineValue(medicine.brandName, keepName: true),
                style: theme.textTheme.headlineSmall,
              ),
              const SizedBox(height: 12),
              Text(
                '${strings.text('review.dosage')}: ${strings.medicineValue(medicine.dosage)}',
              ),
              Text('${strings.text('home.schedule')}: $schedule'),
              Text(
                '${strings.text('review.ingredient')}: ${strings.medicineValue(ingredient, keepName: true)}',
              ),
              const SizedBox(height: 8),
              Text(strings.explanation(medicine)),
              if (price != null) ...[
                const SizedBox(height: 8),
                CatalogueLabel(
                  color: WasfaPalette.of(context).surfaceSoft,
                  text:
                      '${strings.text('medicine.price')}: ${formatEgp(price, strings)}',
                ),
                if (live?.price != null &&
                    live!.brandName != medicine.brandName)
                  Text(
                    strings.isArabic && live.arabicName.isNotEmpty
                        ? live.arabicName
                        : live.brandName,
                    style: theme.textTheme.bodySmall,
                  ),
              ],
              if (widget.loadGrounding != null && details == null) ...[
                const SizedBox(height: 16),
                if (_failed)
                  Text(strings.text('review.detailsUnavailable'))
                else
                  _DetailsPlaceholder(
                    label: strings.text('review.detailsLoading'),
                  ),
              ],
              if (details != null) ...[
                const SizedBox(height: 12),
                if (price == null)
                  Text(strings.text('review.priceUnavailable')),
                if (live!.sources.isNotEmpty)
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final source in live.sources)
                        Chip(label: Text(strings.medicineValue(source))),
                    ],
                  ),
                Text(
                  strings.text('review.detailsAlternatives'),
                  style: theme.textTheme.titleMedium,
                ),
                if (details.alternatives.isEmpty)
                  Text(strings.text('review.detailsNoAlternatives')),
                for (final drug in details.alternatives)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Material(
                      color: theme.colorScheme.surface,
                      borderRadius: BorderRadius.circular(12),
                      child: ListTile(
                        title: Text(
                          strings.isArabic && drug.arabicName.isNotEmpty
                              ? drug.arabicName
                              : drug.name,
                        ),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (drug.form case final form?)
                              CatalogueLabel(
                                text: strings.text('form.${form.name}'),
                                color: WasfaPalette.of(context).surfaceSoft,
                              ),
                            Text(
                              drug.price == null
                                  ? strings.text('review.priceUnavailable')
                                  : '${strings.text('medicine.price')}: ${formatEgp(drug.price!, strings)}',
                            ),
                            if (price != null &&
                                drug.price != null &&
                                drug.price! < price)
                              CatalogueLabel(
                                text: strings
                                    .text('medicine.saving')
                                    .replaceFirst(
                                      '{amount}',
                                      formatEgp(price - drug.price!, strings),
                                    ),
                                color: WasfaPalette.of(context).accentLime,
                              ),
                          ],
                        ),
                      ),
                    ),
                  ),
                for (final label in labelNotes)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      label,
                      maxLines: 6,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              const SizedBox(height: 12),
              Text(
                strings.text('review.substitution'),
                style: theme.textTheme.bodyMedium,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DetailsPlaceholder extends StatelessWidget {
  const _DetailsPlaceholder({required this.label});
  final String label;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: theme.textTheme.bodySmall),
        const SizedBox(height: 8),
        for (final width in [0.55, 0.8])
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: FractionallySizedBox(
              widthFactor: width,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: const SizedBox(height: 12),
              ),
            ),
          ),
      ],
    );
  }
}
