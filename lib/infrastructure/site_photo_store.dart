import 'dart:convert';
import 'dart:typed_data';

import '../domain/pricing/pricing_access.dart';
import '../domain/site/site_photo.dart';
import 'keep_failed.dart';
import 'site_photo_box.dart';

/// Keeps the photographs of the places designs are for, on the device.
///
/// **Beside the designs, never in them**, as a price is: a photograph and
/// what is marked on it change nothing in a design's own record. They are
/// kept in a [SitePhotoBox] of their own, because a photograph is a hundred
/// times the size of a design and the store the designs are in holds only a
/// few megabytes.
///
/// They stay on this device: they are not part of what an account sends or
/// brings down, and signing out does not clear them.
class SitePhotoStore {
  final SitePhotoBox box;

  SitePhotoStore({SitePhotoBox? box}) : box = box ?? openSitePhotoBox();

  /// The photographs kept for [designId], the oldest first. One whose
  /// record cannot be read is passed over, and stays where it is.
  Future<List<SitePhoto>> of(String designId, {required Authority by}) async {
    by.require(Capability.designsView);
    final found = <SitePhoto>[];
    for (final text in await box.records()) {
      try {
        final photo = SitePhoto.fromJson(jsonDecode(text));
        if (photo != null && photo.designId == designId) found.add(photo);
      } on FormatException {
        continue;
      }
    }
    return found..sort((a, b) {
      final when = a.takenAt.compareTo(b.takenAt);
      return when != 0 ? when : a.id.compareTo(b.id);
    });
  }

  /// The picture itself, as it was taken, or null where it is gone.
  Future<Uint8List?> picture(String id, {required Authority by}) {
    by.require(Capability.designsView);
    return box.picture(id);
  }

  /// Keeps a photograph just taken, with its [picture].
  Future<void> add(
    SitePhoto photo,
    Uint8List picture, {
    required Authority by,
  }) async {
    by.require(Capability.designsEdit);
    if (!await box.put(photo.id, jsonEncode(photo.toJson()), picture)) {
      throw KeepFailed('site photo ${photo.id}');
    }
  }

  /// Keeps what is marked on a photograph already kept.
  Future<void> save(SitePhoto photo, {required Authority by}) async {
    by.require(Capability.designsEdit);
    if (!await box.put(photo.id, jsonEncode(photo.toJson()))) {
      throw KeepFailed('site photo ${photo.id}');
    }
  }

  /// Takes one photograph off the device.
  Future<void> discard(String id, {required Authority by}) async {
    by.require(Capability.designsEdit);
    await box.discard(id);
  }

  /// Takes a deleted design's photographs with it.
  Future<void> discardOf(String designId, {required Authority by}) async {
    by.require(Capability.designsDelete);
    for (final photo in await of(designId, by: by)) {
      await box.discard(photo.id);
    }
  }
}
