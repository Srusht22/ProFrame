import 'dart:convert';
import 'dart:typed_data';

import 'package:shared_preferences/shared_preferences.dart';

import 'site_photo_box.dart';

SitePhotoBox open() => DeviceSitePhotoBox();

/// Photographs in the device's own storage, where there is no browser.
///
/// Under a prefix of their own that is not one of the application's
/// records (`proframe.`), so nothing that sends, clears or moves records
/// aside touches them.
class DeviceSitePhotoBox implements SitePhotoBox {
  static const recordPrefix = 'proframe-site.photo.v1.';
  static const picturePrefix = 'proframe-site.picture.v1.';

  @override
  Future<List<String>> records() async {
    final kept = await SharedPreferences.getInstance();
    return [
      for (final key in kept.getKeys())
        if (key.startsWith(recordPrefix)) ?kept.getString(key),
    ];
  }

  @override
  Future<Uint8List?> picture(String id) async {
    final kept = await SharedPreferences.getInstance();
    final text = kept.getString('$picturePrefix$id');
    if (text == null) return null;
    try {
      return base64Decode(text);
    } on FormatException {
      return null;
    }
  }

  @override
  Future<bool> put(String id, String record, [Uint8List? picture]) async {
    final kept = await SharedPreferences.getInstance();
    if (picture != null &&
        !await kept.setString('$picturePrefix$id', base64Encode(picture))) {
      return false;
    }
    return kept.setString('$recordPrefix$id', record);
  }

  @override
  Future<void> discard(String id) async {
    final kept = await SharedPreferences.getInstance();
    await kept.remove('$recordPrefix$id');
    await kept.remove('$picturePrefix$id');
  }
}
