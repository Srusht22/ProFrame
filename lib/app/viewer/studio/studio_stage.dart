import 'dart:ui' as ui;

import '../../../domain/solid/camera.dart';
import 'studio_mesh.dart';
import 'studio_stage_none.dart'
    if (dart.library.js_interop) 'studio_stage_web.dart'
    as here;

/// How one picture of the model is asked for: from where, how big, and in
/// which of the ways of looking. A way of looking and nothing else — it
/// holds nothing of the design.
class StudioShot {
  /// The eye, as the application's own camera has it, so what is drawn and
  /// what a tap picks are the same picture.
  final EyeSpace eye;
  final double yawDegrees, pitchDegrees;

  /// Pixels of the picture to one millimetre at the point turned about.
  final double pixelsPerMm;

  /// How big the picture is, in its own pixels.
  final int width, height;

  /// The dark appearance's studio.
  final bool night;

  /// Whether the floor is shown, and whether it is squared to measure by.
  final bool floor, grid;

  /// The form alone, in one colour.
  final bool clay;

  /// How wide the form's edges are drawn, in the picture's pixels; 0 for
  /// none.
  final double lines;

  const StudioShot({
    required this.eye,
    required this.yawDegrees,
    required this.pitchDegrees,
    required this.pixelsPerMm,
    required this.width,
    required this.height,
    this.night = false,
    this.floor = true,
    this.grid = false,
    this.clay = false,
    this.lines = 0,
  });

  /// Two shots the same to look at: everything that makes the picture.
  List<Object> get _all => [
    eye.centre.x, eye.centre.y, eye.centre.z, //
    eye.zoom, eye.eyeDistance, eye.projection,
    yawDegrees, pitchDegrees, pixelsPerMm, width, height,
    night, floor, grid, clay, lines,
  ];

  bool sameAs(StudioShot? other) {
    if (other == null) return false;
    final a = _all, b = other._all;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

/// The graphics chip, and the studio in it (`web/studio/studio.js`).
abstract interface class StudioStage {
  /// How many pictures make a finished one of a model that is still: each
  /// is lit by more of the studio's light than the last.
  static const still = 16;

  /// False once the browser has taken the chip away; the model is then
  /// painted as it is where there never was one.
  bool get isWorking;

  /// The solid to draw from now on.
  void show(StudioMesh mesh, double span, {required bool withEdges});

  /// The picture of [shot], [more] sets of light added to the [have] already
  /// in it.
  Future<ui.Image?> draw(
    StudioShot shot, {
    required int have,
    int more = 1,
    bool quick = false,
  });

  /// The one there is, made ready the first time it is asked for; null
  /// where the device cannot.
  static Future<StudioStage?> open() => _open ??= here.openStage();
  static Future<StudioStage?>? _open;
}
