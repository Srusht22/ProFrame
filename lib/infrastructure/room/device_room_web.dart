import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';
import 'package:shared_preferences_platform_interface/types.dart';
import 'package:web/web.dart' as web;

/// Said in the small storage once its records are in the database, so that a
/// day the database will not open is known for what it is.
const _movedKey = 'proframe.moved-to-database';

Future<void> open() async {
  final small = SharedPreferencesStorePlatform.instance;
  for (var attempt = 0; attempt < 3; attempt++) {
    try {
      final room = await DatabasePreferences.open();
      await room._moveIn(web.window.localStorage);
      SharedPreferencesStorePlatform.instance = room;
      return;
    } on Object catch (e) {
      debugPrint('ProFrame: the browser\'s database did not open: $e');
      await Future<void>.delayed(const Duration(milliseconds: 150));
    }
  }
  // No database — some browsers have none in a private window. Where the
  // records were never moved, the small storage is where they are, and goes
  // on being used. Where they were, what is in it is old: it is shown, and
  // nothing is written there as though it were kept.
  if (web.window.localStorage.getItem(_movedKey) != null) {
    SharedPreferencesStorePlatform.instance = _OnlyToLookAt(small);
  }
}

/// The device's records in the browser's database (IndexedDB), one entry a
/// key, each written as the small storage wrote it: the value as JSON.
class DatabasePreferences extends SharedPreferencesStorePlatform {
  static const _name = 'proframe-records';
  static const _entries = 'entries';
  static const _prefix = 'flutter.';

  /// Beside the records, never one of them: it has no prefix.
  static const _movedIn = 'moved-in';

  web.IDBDatabase _database;
  DatabasePreferences._(this._database);

  static Future<DatabasePreferences> open() async =>
      DatabasePreferences._(await _opened());

  static Future<web.IDBDatabase> _opened() async {
    final asked = web.window.indexedDB.open(_name, 1);
    asked.onupgradeneeded = ((web.Event _) {
      (asked.result! as web.IDBDatabase).createObjectStore(_entries);
    }).toJS;
    final database = (await _done(asked))! as web.IDBDatabase;
    // Another tab on a later version may need to change it: let go, rather
    // than hold that tab up.
    database.onversionchange = ((web.Event _) => database.close()).toJS;
    return database;
  }

  /// The last write asked for each key, so one tried again never lands on
  /// top of a later one.
  final _turn = <String, int>{};

  /// [change] made to [key], and whether the database has it. A phone may
  /// close the database behind an application left in the background, so one
  /// that fails is opened afresh and tried once more — unless something
  /// later has been asked for the same key meanwhile.
  Future<bool> _change(
    String key,
    void Function(web.IDBObjectStore entries) change,
  ) async {
    final turn = _turn[key] = (_turn[key] ?? 0) + 1;
    Future<bool> once() {
      final work = _work('readwrite');
      final kept = _kept(work);
      change(work.objectStore(_entries));
      return kept;
    }

    try {
      if (await once()) return true;
    } on Object catch (e) {
      debugPrint('ProFrame: $key was not kept the first time: $e');
    }
    if (_turn[key] != turn) return true;
    try {
      _database = await _opened();
      if (_turn[key] != turn) return true;
      return await once();
    } on Object catch (e) {
      debugPrint('ProFrame: $key was not kept: $e');
      return false;
    }
  }

