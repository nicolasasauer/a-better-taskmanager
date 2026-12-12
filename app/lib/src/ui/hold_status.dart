import 'package:material_ui/material_ui.dart';

import 'design.dart';

/// The one status line of every view that holds still under the mouse:
/// "Live" with a live icon, or what holds still since when with a mouse
/// icon. Always there in the same place, so nothing moves when it changes.
class HoldStatus extends StatelessWidget {
  const HoldStatus({
    super.key,
    required this.held,
    required this.heldText,
    required this.liveText,
    this.heldKey,
    this.tooltip,
    this.maxLines = 2,
  });

  final bool held;

  /// Says what holds still, since when and why.
  final String heldText;
  final String liveText;

  /// Marks the text while held.
  final Key? heldKey;

  /// More about holding still, on hover.
  final String? tooltip;
  final int maxLines;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final line = Row(
      children: [
        Icon(
          held ? Icons.mouse_outlined : Icons.sensors,
          size: 18,
          color: theme.colorScheme.onSurfaceVariant,
        ),
        const SizedBox(width: Space.iconGap),
        Expanded(
          child: Text(
            held ? heldText : liveText,
            key: held ? heldKey : null,
            style: theme.textTheme.bodySmall,
            maxLines: maxLines,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
    final tooltip = this.tooltip;
    return tooltip == null ? line : Tooltip(message: tooltip, child: line);
  }
}
