import 'dart:typed_data';

import 'save_picture_none.dart'
    if (dart.library.js_interop) 'save_picture_web.dart'
    as here;

/// Hands a picture made here to the person at the device, as a file of
/// their own. Nothing is sent anywhere: the browser saves it where it saves
/// everything.
abstract final class SavePicture {
  static bool get isPossible => here.isPossible;

  /// Whether it was handed over.
  static bool png(Uint8List picture, String name) => here.save(picture, name);
}
