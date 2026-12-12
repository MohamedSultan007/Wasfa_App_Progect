import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../app/app_strings.dart';
import '../app/wasfa_settings.dart';

class AppPreferencesActions extends StatelessWidget {
  const AppPreferencesActions({required this.onOpenSettings, super.key});

  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final settings = WasfaSettingsScope.of(context);
    final strings = AppStrings.of(context);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          tooltip: strings.text('common.language'),
          onPressed: () {
            HapticFeedback.selectionClick();
            settings.toggleLocale();
          },
          icon: AnimatedSwitcher(
            duration: reduceMotion
                ? Duration.zero
                : const Duration(milliseconds: 180),
            transitionBuilder: (child, animation) => FadeTransition(
              opacity: animation,
              child: ScaleTransition(scale: animation, child: child),
            ),
            child: Text(
              settings.locale.languageCode == 'ar' ? 'EN' : 'AR',
              key: ValueKey(settings.locale.languageCode),
              style: Theme.of(context).textTheme.labelLarge,
            ),
          ),
        ),
        IconButton(
          tooltip: strings.text('common.theme'),
          onPressed: () {
            HapticFeedback.selectionClick();
            settings.toggleTheme();
          },
          icon: AnimatedSwitcher(
            duration: reduceMotion
                ? Duration.zero
                : const Duration(milliseconds: 180),
            child: Icon(
              settings.themeMode == ThemeMode.light
                  ? Icons.dark_mode_outlined
                  : Icons.light_mode_outlined,
              key: ValueKey(settings.themeMode),
            ),
          ),
        ),
        IconButton(
          tooltip: strings.text('common.settings'),
          onPressed: onOpenSettings,
          icon: const Icon(Icons.tune_rounded),
        ),
      ],
    );
  }
}
