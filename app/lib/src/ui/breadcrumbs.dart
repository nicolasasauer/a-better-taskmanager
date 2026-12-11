import 'package:material_ui/material_ui.dart';

import 'app_theme.dart';
import 'design.dart';

/// One step of the path shown in the header ("Overview / CPU / firefox.exe").
@immutable
class Crumb {
  const Crumb(this.label, {this.onTap});

  final String label;

  /// Goes back to this step; null for the step you are on.
  final VoidCallback? onTap;

  @override
  bool operator ==(Object other) =>
      other is Crumb && other.label == label && other.onTap == onTap;

  @override
  int get hashCode => Object.hash(label, onTap);
}

/// The steps a page has opened below itself (a focus view, a process …).
/// The frame shows them after the page's name; pages set them with
/// [Breadcrumbs.of].
class Breadcrumbs extends InheritedNotifier<ValueNotifier<List<Crumb>>> {
  const Breadcrumbs({
    super.key,
    required ValueNotifier<List<Crumb>> trail,
    required super.child,
  }) : super(notifier: trail);

  static ValueNotifier<List<Crumb>>? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<Breadcrumbs>()?.notifier;
}

/// The path as a row: earlier steps muted and clickable, the last one bold.
class BreadcrumbBar extends StatelessWidget {
  const BreadcrumbBar({super.key, required this.crumbs});

  final List<Crumb> crumbs;

  @override
  Widget build(BuildContext context) {
    final tokens = AppTokens.of(context);
    final text = Theme.of(context).textTheme.titleSmall;
    final children = <Widget>[];
    for (final (i, crumb) in crumbs.indexed) {
      final last = i == crumbs.length - 1;
      if (i > 0) {
        children.add(
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: Space.iconGap),
            child: Text('/', style: text?.copyWith(color: tokens.muted)),
          ),
        );
      }
      final label = Text(
        crumb.label,
        key: Key('crumb-$i'),
        overflow: TextOverflow.ellipsis,
        style: last
            ? text
            : text?.copyWith(color: tokens.muted, fontWeight: FontWeight.w500),
      );
      children.add(
        Flexible(
          child: crumb.onTap == null || last
              ? label
              : InkWell(
                  borderRadius: Radii.small,
                  onTap: crumb.onTap,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: Space.xxs,
                      vertical: Space.xs,
                    ),
                    child: label,
                  ),
                ),
        ),
      );
    }
    return Semantics(
      container: true,
      child: Row(mainAxisSize: MainAxisSize.min, children: children),
    );
  }
}
