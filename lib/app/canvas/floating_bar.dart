import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// A small bar laid over a view: the controls on the model, the drawing and
/// the technical drawing all stand on one of these, so they look like one
/// set of tools floating over the work rather than boxes stuck on it.
///
/// Rounded, a hair of an edge and one soft shadow — no blur behind it, which
/// a phone would have to work out again for every frame the model turns.
class FloatingBar extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;

  const FloatingBar({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(3),
  });

  static const radius = 16.0;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        boxShadow: [
          BoxShadow(
            color: palette.shadow.withValues(alpha: palette.isDark ? 0.5 : 0.1),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: Material(
        color: palette.surface.withValues(alpha: 0.96),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radius),
          side: BorderSide(color: palette.hairline),
        ),
        clipBehavior: Clip.antiAlias,
        child: Padding(padding: padding, child: child),
      ),
    );
  }
}
