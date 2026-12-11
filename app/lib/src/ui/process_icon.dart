import 'package:material_ui/material_ui.dart';

import '../model/process_icons.dart';
import 'app_theme.dart';
import 'design.dart';

/// The icon of a program, so a row is recognised at a glance. Until it is
/// loaded, or when the program has none, a neutral placeholder of the same
/// size, so nothing moves.
class ProcessIcon extends StatefulWidget {
  const ProcessIcon({
    super.key,
    required this.name,
    required this.exePath,
    this.size = 18,
  });

  final String name;
  final String? exePath;
  final double size;

  @override
  State<ProcessIcon> createState() => _ProcessIconState();
}

class _ProcessIconState extends State<ProcessIcon> {
  ProcessIconCache? _cache;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final cache = ProcessIconScope.of(context);
    if (cache != _cache) {
      _cache?.removeListener(_changed);
      _cache = cache?..addListener(_changed);
    }
    _cache?.load(widget.name, widget.exePath);
  }

  @override
  void didUpdateWidget(ProcessIcon old) {
    super.didUpdateWidget(old);
    if (old.name != widget.name || old.exePath != widget.exePath) {
      _cache?.load(widget.name, widget.exePath);
    }
  }

  @override
  void dispose() {
    _cache?.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final image = _cache?.imageFor(widget.name, widget.exePath);
    return SizedBox.square(
      dimension: widget.size,
      child: image != null
          ? Image(
              image: image,
              width: widget.size,
              height: widget.size,
              filterQuality: FilterQuality.medium,
              gaplessPlayback: true,
              excludeFromSemantics: true,
            )
          // A quiet tile instead of an outlined window, which read like an
          // empty checkbox (design review P7).
          : Center(
              child: Container(
                key: const Key('process-icon-placeholder'),
                width: widget.size * 0.8,
                height: widget.size * 0.8,
                decoration: BoxDecoration(
                  color: AppTokens.of(context).subtle,
                  borderRadius: Radii.small,
                ),
              ),
            ),
    );
  }
}
