import 'package:material_ui/material_ui.dart';

import 'animated_haptic_button.dart';

class LargeActionButton extends StatelessWidget {
  const LargeActionButton({
    required this.label,
    required this.icon,
    required this.onPressed,
    super.key,
  });

  final String label;
  final IconData icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return AnimatedHapticButton(label: label, icon: icon, onPressed: onPressed);
  }
}
