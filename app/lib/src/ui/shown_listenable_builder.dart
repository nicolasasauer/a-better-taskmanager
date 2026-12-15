import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

/// How many dialogs are open, as [DialogObserver] counts them.
final ValueNotifier<int> openDialogs = ValueNotifier(0);

/// Counts the dialogs open in a navigator into [openDialogs]. Menus don't
/// count: the list under a row menu stays live.
class DialogObserver extends NavigatorObserver {
  void _count(Route<dynamic>? route, int by) {
    if (route is RawDialogRoute) {
      openDialogs.value = math.max(0, openDialogs.value + by);
    }
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _count(route, 1);

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _count(route, -1);

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _count(route, -1);

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    _count(oldRoute, -1);
    _count(newRoute, 1);
  }
}

/// Like [ListenableBuilder], but rebuilds only while what it builds is seen:
/// on a page that isn't shown ([TickerMode] off), or under a dialog, it lets
/// [listenable] pass. It catches up as soon as it is seen again.
///
/// The process list and the live panel, rebuilt and laid out anew with every
/// sample behind the comparison, cost a long frame each time, which made the
/// comparison's charts stutter.
class ShownListenableBuilder extends StatefulWidget {
  const ShownListenableBuilder({
    super.key,
    required this.listenable,
    required this.builder,
  });

  final Listenable listenable;
  final WidgetBuilder builder;

  @override
  State<ShownListenableBuilder> createState() => _ShownListenableBuilderState();
}

class _ShownListenableBuilderState extends State<ShownListenableBuilder> {
  bool _shown = true;

  @override
  void initState() {
    super.initState();
    widget.listenable.addListener(_changed);
    openDialogs.addListener(_dialogs);
  }

  void _dialogs() {
    if (mounted) setState(() {});
  }

  @override
  void didUpdateWidget(ShownListenableBuilder old) {
    super.didUpdateWidget(old);
    if (old.listenable != widget.listenable) {
      old.listenable.removeListener(_changed);
      widget.listenable.addListener(_changed);
    }
  }

  @override
  void dispose() {
    widget.listenable.removeListener(_changed);
    openDialogs.removeListener(_dialogs);
    super.dispose();
  }

  void _changed() {
    if (_shown) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    // Both are dependencies: seen again, this builds again.
    final covered =
        openDialogs.value > 0 && !(ModalRoute.isCurrentOf(context) ?? true);
    _shown = TickerMode.valuesOf(context).enabled && !covered;
    return widget.builder(context);
  }
}
