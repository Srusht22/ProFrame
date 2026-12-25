import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import '../../../domain/solid/camera.dart';
import '../../../domain/solid/mesh.dart';
import '../spent_pictures.dart';
import '../view_mode.dart';
import 'studio_mesh.dart';
import 'studio_stage.dart';

/// The model, drawn by the graphics chip where the device has one, and by
/// [painted] where it has not — which is also what stands there for the
/// moment before the chip is ready.
///
/// While the model is being moved a picture is drawn for every frame. Once
/// it is still the same picture goes on being lit for a moment, until it is
/// finished, and then nothing more is drawn: nothing here loops.
class StudioView extends StatefulWidget {
  final Mesh mesh;
  final Camera camera;
  final ViewMode mode;
  final Size size;
  final bool night;
  final bool floor;

  /// A hand is on the model, the camera is on its way, or a leaf is moving.
  final bool moving;

  /// The model as the painter paints it.
  final CustomPainter Function() painted;

  /// What is drawn over the chip's picture — the outline of what is picked —
  /// as [Camera] sees it in that picture. Null for nothing.
  final CustomPainter? Function(Camera camera, Mesh mesh) over;

  const StudioView({
    required this.mesh,
    required this.camera,
    required this.mode,
    required this.size,
    required this.night,
    required this.floor,
    required this.moving,
    required this.painted,
    required this.over,
    super.key,
  });

  /// Whether [mode] is one the chip draws. The technical drawing is lines on
  /// paper and is painted, as the technical drawing itself is.
  static bool draws(ViewMode mode) => switch (mode) {
    ViewMode.realistic || ViewMode.material || ViewMode.shaded => true,
    ViewMode.technical || ViewMode.wireframe => false,
  };

  @override
  State<StudioView> createState() => _StudioViewState();
}

