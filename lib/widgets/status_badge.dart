import 'package:material_ui/material_ui.dart';

class StatusBadge extends StatelessWidget {
  const StatusBadge({
    required this.label,
    required this.icon,
    required this.background,
    required this.foreground,
    this.preferredLines,
    super.key,
  });

  final String label;
  final IconData icon;
  final Color background;
  final Color foreground;
  final int? preferredLines;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.labelMedium
        ?.copyWith(color: foreground);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ExcludeSemantics(child: Icon(icon, size: 18, color: foreground)),
            const SizedBox(width: 8),
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final limit = preferredLines;
                  var fits = false;
                  if (limit != null) {
                    final painter = TextPainter(
                      text: TextSpan(
                        text: label,
                        style: DefaultTextStyle.of(context).style.merge(style),
                      ),
                      textDirection: Directionality.of(context),
                      textScaler: MediaQuery.textScalerOf(context),
                      locale: Localizations.maybeLocaleOf(context),
                      maxLines: limit,
                    )..layout(maxWidth: constraints.maxWidth);
                    fits = !painter.didExceedMaxLines;
                    painter.dispose();
                  }
                  // Allow extra lines for unusually long names or accessibility text sizes.
                  return Text(
                    label,
                    style: style,
                    softWrap: true,
                    maxLines: fits ? limit : null,
                    overflow: TextOverflow.visible,
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
