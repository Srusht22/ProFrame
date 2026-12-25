import 'dart:async';
import 'dart:js_interop';
import 'dart:ui' as ui;
import 'dart:ui_web' as ui_web;

import 'package:flutter/foundation.dart';
import 'package:web/web.dart' as web;

import 'studio_mesh.dart';
import 'studio_stage.dart';

@JS('proframeStudio')
external _Studio? get _studio;

extension type _Studio(JSObject _) implements JSObject {
  external _Stage? make();
}

extension type _Stage(JSObject _) implements JSObject {
  external bool get lost;
  external web.OffscreenCanvas get canvas;
  external void setMesh(
    JSFloat32Array vertices,
    JSUint32Array solid,
    JSUint32Array glass,
    JSFloat32Array edges,
    JSFloat32Array bounds,
    bool hasFrosted,
    double span,
  );
  external void draw(_Eye eye, _Look look, int width, int height, int have);
  external void show();
}

extension type _Eye._(JSObject _) implements JSObject {
  external factory _Eye({
    JSArray<JSNumber> centre,
    double yaw,
    double pitch,
    double eye,
    double zoom,
    double scale,
    bool perspective,
  });
}

extension type _Look._(JSObject _) implements JSObject {
  external factory _Look({
    bool night,
    bool noFloor,
    bool grid,
    bool clay,
    double lines,
    bool quick,
  });
}

Future<StudioStage?> openStage() async {
  try {
    if (_studio == null) {
      final loaded = Completer<void>();
      final script = web.HTMLScriptElement()
        ..src = 'studio/studio.js'
        ..onload = ((web.Event _) => loaded.complete()).toJS
        ..onerror = ((JSAny? _) {
          if (!loaded.isCompleted) loaded.completeError('not loaded');
        }).toJS;
      web.document.head!.append(script);
      await loaded.future;
    }
    final stage = _studio?.make();
    return stage == null ? null : _WebStage(stage);
  } on Object catch (error) {
    debugPrint('The model is painted: the graphics chip is not there. $error');
    return null;
  }
}

class _WebStage implements StudioStage {
  final _Stage _stage;
  bool _failed = false;

  _WebStage(this._stage);

  @override
  bool get isWorking => !_failed && !_stage.lost;

  @override
  void show(StudioMesh mesh, double span, {required bool withEdges}) {
    _stage.setMesh(
      mesh.vertices.toJS,
      mesh.solid.toJS,
      mesh.glass.toJS,
      (withEdges ? mesh.edges : Float32List(0)).toJS,
      mesh.bounds.toJS,
      mesh.hasFrosted,
      span,
    );
  }

  @override
  Future<ui.Image?> draw(
    StudioShot shot, {
    required int have,
    int more = 1,
    bool quick = false,
  }) async {
    if (!isWorking) return null;
    try {
      final eye = shot.eye;
      final from = _Eye(
        centre: [
          eye.centre.x.toJS,
          (-eye.centre.y).toJS,
          eye.centre.z.toJS,
        ].toJS,
        yaw: shot.yawDegrees,
        pitch: shot.pitchDegrees,
        eye: eye.eyeDistance,
        zoom: eye.zoom,
        scale: shot.pixelsPerMm,
        perspective: eye.isPerspective,
      );
      for (var i = 0; i < more; i++) {
        _stage.draw(
          from,
          _Look(
            night: shot.night,
            noFloor: !shot.floor,
            grid: shot.grid,
            clay: shot.clay,
            lines: shot.lines,
            quick: quick,
          ),
          shot.width,
          shot.height,
          have + i,
        );
      }
      _stage.show();
      // Handed over whole, without a copy, where the browser can.
      final canvas = _stage.canvas;
      final own = canvas.isA<web.OffscreenCanvas>();
      return await ui_web.createImageFromTextureSource(
        own ? canvas.transferToImageBitmap() : canvas,
        width: shot.width,
        height: shot.height,
        transferOwnership: own,
      );
    } on Object catch (error) {
      debugPrint('The graphics chip stopped: $error');
      _failed = true;
      return null;
    }
  }
}
