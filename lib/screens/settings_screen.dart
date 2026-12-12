import 'package:wasfa/widgets/wasfa_message.dart';
import 'package:material_ui/material_ui.dart';

import '../app/app_strings.dart';
import '../app/wasfa_settings.dart';

class SettingsScreen extends StatelessWidget {
  const SettingsScreen({
    this.onClearLocalData,
    this.onTestNotification,
    super.key,
  });

  final Future<void> Function()? onClearLocalData;
  final Future<bool> Function()? onTestNotification;

  Future<void> _testNotification(BuildContext context) async {
    final strings = AppStrings.of(context);
    String key;
    try {
      key = await onTestNotification!()
          ? 'reminder.testScheduled'
          : 'reminder.permissionError';
    } on Exception {
      key = 'reminder.saveError';
    }
    if (context.mounted) {
      showWasfaMessage(context, Text(strings.text(key)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = WasfaSettingsScope.of(context);
    final strings = AppStrings.of(context);
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(title: Text(strings.text('common.settingsTitle'))),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (onTestNotification != null)
                Card(
                  child: ListTile(
                    leading: const Icon(Icons.notifications_active_outlined),
                    title: Text(strings.text('reminder.testNow')),
                    onTap: () => _testNotification(context),
                  ),
                ),
              Text(
                strings.text('common.settingsDescription'),
                style: theme.textTheme.bodyLarge,
              ),
              const SizedBox(height: 20),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        strings.text('common.language'),
                        style: theme.textTheme.titleMedium,
                      ),
                      const SizedBox(height: 8),
                      SegmentedButton<String>(
                        segments: [
                          ButtonSegment(
                            value: 'ar',
                            label: Text(strings.text('common.arabic')),
                          ),
                          ButtonSegment(
                            value: 'en',
                            label: Text(strings.text('common.english')),
                          ),
                        ],
                        selected: {settings.locale.languageCode},
                        onSelectionChanged: (value) => settings.setLocale(
                          value.first == 'ar'
                              ? const Locale('ar', 'EG')
                              : const Locale('en'),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Card(
                child: Column(
                  children: [
                    SwitchListTile(
                      value: settings.themeMode == ThemeMode.dark,
                      title: Text(strings.text('common.theme')),
                      subtitle: Text(
                        strings.text(
                          settings.themeMode == ThemeMode.dark
                              ? 'common.dark'
                              : 'common.light',
                        ),
                      ),
                      onChanged: (value) => settings.setThemeMode(
                        value ? ThemeMode.dark : ThemeMode.light,
                      ),
                    ),
                    const Divider(),
                    SwitchListTile(
                      value: settings.highContrast,
                      title: Text(strings.text('common.highContrast')),
                      onChanged: settings.setHighContrast,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        strings.text('common.fontSize'),
                        style: theme.textTheme.titleMedium,
                      ),
                      const SizedBox(height: 8),
                      SegmentedButton<WasfaTextSize>(
                        segments: [
                          ButtonSegment(
                            value: WasfaTextSize.balanced,
                            label: Text(strings.text('common.fontNormal')),
                          ),
                          ButtonSegment(
                            value: WasfaTextSize.large,
                            label: Text(strings.text('common.fontLarge')),
                          ),
                          ButtonSegment(
                            value: WasfaTextSize.extraLarge,
                            label: Text(strings.text('common.fontExtraLarge')),
                          ),
                        ],
                        selected: {settings.textSize},
                        onSelectionChanged: (value) =>
                            settings.setTextSize(value.first),
                      ),
                    ],
                  ),
                ),
              ),
              if (onClearLocalData != null) ...[
                const SizedBox(height: 12),
                Card(
                  child: ListTile(
                    leading: Icon(
                      Icons.delete_sweep_outlined,
                      color: theme.colorScheme.error,
                    ),
                    title: Text(
                      strings.text('common.clearLocalData'),
                      style: theme.textTheme.titleMedium?.copyWith(
                        color: theme.colorScheme.error,
                      ),
                    ),
                    subtitle: Text(strings.text('common.clearLocalDataBody')),
                    onTap: () =>
                        confirmClearLocalData(context, onClearLocalData!),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

Future<void> confirmClearLocalData(
  BuildContext context,
  Future<void> Function() clear,
) async {
  final strings = AppStrings.of(context);
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(strings.text('common.clearLocalDataTitle')),
      content: Text(strings.text('common.clearLocalDataBody')),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: Text(strings.text('common.cancel')),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: Text(strings.text('common.clearLocalData')),
        ),
      ],
    ),
  );
  if (confirmed != true || !context.mounted) return;
  try {
    await clear();
    if (!context.mounted) return;
    Navigator.of(context).pushNamedAndRemoveUntil('/welcome', (_) => false);
    showWasfaMessage(context, Text(strings.text('common.clearLocalDataDone')));
  } on Exception catch (error, stackTrace) {
    FlutterError.reportError(
      FlutterErrorDetails(
        exception: error,
        stack: stackTrace,
        library: 'Wasfa local data removal',
      ),
    );
    if (context.mounted) {
      showWasfaMessage(
        context,
        Text(strings.text('common.clearLocalDataError')),
      );
    }
  }
}
