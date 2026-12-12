import 'package:material_ui/material_ui.dart';

import '../app/app_strings.dart';
import '../core/medicines/drug_interaction_service.dart';
import '../theme/wasfa_theme.dart';

class DrugSafetyAlertsPanel extends StatelessWidget {
  const DrugSafetyAlertsPanel({
    required this.alerts,
    this.showLoading = true,
    super.key,
  });

  final bool showLoading;
  final Future<List<DrugSafetyAlert>> alerts;

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context);
    final theme = Theme.of(context);
    final semantic = theme.extension<WasfaSemanticColors>()!;
    return FutureBuilder<List<DrugSafetyAlert>>(
      future: alerts,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          if (!showLoading) return const SizedBox.shrink();
          return Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  const SizedBox(width: 12),
                  Expanded(child: Text(strings.text('safety.loading'))),
                ],
              ),
            ),
          );
        }
        if (snapshot.hasError) {
          return _SafetyMessage(
            icon: Icons.error_outline_rounded,
            message: strings.text('safety.error'),
            background: theme.colorScheme.errorContainer,
            foreground: theme.colorScheme.onErrorContainer,
          );
        }
        final items = snapshot.data ?? const <DrugSafetyAlert>[];
        if (items.isEmpty) return const SizedBox.shrink();
        final hasHighSeverity = items.any(
          (item) => item.severity == DrugAlertSeverity.high,
        );
        final bannerBackground = hasHighSeverity
            ? theme.colorScheme.errorContainer
            : semantic.warningContainer;
        final bannerForeground = hasHighSeverity
            ? theme.colorScheme.onErrorContainer
            : semantic.onWarningContainer;

        return Card(
          clipBehavior: Clip.antiAlias,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Material(
                color: bannerBackground,
                child: InkWell(
                  onTap: () => showDrugSafetyAlertDetails(context, items),
                  child: Semantics(
                    button: true,
                    label: strings.text('safety.tapDetails'),
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            Icons.health_and_safety_outlined,
                            color: bannerForeground,
                            size: 25,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${strings.text('safety.title')} (${items.length})',
                                  style: theme.textTheme.titleMedium?.copyWith(
                                    color: bannerForeground,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  strings.text('safety.tapDetails'),
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: bannerForeground,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Icon(
                            Icons.chevron_right_rounded,
                            color: bannerForeground,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              for (var index = 0; index < items.length; index++) ...[
                _AlertExpansionTile(
                  alert: items[index],
                  isArabic: strings.isArabic,
                  semantic: semantic,
                ),
                if (index != items.length - 1)
                  Divider(
                    height: 1,
                    indent: 16,
                    endIndent: 16,
                    color: theme.colorScheme.outlineVariant,
                  ),
              ],
              Padding(
                padding: const EdgeInsets.all(14),
                child: Text(
                  strings.text('safety.disclaimer'),
                  style: theme.textTheme.bodySmall,
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

Future<void> showDrugSafetyAlertDetails(
  BuildContext context,
  List<DrugSafetyAlert> alerts,
) async {
  final strings = AppStrings.of(context);
  final languageCode = strings.isArabic ? 'ar' : 'en';
  await showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(strings.text('safety.title')),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var index = 0; index < alerts.length; index++) ...[
              Text(
                '${alerts[index].medicineA} • '
                '${alerts[index].medicineBFor(languageCode)}',
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const SizedBox(height: 6),
              Text(alerts[index].titleFor(languageCode)),
              const SizedBox(height: 6),
              Text(alerts[index].explanationFor(languageCode)),
              const SizedBox(height: 8),
              Text(
                alerts[index].adviceFor(languageCode),
                style: Theme.of(context).textTheme.bodyMedium
                    ?.copyWith(fontWeight: FontWeight.w600),
              ),
              if (index != alerts.length - 1) ...[
                const SizedBox(height: 14),
                const Divider(),
                const SizedBox(height: 8),
              ],
            ],
          ],
        ),
      ),
      actions: [
        FilledButton(
          onPressed: () => Navigator.pop(context),
          child: Text(strings.text('common.understood')),
        ),
      ],
    ),
  );
}

class _AlertExpansionTile extends StatelessWidget {
  const _AlertExpansionTile({
    required this.alert,
    required this.isArabic,
    required this.semantic,
  });

  final DrugSafetyAlert alert;
  final bool isArabic;
  final WasfaSemanticColors semantic;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isHigh = alert.severity == DrugAlertSeverity.high;
    final background = isHigh
        ? theme.colorScheme.errorContainer
        : semantic.warningContainer;
    final foreground = isHigh
        ? theme.colorScheme.onErrorContainer
        : semantic.onWarningContainer;
    final languageCode = isArabic ? 'ar' : 'en';
    final medicineB = alert.medicineBFor(languageCode);

    return ExpansionTile(
      key: PageStorageKey<String>(alert.id),
      leading: Icon(
        isHigh ? Icons.warning_rounded : Icons.info_outline_rounded,
        color: foreground,
      ),
      title: Text(
        alert.titleFor(languageCode),
        style: theme.textTheme.titleSmall?.copyWith(color: foreground),
      ),
      subtitle: Text(
        '${alert.medicineA} • $medicineB',
        style: theme.textTheme.bodySmall?.copyWith(color: foreground),
      ),
      childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      children: [
        _SafetyMessage(
          icon: Icons.medication_outlined,
          message:
              '${AppStrings.of(context).text('safety.medicines')}: '
              '${alert.medicineA} • $medicineB',
          background: background,
          foreground: foreground,
        ),
        const SizedBox(height: 8),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: Text(
            alert.explanationFor(languageCode),
            style: theme.textTheme.bodyMedium,
          ),
        ),
        const SizedBox(height: 8),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: Text(
            alert.adviceFor(languageCode),
            style: theme.textTheme.bodyMedium?.copyWith(
              color: foreground,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
        if (alert.source case final source?) ...[
          const SizedBox(height: 8),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: Text(
              '${AppStrings.of(context).text('safety.source')}: $source',
              style: theme.textTheme.bodySmall,
            ),
          ),
        ],
      ],
    );
  }
}

class _SafetyMessage extends StatelessWidget {
  const _SafetyMessage({
    required this.icon,
    required this.message,
    required this.background,
    required this.foreground,
  });

  final IconData icon;
  final String message;
  final Color background;
  final Color foreground;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: foreground, size: 22),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: Theme.of(context).textTheme.bodyMedium
                  ?.copyWith(color: foreground),
            ),
          ),
        ],
      ),
    );
  }
}
