import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Where the moving parts of the emblem are, as the parts of the launch
/// play. Pure geometry, so the motion can be held to being physically right:
/// the door turns about its hinge, the window tips about its foot, and the
/// calliper's jaw only runs along its beam.
abstract final class LaunchMotion {
  /// How far the door opens at its widest, and where it comes to rest.
  static const doorWidest = 56 * math.pi / 180;
  static const doorResting = 36 * math.pi / 180;

  /// How far away the door and the window are seen from.
  static const doorViewer = 230.0;

  /// How far the door is turned, [t] of the way through the working part:
  /// it stands ajar, opens wide, and comes back to where it stood.
  static double doorAngle(double t) {
    if (t <= 0) return doorResting;
    if (t < 0.45) {
      return doorResting +
          (doorWidest - doorResting) *
              Curves.easeInOutCubic.transform(t / 0.45);
    }
    final back = Curves.easeInOutCubic.transform(
      ((t - 0.45) / 0.55).clamp(0, 1),
    );
    return doorWidest + (doorResting - doorWidest) * back;
  }

  /// The door leaf turned by [angle] about its hinge edge at [hingeX],
  /// between [top] and [bottom], [width] wide — seen in perspective from
  /// [viewer] away, opening away from the viewer as a door opens into the
  /// room. The hinge edge never moves; the free edge comes round towards
  /// the hinge and, going away, looks shorter: from both its ends, or, seen
  /// from the height [eye], towards that.
  static List<Offset> doorLeaf({
    required double hingeX,
    required double top,
    required double bottom,
    required double width,
    required double angle,
    required double viewer,
    double? eye,
  }) {
    final across = width * math.cos(angle);
    final away = width * math.sin(angle);
    final shrink = viewer / (viewer + away);
    final level = eye ?? (top + bottom) / 2;
    final free = hingeX + across * shrink;
    return [
      Offset(hingeX, top),
      Offset(free, level + (top - level) * shrink),
      Offset(free, level + (bottom - level) * shrink),
      Offset(hingeX, bottom),
    ];
  }

  /// How far the calliper's jaw runs out along its beam at its widest.
  static const jawWidest = 10.0;

  /// How far out the jaw is, [t] of the way through the working part: it
  /// runs out, and closes on the door and window again. Only ever along the
  /// beam, and never past closed.
  static double jaw(double t) {
    if (t <= 0 || t >= 0.75) return 0;
    if (t < 0.35) return jawWidest * Curves.easeInOutCubic.transform(t / 0.35);
    return jawWidest * (1 - Curves.easeInOutCubic.transform((t - 0.35) / 0.4));
  }

  /// How far the window's sash tips in at its widest.
  static const windowWidest = 14 * math.pi / 180;

  /// How far the window's sash is tipped in, [t] of the way through the
  /// working part: it tilts open at the top and closes again.
  static double windowTilt(double t) {
    if (t < 0.05) return 0;
    if (t < 0.4) {
      return windowWidest * Curves.easeInOutCubic.transform((t - 0.05) / 0.35);
    }
    final back = Curves.easeInOutCubic.transform(
      ((t - 0.4) / 0.35).clamp(0, 1),
    );
    return windowWidest * (1 - back);
  }

  /// The window tipped in by [angle] about its bottom edge — the way a
  /// tilting sash opens — seen in perspective from [viewer] away. The bottom
  /// edge never moves; the top comes away into the room, so it drops and
  /// looks narrower.
  static Matrix4 windowTurn(Rect sash, double angle, double viewer) =>
      Matrix4.identity()
        ..translateByDouble(sash.center.dx, sash.bottom, 0, 1)
        ..multiply(Matrix4.identity()..setEntry(3, 2, 1 / viewer))
        ..rotateX(-angle)
        ..translateByDouble(-sash.center.dx, -sash.bottom, 0, 1);

  /// Where the light is across the window's glass, from before its near
  /// edge (below 0) to past its far one (above 1). It passes once the sash
  /// has shut again.
  static double sweep(double t) =>
      -0.4 +
      1.8 * Curves.easeInOut.transform(((t - 0.62) / 0.36).clamp(0.0, 1.0));
}
