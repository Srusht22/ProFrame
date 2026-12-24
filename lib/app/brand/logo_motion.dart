import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Where the moving parts of the emblem are, as the parts of the launch
/// play. Pure geometry, so the motion can be held to being physically right:
/// the door turns about its hinge and the sliding panel only runs along its
/// track.
abstract final class LaunchMotion {
  /// How far the door opens at its widest, and where it comes to rest.
  static const doorWidest = 56 * math.pi / 180;
  static const doorResting = 36 * math.pi / 180;

  /// How far the door is turned, [t] of the way through the working part.
  static double doorAngle(double t) {
    if (t <= 0) return 0;
    if (t < 0.45) {
      return doorWidest * Curves.easeInOutCubic.transform(t / 0.45);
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
  /// the hinge and, going away, looks shorter.
  static List<Offset> doorLeaf({
    required double hingeX,
    required double top,
    required double bottom,
    required double width,
    required double angle,
    required double viewer,
  }) {
    final across = width * math.cos(angle);
    final away = width * math.sin(angle);
    final shrink = viewer / (viewer + away);
    final middle = (top + bottom) / 2;
    final half = (bottom - top) / 2 * shrink;
    final free = hingeX + across * shrink;
    return [
      Offset(hingeX, top),
      Offset(free, middle - half),
      Offset(free, middle + half),
      Offset(hingeX, bottom),
    ];
  }

  /// How far along its track the sliding panel comes to rest, as a share
  /// of the whole run: past half, so the finished mark still shows two
  /// panels overlapping — which is what says *sliding* — and no empty slot.
  static const slideResting = 0.55;

  /// How far the sliding panel has run along its track, as a share of the
  /// distance it could run, [t] of the way through the working part. One
  /// way only, easing to a stop: it settles, it does not bounce back.
  static double slide(double t) =>
      slideResting *
      Curves.easeInOutCubic.transform(((t - 0.1) / 0.8).clamp(0.0, 1.0));

  /// How far the window's sash tips in at its widest.
  static const windowWidest = 24 * math.pi / 180;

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

  /// The window's sash tipped in by [angle] about its bottom edge — the way
  /// a tilting sash opens — seen in perspective from [viewer] away. The
  /// bottom edge never moves; the top comes away into the room, so it
  /// drops and looks narrower. Corners: top left, top right, bottom right,
  /// bottom left.
  static List<Offset> windowSash(Rect sash, double angle, double viewer) {
    final height = sash.height;
    final away = height * math.sin(angle);
    final shrink = viewer / (viewer + away);
    final top = sash.bottom - height * math.cos(angle) * shrink;
    final half = sash.width / 2 * shrink;
    final middle = sash.center.dx;
    return [
      Offset(middle - half, top),
      Offset(middle + half, top),
      sash.bottomRight,
      sash.bottomLeft,
    ];
  }

  /// Where the light is across the window's glass, from before its near
  /// edge (below 0) to past its far one (above 1). It passes once the sash
  /// has shut again.
  static double sweep(double t) =>
      -0.4 +
      1.8 * Curves.easeInOut.transform(((t - 0.62) / 0.36).clamp(0.0, 1.0));
}
