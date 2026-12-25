import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:proframe/app/viewer/spent_pictures.dart';

// The web paints the screen on a thread of its own, behind the application,
// and stops painting for good if the last hold on a picture is let go
// there. So a picture taken off the screen is kept until a frame painted
// without it is finished — see `SpentPictures`. It froze the 3D view on a
// busy machine before.

Future<ui.Image> _picture() {
  final recorder = ui.PictureRecorder();
  Canvas(recorder).drawRect(const Rect.fromLTWH(0, 0, 4, 4), Paint());
  return recorder.endRecording().toImage(4, 4);
}

void main() {
  testWidgets('a picture is kept until a frame without it is finished', (
    tester,
  ) async {
    final picture = (await tester.runAsync(_picture))!;
    await tester.pumpWidget(RawImage(image: picture.clone()));
    final now = ui.PlatformDispatcher.instance.frameData.frameNumber;

    SpentPictures.add(picture);
    await tester.pump();
    await tester.pump();
    expect(SpentPictures.waiting, 1);
    expect(picture.debugDisposed, isFalse, reason: 'frames may still use it');

    // A frame from before it left says nothing about it.
    SpentPictures.finished(now - 1);
    expect(picture.debugDisposed, isFalse);

    SpentPictures.finished(now + 1000);
    expect(picture.debugDisposed, isTrue);
    expect(SpentPictures.waiting, 0);
    SpentPictures.add(null);
    await tester.pump();
    expect(SpentPictures.waiting, 0);
  });

  test('the model\'s pictures are never let go by any other way', () {
    final view = File('lib/app/viewer/studio/studio_view.dart')
        .readAsStringSync();
    expect(view, isNot(contains('_picture?.dispose()')));
    expect(view, isNot(contains('old.dispose()')));
    expect(RegExp(r'SpentPictures\.add\(').allMatches(view), hasLength(2));
  });
}
