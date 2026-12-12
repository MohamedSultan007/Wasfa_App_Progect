import 'package:material_ui/material_ui.dart';

import '../theme/wasfa_theme.dart';

class WasfaPillActionButton extends StatelessWidget {
  const WasfaPillActionButton({
    required this.label,
    required this.onPressed,
    super.key,
  });
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final p = WasfaPalette.of(context);
    return FilledButton(
      onPressed: onPressed,
      style: FilledButton.styleFrom(
        shape: const StadiumBorder(),
        minimumSize: const Size.fromHeight(52),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      ),
      child: Row(
        children: [
          const SizedBox(width: 38),
          Expanded(child: Text(label, textAlign: TextAlign.center)),
          CircleAvatar(
            radius: 19,
            backgroundColor: p.accentLime,
            foregroundColor: p.inkBlack,
            child: const Icon(Icons.arrow_forward),
          ),
        ],
      ),
    );
  }
}