class _StudioViewState extends State<StudioView>
    with SingleTickerProviderStateMixin {
  StudioStage? _stage;
  ui.Image? _picture;
  Camera? _pictured;
  Mesh? _picturedMesh;
  ViewMode? _picturedMode;

  StudioShot? _shot;
  int _have = 0;
  bool _busy = false;
  bool _asked = false;

  static Mesh? _on;
  static bool _onEdges = false;

  /// How large the picture is while it moves, as a share of the screen's own
  /// pixels: smaller where the device cannot keep up, so turning the model
  /// stays smooth on every phone. A still picture is always whole.
  static double _quick = 1;
  Duration? _last;
  int _slow = 0, _fast = 0;

  @override
  void initState() {
    super.initState();
    SpentPictures.listen();
    StudioStage.open().then((stage) {
      if (!mounted || stage == null) return;
      setState(() => _stage = stage);
      _next();
    });
  }

  @override
  void didUpdateWidget(StudioView old) {
    super.didUpdateWidget(old);
    _next();
  }

  @override
  void dispose() {
    SpentPictures.add(_picture);
    super.dispose();
  }

  /// Turned out to be slower than painting it: this device is painted for
  /// from then on. Only a picture made while the model moves is timed, at
  /// the smallest it is ever drawn, and only a run of slow ones counts.
  static bool _tooSlow = false;
  static int _late = 0;

  /// How long a moving picture may take before it is a slow one, and how
  /// many of them in a row say the device is.
  static const _patience = Duration(milliseconds: 160);
  static const _lateRuns = 5;

  bool get _isDrawn =>
      !_tooSlow &&
      StudioView.draws(widget.mode) &&
      (_stage?.isWorking ?? false) &&
      widget.size.shortestSide > 0;

  StudioShot _wanted(double pixels) {
    final eye = widget.camera.eyeSpaceFor(widget.mesh);
    final size = widget.size;
    final ratio = widget.moving ? math.max(1.0, pixels * _quick) : pixels;
    final lines = widget.mode.drawsEdges;
    return StudioShot(
      eye: eye,
      yawDegrees: widget.camera.yawDegrees,
      pitchDegrees: widget.camera.pitchDegrees,
      pixelsPerMm:
          size.shortestSide *
          Camera.spanShare /
          Camera.viewSpan(widget.mesh) *
          ratio,
      width: math.max(1, (size.width * ratio).round()),
      height: math.max(1, (size.height * ratio).round()),
      night: widget.night,
      floor: widget.floor,
      grid: !widget.mode.castsShadows,
      clay: widget.mode == ViewMode.shaded,
      lines: lines ? 1.1 * ratio : 0,
    );
  }

  /// Draws the next picture, if there is one to draw and none being drawn.
  void _next() {
    if (_busy || _asked || !mounted || !_isDrawn) return;
    _asked = true;
    // After this frame is laid out, so a picture is asked for once a frame
    // however many things changed in it.
    SchedulerBinding.instance.addPostFrameCallback((now) {
      _asked = false;
      if (mounted) _draw(now);
    });
    SchedulerBinding.instance.ensureVisualUpdate();
  }

  Future<void> _draw(Duration now) async {
    final stage = _stage;
    if (_busy || !_isDrawn || stage == null) return;
    // No finer than two and a half to one: past that the eye cannot tell
    // and the chip draws it for nothing.
    final pixels = math.min(2.5, MediaQuery.devicePixelRatioOf(context));
    final edges = widget.mode.drawsEdges;
    final fresh = !identical(_on, widget.mesh) || (edges && !_onEdges);
    final shot = _wanted(pixels);
    final same = !fresh && shot.sameAs(_shot);
    if (same && _have >= StudioStage.still && _picture != null) return;

    _busy = true;
    if (widget.moving) _pace(now);
    _last = now;
    if (fresh) {
      stage.show(
        StudioMesh.of(widget.mesh),
        widget.mesh.span,
        withEdges: edges,
      );
      _on = widget.mesh;
      _onEdges = edges;
    }
    if (!same) _have = 0;
    _shot = shot;
    final camera = widget.camera, mesh = widget.mesh, mode = widget.mode;
    final more = widget.moving || _have == 0 ? 1 : 3;
    final timed = Stopwatch()..start();
    final wasMoving = widget.moving;
    final picture = await stage.draw(
      shot,
      have: _have,
      more: math.min(more, StudioStage.still - math.min(_have, 15)),
      quick: widget.moving,
    );
    _busy = false;
    if (wasMoving) {
      _late = timed.elapsed > _patience ? _late + 1 : 0;
      if (_late >= _lateRuns) _tooSlow = true;
    }
    if (!mounted) {
      picture?.dispose();
      return;
    }
    if (picture == null) {
      setState(() {});
      return;
    }
    _have += more;
    final old = _picture;
    setState(() {
      _picture = picture;
      _pictured = camera;
      _picturedMesh = mesh;
      _picturedMode = mode;
    });
    SpentPictures.add(old);
    _next();
  }

  /// Keeps moving pictures coming as fast as the screen shows them.
  void _pace(Duration now) {
    final last = _last;
    if (last == null) return;
    final took = (now - last).inMilliseconds;
    if (took > 200) return;
    if (took > 26) {
      _fast = 0;
      if (++_slow >= 4) {
        _quick = math.max(0.4, _quick * 0.8);
        _slow = 0;
      }
    } else {
      _slow = 0;
      if (++_fast >= 90 && _quick < 1) {
        _quick = math.min(1, _quick * 1.15);
        _fast = 0;
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final picture = _picture;
    if (!_isDrawn || picture == null || _picturedMode != widget.mode) {
      // Kept to its own view: close up, the model is larger than it.
      return ClipRect(
        child: CustomPaint(size: widget.size, painter: widget.painted()),
      );
    }
    return ClipRect(
      child: CustomPaint(
        size: widget.size,
        painter: _PicturePainter(picture),
        foregroundPainter: widget.over(_pictured!, _picturedMesh!),
      ),
    );
  }
}

class _PicturePainter extends CustomPainter {
  final ui.Image picture;
  const _PicturePainter(this.picture);

  @override
  void paint(Canvas canvas, Size size) => canvas.drawImageRect(
    picture,
    Offset.zero & Size(picture.width.toDouble(), picture.height.toDouble()),
    Offset.zero & size,
    Paint()..filterQuality = FilterQuality.medium,
  );

  @override
  bool shouldRepaint(_PicturePainter old) => old.picture != picture;
}
