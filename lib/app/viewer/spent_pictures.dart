import 'dart:ui' as ui;

import 'package:flutter/scheduler.dart';

/// Pictures taken off the screen, each let go only once the screen has
/// finished with it.
///
/// **On the web the screen is painted on a thread of its own**, a frame or
/// more behind the application. A picture that came from the browser — the
/// model as the graphics chip drew it, a photograph — belongs to that thread,
/// and Flutter's web engine cannot let one go *from* it: when the
/// application's own hold on it is dropped first and the painting thread is
/// left with the last, the painting stops there and then, and with it every
/// frame after. On a quick device the painting has always finished by the
/// next frame and nothing is seen; on a busy one the screen freezes. So the
/// application's hold is the last to go: a picture is kept until a frame
/// painted without it is known to have been finished.
abstract final class SpentPictures {
  static final List<(int, ui.Image)> _kept = [];
  static bool _listening = false;

  /// How many are waiting to be let go.
  static int get waiting => _kept.length;

  /// Listens for finished frames. Called before the first picture is shown,
  /// so the frames that show it are heard of.
  static void listen() {
    if (_listening) return;
    _listening = true;
    SchedulerBinding.instance.addTimingsCallback((timings) {
      for (final frame in timings) {
        finished(frame.frameNumber);
      }
    });
  }

  /// [picture] is on the screen no longer from the next frame on.
  static void add(ui.Image? picture) {
    if (picture == null) return;
    listen();
    SchedulerBinding.instance
      ..addPostFrameCallback((_) {
        // This frame is the first without it.
        _kept.add((
          ui.PlatformDispatcher.instance.frameData.frameNumber,
          picture,
        ));
      })
      ..ensureVisualUpdate();
  }

  /// Frame [number] is finished, and so is every one before it.
  static void finished(int number) {
    _kept.removeWhere((kept) {
      final (first, picture) = kept;
      if (number < first) return false;
      picture.dispose();
      return true;
    });
  }
}