  static Future<JSAny?> _done(web.IDBRequest request) {
    final done = Completer<JSAny?>();
    request
      ..onsuccess = ((web.Event _) {
        if (!done.isCompleted) done.complete(request.result);
      }).toJS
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

  web.IDBTransaction _work(String mode) =>
      _database.transaction(_entries.toJS, mode);

  /// What an earlier version kept in the small storage, brought in — once,
  /// all of it or none. It is left where it was as well, so going back to
  /// that version finds the records as they were on the day of the move.
  Future<void> _moveIn(web.Storage small) async {
    final asked = _work('readonly').objectStore(_entries).get(_movedIn.toJS);
    if ((await _done(asked)).isDefinedAndNotNull) return;
    final work = _work('readwrite');
    final entries = work.objectStore(_entries);
    for (var i = 0; i < small.length; i++) {
      final key = small.key(i);
      if (key == null || !key.startsWith(_prefix)) continue;
      final value = small.getItem(key);
      if (value != null) entries.put(value.toJS, key.toJS);
    }
    entries.put(DateTime.now().toIso8601String().toJS, _movedIn.toJS);
    if (!await _kept(work)) throw StateError('the records were not moved in');
    try {
      small.setItem(_movedKey, 'yes');
    } on Object {
      // The small storage is full, which is why they were moved.
    }
  }

  bool _asked = false;

  /// Asks the browser, once, not to clear the records when it is short of
  /// room.
  void _askToStay() {
    if (_asked) return;
    _asked = true;
    unawaited(
      web.window.navigator.storage.persist().toDart.then(
        (_) {},
        onError: (_) {},
      ),
    );
  }

  @override
  Future<bool> setValue(String valueType, String key, Object value) async {
    _askToStay();
    final text = jsonEncode(value);
    _alsoSmall(key, text);
    return _change(key, (entries) => entries.put(text.toJS, key.toJS));
  }

  /// What the page itself reads before the application is there: whether the
  /// welcome has been shown (`web/index.html`). Only that; a record never
  /// goes back to the small storage.
  void _alsoSmall(String key, String text) {
    if (key != '${_prefix}proframe.welcomed') return;
    try {
      web.window.localStorage.setItem(key, text);
    } on Object {
      return;
    }
  }

  /// Taken away from both, so what the user deletes is not left behind in
  /// the copy an earlier version made.
  @override
  Future<bool> remove(String key) async {
    web.window.localStorage.removeItem(key);
    return _change(key, (entries) => entries.delete(key.toJS));
  }

  @override
  Future<Map<String, Object>> getAllWithParameters(
    GetAllParameters parameters,
  ) async {
    final filter = parameters.filter;
    final entries = _work('readonly').objectStore(_entries);
    // Asked in one transaction, so the two lists are of the same entries.
    final answers = await Future.wait([
      _done(entries.getAllKeys()),
      _done(entries.getAll()),
    ]);
    final keys = (answers[0]! as JSArray<JSAny?>).toDart;
    final values = (answers[1]! as JSArray<JSAny?>).toDart;
    final all = <String, Object>{};
    for (var i = 0; i < keys.length; i++) {
      if (!keys[i].isA<JSString>() || !values[i].isA<JSString>()) continue;
      final key = (keys[i]! as JSString).toDart;
      if (!key.startsWith(filter.prefix)) continue;
      if (filter.allowList?.contains(key) == false) continue;
      final value = _read((values[i]! as JSString).toDart);
      if (value != null) all[key] = value;
    }
    return all;
  }

  static Object? _read(String text) {
    try {
      final value = jsonDecode(text) as Object?;
      return value is List
          ? [for (final entry in value) '$entry']
          : value;
    } on FormatException {
      return null;
    }
  }

  @override
  Future<Map<String, Object>> getAll() => getAllWithParameters(
    GetAllParameters(filter: PreferencesFilter(prefix: _prefix)),
  );

  @override
  Future<bool> clearWithParameters(ClearParameters parameters) async {
    final all = await getAllWithParameters(
      GetAllParameters(filter: parameters.filter),
    );
    final done = await Future.wait([for (final key in all.keys) remove(key)]);
    return done.every((kept) => kept);
  }

  @override
  Future<bool> clear() => clearWithParameters(
    ClearParameters(filter: PreferencesFilter(prefix: _prefix)),
  );
}

/// The small storage as it was on the day of the move, for a day the
/// database will not open: it can be looked at, and every write is refused —
/// so the user is told, rather than losing the work quietly.
class _OnlyToLookAt extends SharedPreferencesStorePlatform {
  final SharedPreferencesStorePlatform inner;
  _OnlyToLookAt(this.inner);

  @override
  Future<bool> setValue(String valueType, String key, Object value) async =>
      false;

  @override
  Future<bool> remove(String key) async => false;

  @override
  Future<bool> clear() async => false;

  @override
  Future<bool> clearWithParameters(ClearParameters parameters) async => false;

  @override
  Future<Map<String, Object>> getAll() => inner.getAll();

  @override
  Future<Map<String, Object>> getAllWithParameters(
    GetAllParameters parameters,
  ) => inner.getAllWithParameters(parameters);
}
