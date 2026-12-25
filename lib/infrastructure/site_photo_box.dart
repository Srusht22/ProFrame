import 'dart:typed_data';

import 'site_photo_box_device.dart'
    if (dart.library.js_interop) 'site_photo_box_web.dart'
    as platform;

/// Where photographs are kept: a record in words and a picture in bytes for
/// each, under its id. The browser's own database on the web, and the
/// device's storage elsewhere.
abstract interface class SitePhotoBox {
  /// Every record kept, in no order.
  Future<List<String>> records();

  /// The picture kept as [id], or null.
  Future<Uint8List?> picture(String id);

  /// Keeps [record] as [id], and [picture] with it where one is given — both
  /// or neither. False where the device did not keep them.
  Future<bool> put(String id, String record, [Uint8List? picture]);

  Future<void> discard(String id);
}

/// The one for the device the application is on.
SitePhotoBox openSitePhotoBox() => platform.open();
