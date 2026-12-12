import 'package:material_ui/material_ui.dart';

import '../app/app_strings.dart';
import '../theme/wasfa_theme.dart';
import '../widgets/app_preferences_actions.dart';
import '../widgets/wasfa_pill_action_button.dart';

class WelcomeScreen extends StatefulWidget {
  const WelcomeScreen({required this.onContinue, super.key});
  final VoidCallback onContinue;

  @override
  State<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends State<WelcomeScreen> {
  static const _tips = [
    'welcome.slideOneTitle',
    'welcome.slideTwoTitle',
    'welcome.slideThreeTitle',
  ];
  int _tip = 0;

  @override
  Widget build(BuildContext context) {
    final strings = AppStrings.of(context);
    final theme = Theme.of(context).textTheme;
    final p = WasfaPalette.of(context);
    final last = _tip == _tips.length - 1;
    return Scaffold(
      appBar: AppBar(
        title: TextButton(
          onPressed: widget.onContinue,
          child: Text(strings.text('welcome.skip')),
        ),
        actions: [
          AppPreferencesActions(
            onOpenSettings: () => Navigator.of(context).pushNamed('/settings'),
          ),
        ],
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final heroHeight = (constraints.maxHeight <= 500
                    ? constraints.maxHeight * 0.44
                    : constraints.maxHeight * 0.54)
                .clamp(150.0, 420.0);
            return Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 480),
                  child: Column(
                    children: [
                      SizedBox(
                        height: heroHeight,
                        child: Center(
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(p.dark ? 48 : 0),
                            child: Image.asset(
                              'assets/images/wasfa_welcome_hero.png',
                              cacheWidth: 1200,
                              fit: BoxFit.contain,
                              excludeFromSemantics: true,
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        strings.text('welcome.title'),
                        textAlign: TextAlign.center,
                        style: theme.headlineLarge,
                      ),
                      const SizedBox(height: 8),
                      ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 340),
                        child: Text(
                          strings.text('welcome.description'),
                          textAlign: TextAlign.center,
                          style: theme.bodyMedium?.copyWith(color: p.inkMuted),
                        ),
                      ),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Flexible(
                            child: Text(
                              strings.text(_tips[_tip]),
                              style: theme.labelMedium,
                            ),
                          ),
                          if (!last)
                            TextButton(
                              onPressed: () => setState(() => _tip++),
                              child: Text(strings.text('welcome.next')),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Flexible(
                child: SizedBox(
                  width: 480,
                  height: 60,
                  child: WasfaPillActionButton(
                    label: last
                        ? strings.text('welcome.start')
                        : strings.isArabic
                        ? 'ابدأ الآن'
                        : 'Get started',
                    onPressed: widget.onContinue,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
