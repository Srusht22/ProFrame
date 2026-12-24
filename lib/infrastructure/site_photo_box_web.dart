import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

import 'site_photo_box.dart';

SitePhotoBox open() => BrowserSitePhotoBox();

/// Photographs in the browser's own database, which holds hundreds of
/// megabytes where the storage the designs are in holds five.
class BrowserSitePhotoBox implements SitePhotoBox {
  static const _name = 'proframe-site-photos';
  static const _records = 'records';
  static const _pictures = 'pictures';

  Future<web.IDBDatabase>? _open;

  Future<web.IDBDatabase> get _database => _open ??= _opened();

  Future<web.IDBDatabase> _opened() async {
    final asked = web.window.indexedDB.open(_name, 1);
    asked.onupgradeneeded = ((web.Event _) {
      final made = asked.result! as web.IDBDatabase;
      made.createObjectStore(_records);
      made.createObjectStore(_pictures);
    }).toJS;
    try {
      return (await _done(asked))! as web.IDBDatabase;
    } on Object {
      // Asked for again the next time, rather than failed for good.
      _open = null;
      rethrow;
    }
  }

  static Future<JSAny?> _done(web.IDBRequest request) {
    final done = Completer<JSAny?>();
    request
      ..onsuccess = ((web.Event _) => done.complete(request.result)).toJS
      ..onerror = ((web.Event _) {
        if (!done.isCompleted) {
          done.completeError(StateError('${request.error?.message}'));
        }
      }).toJS;
    return done.future;
  }

  static Future<bool> _kept(web.IDBTransaction work) {
    final done = Completer<bool>();
    void say(bool kept) {
      if (!done.isCompleted) done.complete(kept);
    }

    work
      ..oncomplete = ((web.Event _) => say(true)).toJS
      ..onerror = ((web.Event _) => say(false)).toJS
      ..onabort = ((web.Event _) => say(false)).toJS;
    return done.future;
  }

  @override
  Future<List<String>> records() async {
    final work = (await _database).transaction(_records.toJS, 'readonly');
    final all = await _done(work.objectStore(_records).getAll());
    return [
      for (final text in (all! as JSArray<JSAny?>).toDart)
        if (text.isA<JSString>()) (text! as JSString).toDart,
    ];
  }

  @override
  Future<Uint8List?> picture(String id) async {
    final work = (await _database).transaction(_pictures.toJS, 'readonly');
    final kept = await _done(work.objectStore(_pictures).get(id.toJS));
    return kept.isA<JSUint8Array>() ? (kept! as JSUint8Array).toDart : null;
  }

  @override
  Future<bool> put(String id, String record, [Uint8List? picture]) async {
    try {
      final work = (await _database).transaction(
        [_records.toJS, _pictures.toJS].toJS,
        'readwrite',
      );
      final kept = _kept(work);
      work.objectStore(_records).put(record.toJS, id.toJS);
      if (picture != null) {
        work.objectStore(_pictures).put(picture.toJS, id.toJS);
        // Asks the browser not to clear them when it is short of room.
        unawaited(
          web.window.navigator.storage.persist().toDart.then(
            (_) {},
            onError: (_) {},
          ),
        );
      }
      return await kept;
    } on Object {
      return false;
    }
  }

  @override
  Future<void> discard(String id) async {
    final work = (await _database).transaction(
      [_records.toJS, _pictures.toJS].toJS,
      'readwrite',
    );
    final done = _kept(work);
    work.objectStore(_records).delete(id.toJS);
    work.objectStore(_pictures).delete(id.toJS);
    await done;
  }
}
