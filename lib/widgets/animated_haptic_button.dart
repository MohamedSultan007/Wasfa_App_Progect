import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

class AnimatedHapticButton extends StatefulWidget {
  const AnimatedHapticButton({
    required this.label,
    required this.icon,
    required this.onPressed,
    super.key,
    this.isPrimary = true,
    this.enabled = true,
  });

  final String label;
  final IconData icon;
  final VoidCallback onPressed;
  final bool isPrimary;
  final bool enabled;

  @override
  State<AnimatedHapticButton> createState() => _AnimatedHapticButtonState();
}

class _AnimatedHapticButtonState extends State<AnimatedHapticButton> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final background = widget.isPrimary ? colors.primary : colors.surface;
    final foreground = widget.isPrimary ? colors.onPrimary : colors.primary;
    final backgroundColor = widget.enabled
        ? background
        : colors.surfaceContainerHighest;
    final foregroundColor = widget.enabled
        ? foreground
        : colors.onSurfaceVariant;

    return Semantics(
      button: true,
      label: widget.label,
      enabled: widget.enabled,
      child: SizedBox(
        width: double.infinity,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.enabled
              ? () {
                  HapticFeedback.selectionClick();
                  widget.onPressed();
                }
              : null,
          onTapDown: widget.enabled
              ? (_) => setState(() => _pressed = true)
              : null,
          onTapUp: widget.enabled
              ? (_) => setState(() => _pressed = false)
              : null,
          onTapCancel: widget.enabled
              ? () => setState(() => _pressed = false)
              : null,
          child: AnimatedScale(
            scale: _pressed ? 0.96 : 1,
            duration: reduceMotion
                ? Duration.zero
                : const Duration(milliseconds: 90),
            curve: Curves.easeOutBack,
            child: AnimatedContainer(
              duration: reduceMotion
                  ? Duration.zero
                  : const Duration(milliseconds: 180),
              constraints: const BoxConstraints(minHeight: 56),
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
              decoration: BoxDecoration(
                color: backgroundColor,
                borderRadius: BorderRadius.circular(18),
                border: widget.isPrimary
                    ? null
                    : Border.all(color: colors.outlineVariant),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(widget.icon, size: 22, color: foregroundColor),
                  const SizedBox(width: 10),
                  Flexible(
                    child: Text(
                      widget.label,
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.labelLarge
                          ?.copyWith(color: foregroundColor),
                    ),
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
