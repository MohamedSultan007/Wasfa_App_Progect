import 'package:flutter/foundation.dart' show listEquals;
import 'package:material_ui/material_ui.dart';

import '../app/app_strings.dart';
import '../theme/wasfa_theme.dart';
import '../core/ai/prescription_models.dart';
import '../core/medicines/drug_grounding_service.dart';

/// Keep the catalogue request outside build. Price and count occupy the same
/// space before and after the catalogue responds.
class MedicineCatalogueSummary extends StatefulWidget {
  const MedicineCatalogueSummary({
    required this.medicine,
    required this.loadGrounding,
    required this.builder,
    super.key,
  });

  final PrescriptionMedicine medicine;
  final Future<DrugGroundingService> Function()? loadGrounding;
  final Widget Function(BuildContext, DrugDetails?) builder;

  @override
  State<MedicineCatalogueSummary> createState() =>
      _MedicineCatalogueSummaryState();
}

class _MedicineCatalogueSummaryState extends State<MedicineCatalogueSummary> {
  Future<DrugDetails>? _details;

  void _load() {
    final medicine = widget.medicine;
    _details = widget.loadGrounding?.call().then(
      (service) => service.details(
        medicine.groundingBrand,
        medicine.groundingIngredient,
        formClues: medicine.formClues,
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(MedicineCatalogueSummary oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.loadGrounding != widget.loadGrounding ||
        oldWidget.medicine.groundingBrand != widget.medicine.groundingBrand ||
        oldWidget.medicine.groundingIngredient !=
            widget.medicine.groundingIngredient ||
        !listEquals(oldWidget.medicine.formClues, widget.medicine.formClues)) {
      _load();
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<DrugDetails>(
    future: _details,
    builder: (context, snapshot) => widget.builder(
      context,
      snapshot.connectionState == ConnectionState.done ? snapshot.data : null,
    ),
  );
}

String formatEgp(double value, AppStrings strings) {
  final amount = value.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');
  return '$amount ${strings.text('currency.egp')}';
}

class CatalogueLabel extends StatelessWidget {
  const CatalogueLabel({required this.text, required this.color, super.key});
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(8),
    ),
    child: Text(
      text,
      style: Theme.of(context).textTheme.labelSmall?.copyWith(
        fontFeatures: const [FontFeature.tabularFigures()],
        color: color == WasfaPalette.of(context).accentLime
            ? WasfaPalette.of(context).inkBlack
            : null,
      ),
    ),
  );
}
