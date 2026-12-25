import 'package:flutter/material.dart';

import '../../domain/model/design.dart';
import '../../domain/solid/camera.dart';
import '../../domain/solid/mesh.dart';
import '../canvas/floating_bar.dart';
import '../l10n/l10n.dart';
import '../theme/app_theme.dart';

/// The places a design is looked at from, each one tap away: the corners a
/// showroom shows a door from, square on, from behind, from above, the
/// isometric view, and close up to its handle.
///
/// Only ways of looking; none of them touches the design.
enum Angle {
  corner(Camera.presentation, Icons.view_in_ar_rounded),
  otherCorner(
    Camera(yawDegrees: -28, pitchDegrees: 10, distanceInSpans: 5),
    Icons.threed_rotation_rounded,
  ),
  front(
    Camera(yawDegrees: 0, pitchDegrees: 0, distanceInSpans: 5),
    Icons.crop_portrait_rounded,
  ),
  back(
    Camera(yawDegrees: 152, pitchDegrees: 10, distanceInSpans: 5),
    Icons.flip_rounded,
  ),
  above(
    Camera(yawDegrees: 32, pitchDegrees: 42, distanceInSpans: 5),
    Icons.south_east_rounded,
  ),
  isometric(
    Camera(
      yawDegrees: 45,
      pitchDegrees: 35.264,
      projection: Projection.parallel,
    ),
    Icons.grid_goldenratio_rounded,
  ),
  handle(
    Camera(yawDegrees: 24, pitchDegrees: 12, distanceInSpans: 5),
    Icons.zoom_in_rounded,
  );

  final Camera from;
  final IconData icon;

  const Angle(this.from, this.icon);

  static Key keyOf(Angle a) => ValueKey('angle-${a.name}');

  String labelIn(AppLocalizations l) => switch (this) {
    corner => l.agCorner,
    otherCorner => l.agOtherCorner,
    front => l.mdFront,
    back => l.mdBack,
    above => l.agAbove,
    isometric => l.agIso,
    handle => l.agHandle,
  };

  /// The ones [design] has: a design with no handle has no close up of one.
  static List<Angle> of(Design design) => [
    for (final a in values)
      if (a != handle || design.hardware.any((h) => h.kind.isHandle)) a,
  ];

  /// Where the camera goes for this one, given how [framed] fits a view of
  /// the whole of it.
  Camera cameraFor(
    Design design,
    Mesh mesh,
    Camera now,
    Camera Function(Camera) framed,
  ) {
    // Isometric is without perspective by what it is; the rest are as the
    // user has the projection, or as things look once they leave it.
    final wasIso =
        now.projection == Projection.parallel && isometric.isAt(now);
    final to = framed(
      from.copyWith(
        projection: this == isometric
            ? Projection.parallel
            : wasIso
            ? Projection.perspective
            : now.projection,
      ),
    );
    if (this != handle) return to;

    final ids = {
      for (final h in design.hardware)
        if (h.kind.isHandle) h.id,
    };
    // The first of them, on the side that is looked at.
    String? which;
    final at = <Vec3>[];
    for (final facet in mesh.facets) {
      if (!ids.contains(facet.elementId)) continue;
      which ??= facet.elementId;
      if (facet.elementId == which) at.addAll(facet.corners);
    }
    if (at.isEmpty) return to;
    double least(double Function(Vec3) of) =>
        at.map(of).reduce((a, b) => a < b ? a : b);
    double most(double Function(Vec3) of) =>
        at.map(of).reduce((a, b) => a > b ? a : b);
    final low = Vec3(
      least((p) => p.x),
      least((p) => p.y),
      least((p) => p.z),
    );
    final high = Vec3(most((p) => p.x), most((p) => p.y), most((p) => p.z));
    // Room round it for some of the leaf it is on.
    final tall = (high.y - low.y).clamp(220.0, 1400.0) * 2;
    return to.copyWith(
      zoom: Camera.viewSpan(mesh) / tall,
      target: (low + high) * 0.5 - mesh.centre,
    );
  }

  /// Whether [camera] is looking from here now.
  bool isAt(Camera camera) =>
      (camera.yawDegrees - from.yawDegrees).abs() < 0.5 &&
      (camera.pitchDegrees - from.pitchDegrees).abs() < 0.5;
}

/// The button that opens them, and the list it opens: named, with the one
/// the model is seen from now ticked.
class AnglesButton extends StatelessWidget {
  final Design design;
  final Camera camera;
  final ValueChanged<Angle> onLook;

  const AnglesButton({
    super.key,
    required this.design,
    required this.camera,
    required this.onLook,
  });

  static const buttonKey = ValueKey('angles');

  static const _named = TextStyle(
    fontFamily: AppTheme.fontFamily,
    fontFamilyFallback: AppTheme.fontFallback,
    fontSize: 12.5,
    fontWeight: FontWeight.w600,
  );

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final palette = context.palette;
    final all = Angle.of(design);
    return LayoutBuilder(
      builder: (context, constraints) {
        // Side by side where there is room for every one by name, measured
        // from the names as they are written.
        final scaler = MediaQuery.textScalerOf(context);
        final style = DefaultTextStyle.of(context).style.merge(_named);
        var wide = 8.0;
        for (final a in all) {
          final name = TextPainter(
            text: TextSpan(text: a.labelIn(l), style: style),
            textDirection: Directionality.of(context),
            textScaler: scaler,
          )..layout();
          wide += name.width + 23;
          name.dispose();
        }
        if (constraints.maxWidth >= wide) {
          return FloatingBar(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final a in all)
                  InkWell(
                    key: Angle.keyOf(a),
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => onLook(a),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 11,
                        vertical: 9,
                      ),
                      decoration: BoxDecoration(
                        color: a.isAt(camera)
                            ? palette.primary.withValues(alpha: 0.12)
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        a.labelIn(l),
                        style: _named.copyWith(
                          color: a.isAt(camera)
                              ? palette.primary
                              : palette.muted,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          );
        }
        return FloatingBar(
          child: PopupMenuButton<Angle>(
            key: buttonKey,
            tooltip: l.agAngle,
            position: PopupMenuPosition.over,
            onSelected: onLook,
            itemBuilder: (context) => [
              for (final a in all)
                PopupMenuItem(
                  key: Angle.keyOf(a),
                  value: a,
                  child: Row(
                    children: [
                      Icon(a.icon, size: 20, color: palette.primary),
                      const SizedBox(width: 12),
                      Expanded(child: Text(a.labelIn(l))),
                      if (a.isAt(camera))
                        Icon(
                          Icons.check_rounded,
                          size: 18,
                          color: palette.primary,
                        ),
                    ],
                  ),
                ),
            ],
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.view_in_ar_rounded,
                    size: 19,
                    color: palette.primary,
                  ),
                  const SizedBox(width: 7),
                  Flexible(
                    child: Text(
                      l.agAngle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: palette.primary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
