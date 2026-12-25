import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

/// The one place in the application where a photograph comes in.
///
/// It is always the user's own: taken with their camera, or picked by them
/// from their device, of the place a design is for. Nothing is bundled and
/// nothing is fetched, and what is opened here is shown on the photo screen
/// behind what the user marks on it — never where a design should be.
abstract final class SitePicture {
  /// The longest side a photograph is kept at: enough to look closely at a
  /// wall, and a few hundred kilobytes rather than ten megabytes.
  static const longest = 1600.0;

  /// [bytes] as a picture, or null where they are not one.
  static Future<ui.Image?> open(Uint8List bytes) async {
    try {
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      codec.dispose();
      return frame.image;
    } on Object {
      return null;
    }
  }
}

/// Asks the user for a photograph: with the camera, or from the pictures on
/// the device. Null where they came back without one.
typedef TakeSitePicture = Future<Uint8List?> Function({required bool camera});

/// The device's camera and pictures; a test hands its own in.
final takeSitePictureProvider = Provider<TakeSitePicture>(
  (ref) => ({required camera}) async {
    final taken = await ImagePicker().pickImage(
      source: camera ? ImageSource.camera : ImageSource.gallery,
      maxWidth: SitePicture.longest,
      maxHeight: SitePicture.longest,
      imageQuality: 82,
    );
    return taken?.readAsBytes();
  },
);
