import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';
import 'package:shared_preferences_platform_interface/types.dart';

import '../../domain/model/customer.dart';
import '../../domain/model/design.dart';
import '../../domain/model/joined_customer.dart';
import '../../domain/model/steady_json.dart';
import '../../domain/pricing/quotation.dart';
import '../../domain/text/words.dart';
import '../customer_store.dart';
import '../design_store.dart';
import '../owner_access_store.dart';
import '../price_record_store.dart';
import '../quotation_store.dart';
import '../staff_store.dart';
import 'backend.dart';
import 'device_data.dart';

/// How the owner's records stand against the backend's.
class SyncState {
  /// How many records on the device are not on the backend yet.
  final int waiting;

  /// Why the last of them could not be sent — a [BackendError.code] — or
  /// null where nothing stopped them.
  final String? problem;

  const SyncState({this.waiting = 0, this.problem});

  /// The backend has everything the device has.
  bool get isDone => waiting == 0;

  @override
  bool operator ==(Object other) =>
      other is SyncState &&
      other.waiting == waiting &&
      other.problem == problem;

  @override
  int get hashCode => Object.hash(waiting, problem);
}

/// One record as the backend is known to have it: its revision, and a
/// fingerprint of it as the device wrote it and of what it says.
typedef KnownRecord = ({int revision, String hash, String says});

/// Keeps an owner's records on the backend, which is where they live; the
/// device holds what is being worked on.
///
/// The stores go on keeping records exactly as they always have. Every
/// write to the device is noticed ([WatchedPreferences]), and what changed
/// is sent to the backend through the owner's own functions, each with the
/// revision it was based on — so an edit made on top of an older version
/// (another device, an approved change) is a conflict there, never an
/// overwrite. What could not be sent stays marked and is sent again
/// ([state] says how much is waiting).
///
/// **What changed elsewhere is brought down by [pull]**, which asks only for
/// what came after the last change this device has seen. The newest
/// [ready] designs are kept on the device, to open with no internet; the
/// rest of a big factory is a line in the list each, and is brought down by
/// [bring] the moment it is shown or opened.
///
/// Only the owner's records are sent, and only by the owner's session: the
/// functions refuse anybody else, so a worker's device running this would
/// send nothing that is kept.
///
/// What is sent: each customer and each design as its own record, and every
/// other record (the price list, prices worked out, quotations, the
/// factory's defaults) as a document. The lists are not sent — they are
/// worked out again from the records — and nor are the device's PIN lock
/// and its local staff list, which an account replaces.
class OwnerSync {
  final Backend backend;

  /// Told when records were brought down, so the lists read again — with the
  /// ids of the designs replaced by a newer version from the backend.
  final void Function(Set<String> designs)? onPulled;

  /// Told when a design was changed on this device and on another: what it
  /// is called, and what this device's version was kept as beside it.
  final void Function(String name, String keptAs)? onClash;

  /// Called before what changed elsewhere is brought down, so a change on
  /// the screen and not yet kept is kept first, and counted.
  final Future<void> Function()? beforePull;

  /// How [name] is called where it is a copy.
  final String Function(String name) copyOf;

  OwnerSync(
    this.backend, {
    this.onPulled,
    this.onClash,
    this.beforePull,
    String Function(String name)? copyOf,
  }) : copyOf = copyOf ?? const EnglishWords().copyOf;

  static const syncedKey = 'proframe.cloud.synced.v1';

  /// The last change of the factory this device has seen.
  static const upToKey = 'proframe.cloud.up-to.v1';

  /// The records the user took off this device that the backend still has.
  static const takenOffKey = 'proframe.cloud.taken-off.v1';

  /// Where an owner's changes not yet on the backend wait when the device is
  /// cleared for somebody else: this and the owner's id.
  static const asidePrefix = DeviceData.unsentPrefix;

  /// How many designs are kept on the device without being asked for.
  static const ready = 200;

  /// How many whole records are brought down and kept at a time.
  static const _batch = 40;

  static bool _local(String key) =>
      key == CustomerStore.indexKey ||
      key == DesignStore.indexKey ||
      key == DesignStore.legacyKey ||
      key == DesignStore.legacyUnreadKey ||
      key == StaffStore.key ||
      key == OwnerAccessStore.key ||
      key.startsWith(QuotationStore.indexPrefix);

  static bool syncs(String key) => DeviceData.isRecord(key) && !_local(key);

  static String _hash(String value) =>
      sha256.convert(utf8.encode(value)).toString();

  /// [value], known to be on the backend at [revision].
  static KnownRecord _asKnown(int revision, String value) => (
    revision: revision,
    hash: _hash(value),
    says: _hash(_plainly(value)),
  );

  /// What [value] says, however it is written: the backend keeps a record's
  /// fields in an order of its own, and a design read and kept again unchanged
  /// is written in the application's. That is not a change — and taking it for
  /// one would have two devices sending each other the same design for ever.
  static String _plainly(String value) {
    try {
      return steadyJson(_inOrder(jsonDecode(value)));
    } on Object {
      return value;
    }
  }

  /// [value] with the fields of everything in it in order of their names.
  static Object? _inOrder(Object? value) => switch (value) {
    final Map<String, Object?> map => {
      for (final key in map.keys.toList()..sort()) key: _inOrder(map[key]),
    },
    final List<Object?> list => [for (final v in list) _inOrder(v)],
    _ => value,
  };

  /// Whether [value] says something other than what the backend has.
  static bool _differs(String value, KnownRecord? was) =>
      was == null ||
      (_hash(value) != was.hash && _hash(_plainly(value)) != was.says);

  // -------------------------------------------- what the backend is known
  //                                              to have

  /// Each record on the device the backend has, with the revision it was
  /// and what it said. Read from the device once, and from then on changed
  /// here and written out: two askings under way at once change one map.
  Map<String, KnownRecord>? _known;

  Map<String, KnownRecord> _synced(SharedPreferences prefs) =>
      _known ??= _readSynced(prefs);

  static Map<String, KnownRecord> _readSynced(
    SharedPreferences prefs,
  ) {
    final text = prefs.getString(syncedKey);
    if (text == null) return {};
    try {
      final kept = <String, KnownRecord>{};
      for (final MapEntry(:key, :value)
          in (jsonDecode(text) as Map<String, Object?>).entries) {
        final pair = value! as List<Object?>;
        kept[key] = (
          revision: (pair[0]! as num).toInt(),
          hash: pair[1]! as String,
          says: pair.length > 2 ? pair[2]! as String : '',
        );
      }
      return kept;
    } on Object {
      return {};
    }
  }

  Future<void> _keepSynced(SharedPreferences prefs) =>
      _writeSynced(prefs, _synced(prefs));

  static Future<bool> _writeSynced(
    SharedPreferences prefs,
    Map<String, KnownRecord> synced,
  ) => prefs.setString(
    syncedKey,
    jsonEncode({
      for (final MapEntry(:key, :value) in synced.entries)
        key: [value.revision, value.hash, value.says],
    }),
  );

  /// Set while a record of the backend's own is being written down, which is
  /// not an edit to send back. Only for as long as the write is being asked
  /// for: an edit the user makes while the device is still writing is an
  /// edit.
  bool _applying = false;
  Future<T> _quietly<T>(Future<T> Function() write) {
    _applying = true;
    try {
      return write();
    } finally {
      _applying = false;
    }
  }

  // --------------------------------------------- what was taken off

  /// What was taken off here and is to be taken off the backend: only what
  /// somebody took off. **A record that is merely not on the device is never
  /// one of them** — a browser may clear a site's storage, and a device with
  /// no room may refuse to write — and it is brought down again instead.
  Set<String>? _off;

  /// What was just seen taken off (true) or written (false), not yet in
  /// [_off]: noted the moment it happens, with nothing waited for.
  final _seen = <String, bool>{};

  Set<String> _takenOff(SharedPreferences prefs) {
    final off = _off ??= _readTakenOff(prefs);
    _seen
      ..forEach((key, taken) => taken ? off.add(key) : off.remove(key))
      ..clear();
    return off;
  }

  static Set<String> _readTakenOff(SharedPreferences prefs) {
    try {
      return {...?prefs.getStringList(takenOffKey)};
    } on Object {
      return {};
    }
  }

  Future<void> _noteTakenOff() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(takenOffKey, _takenOff(prefs).toList());
  }

  /// The device cleared of an owner's records, for whoever uses it next —
  /// and **what had not reached the backend put aside first**, for that
  /// owner alone ([putBack]). Work done with no internet is not lost by
  /// signing out.
  static Future<void> clearDevice() async {
    final prefs = await SharedPreferences.getInstance();
    final owner = prefs.getString(DeviceData.markerKey);
    if (owner == null) return;
    final synced = _readSynced(prefs);
    final off = _readTakenOff(prefs);
    final waiting = <String, Object?>{
      for (final key in prefs.getKeys().where(syncs))
        if (prefs.get(key) case final String value
            when synced.isNotEmpty && _differs(value, synced[key]))
          key: [synced[key]?.revision, synced[key]?.hash, value],
      for (final key in off)
        if (!prefs.containsKey(key) && synced.containsKey(key))
          key: [synced[key]!.revision, synced[key]!.hash, null],
    };
    if (waiting.isNotEmpty) {
      final kept = await prefs.setString(
        '$asidePrefix$owner',
        jsonEncode(waiting),
      );
      if (!kept) {
        throw StateError('What was not sent yet could not be put aside.');
      }
    }
    await DeviceData.clearCache();
  }

  /// What [clearDevice] put aside for [owner], back on the device they have
  /// signed in on again, to be sent like any other change of theirs.
  static Future<void> putBack(String owner) async {
    final prefs = await SharedPreferences.getInstance();
    final text = prefs.getString('$asidePrefix$owner');
    if (text == null) return;
    final synced = _readSynced(prefs);
    final off = _readTakenOff(prefs);
    try {
      for (final MapEntry(:key, :value)
          in (jsonDecode(text) as Map<String, Object?>).entries) {
        final [revision, hash, record] = value! as List<Object?>;
        if (prefs.containsKey(key)) continue;
        if (revision is num && hash is String) {
          synced[key] = (revision: revision.toInt(), hash: hash, says: '');
        }
        if (record is String) {
          await prefs.setString(key, record);
        } else {
          off.add(key);
        }
      }
    } on FormatException {
      return;
    }
    await _writeSynced(prefs, synced);
    await prefs.setStringList(takenOffKey, off.toList());
    await prefs.remove('$asidePrefix$owner');
  }

  // ------------------------------------------------------------- pushing

  /// Where the records stand: how many are waiting to be sent, and why.
  final state = ValueNotifier<SyncState>(const SyncState());

  Future<void>? _running;
  bool _again = false;

  /// The records changed since they were last sent. Null where that is not
  /// known — nothing has been watching — and everything is looked through.
  Set<String>? _changed;

  /// Sends what changed — now, or straight after the send under way.
  Future<void> push() {
    if (_running != null) {
      _again = true;
      return _running!;
    }
    final run = _pushLoop();
    _running = run;
    return run.whenComplete(() => _running = null);
  }

  Future<void> _pushLoop() async {
    do {
      _again = false;
      await _pushOnce();
    } while (_again);
  }

  /// What the last push could not send, by key: a conflict, or the network.
  final unsent = <String, String>{};

  Future<void> _pushOnce() async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getString(DeviceData.markerKey) == null) return;
    final synced = _synced(prefs);
    final off = _takenOff(prefs);
    if (_changed == null) await _missed(prefs, synced, off);
    final looked = {
      ...(_changed ?? prefs.getKeys().where(syncs)),
      ...off,
    };
    // From here on what is changed is written down afresh.
    if (_watch != null) _changed = {};
    final changed = <String>[];
    final gone = <String>[];
    for (final key in looked) {
      final value = prefs.get(key);
      if (value is String) {
        if (_differs(value, synced[key])) changed.add(key);
      } else if (value == null && off.contains(key)) {
        if (synced.containsKey(key)) {
          gone.add(key);
        } else {
          // Made and taken off again before it was ever sent.
          off.remove(key);
        }
      }
    }
    int order(String key) => key.startsWith(CustomerStore.customerKeyPrefix)
        ? 0
        : key.startsWith(DesignStore.designKeyPrefix)
        ? 1
        : 2;
    changed.sort((a, b) => order(a).compareTo(order(b)));
    gone.sort((a, b) => order(b).compareTo(order(a)));
    unsent.clear();
    String? stopped;
    for (final key in changed) {
      if (stopped != null) {
        unsent[key] = stopped;
        continue;
      }
      final value = prefs.get(key);
      if (value is! String) continue;
      try {
        final revision = await _put(key, value, synced[key]?.revision);
        synced[key] = _asKnown(revision, value);
      } on BackendError catch (e) {
        unsent[key] = e.code;
        if (e.code == 'network' || e.code == 'not_signed_in') stopped = e.code;
      }
    }
    for (final key in gone) {
      if (stopped != null) {
        unsent[key] = stopped;
        continue;
      }
      try {
        await _delete(key);
        synced.remove(key);
        off.remove(key);
      } on BackendError catch (e) {
        unsent[key] = e.code;
        if (e.code == 'network' || e.code == 'not_signed_in') stopped = e.code;
      }
    }
    _changed?.addAll(unsent.keys);
    state.value = SyncState(
      waiting: unsent.length,
      problem: unsent.values.firstOrNull,
    );
    if (changed.isNotEmpty || gone.isNotEmpty) await _keepSynced(prefs);
    if (gone.isNotEmpty) await prefs.setStringList(takenOffKey, off.toList());
    // Changed elsewhere meanwhile: settled now rather than left waiting.
    if (_watch != null && _pull == null && unsent.containsValue('conflict')) {
      scheduleMicrotask(() => unawaited(_settled()));
    }
  }

  /// The records the backend gave this device that the device has lost since
  /// — nobody took them off — forgotten, and the whole list asked for again,
  /// so they are brought down as they were the first time.
  Future<void> _missed(
    SharedPreferences prefs,
    Map<String, KnownRecord> synced,
    Set<String> off,
  ) async {
    final lost = [
      for (final key in synced.keys)
        if (!prefs.containsKey(key) && !off.contains(key)) key,
    ];
    if (lost.isEmpty) return;
    lost.forEach(synced.remove);
    await _keepSynced(prefs);
    await prefs.remove(upToKey);
  }

  Future<void> _settled() async {
    try {
      await pull();
    } on BackendError catch (e) {
      debugPrint('ProFrame: a conflict could not be settled: ${e.code}');
    }
  }

  Future<int> _put(String key, String value, int? expected) {
    if (key.startsWith(CustomerStore.customerKeyPrefix)) {
      return backend.putCustomer(
        key.substring(CustomerStore.customerKeyPrefix.length),
        value,
        expected,
      );
    }
    if (key.startsWith(DesignStore.designKeyPrefix)) {
      return backend.putDesign(
        key.substring(DesignStore.designKeyPrefix.length),
        value,
        expected,
      );
    }
    return backend.putDocument(key, value, expected);
  }

  Future<void> _delete(String key) {
    if (key.startsWith(CustomerStore.customerKeyPrefix)) {
      return backend.deleteCustomer(
        key.substring(CustomerStore.customerKeyPrefix.length),
      );
    }
    if (key.startsWith(DesignStore.designKeyPrefix)) {
      return backend.deleteDesign(
        key.substring(DesignStore.designKeyPrefix.length),
      );
    }
    return backend.deleteDocument(key);
  }

  // ------------------------------------------------------------- pulling

  Future<void>? _pull;

  /// Sends what changed here, then brings down what changed elsewhere —
  /// everything the first time, and after that only what came since. Asked
  /// for while it is under way, it is the one under way.
  ///
  /// A record changed on the device and not yet sent is kept and sent. One
  /// changed in both places loses neither ([_settle]).
  ///
  /// With [fill] the newest designs not on the device are brought down as
  /// well ([fillUp]); without, that is left to be asked for.
  Future<void> pull({bool fill = true}) async {
    await (_pull ??= _pullOnce().whenComplete(() => _pull = null));
    if (fill) await fillUp();
  }

  Future<void> _pullOnce() async {
    await beforePull?.call();
    await push();
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getString(DeviceData.markerKey) == null) return;
    final since = prefs.getInt(upToKey);
    if (since == null || await backend.changes() != since) {
      await _bringDown(prefs, _synced(prefs), since);
    }
  }

  Future<void> _bringDown(
    SharedPreferences prefs,
    Map<String, KnownRecord> synced,
    int? since,
  ) async {
    // As it was before asking: a record sent while the listing is on its way
    // is not in it, and is not gone.
    final before = Map.of(synced);
    final listing = await backend.listing(since: since);

    bool isNew(String key, int revision) => synced[key]?.revision != revision;
    bool holds(String key) => prefs.containsKey(key);
    bool worthIt(String key) {
      // A price is brought down with its design ([bring]).
      if (!key.startsWith(PriceRecordStore.keyPrefix)) return true;
      final id = key.substring(PriceRecordStore.keyPrefix.length);
      return holds('${DesignStore.designKeyPrefix}$id');
    }

    final customers = [
      for (final MapEntry(:key, :value) in listing.customers.entries)
        if (isNew('${CustomerStore.customerKeyPrefix}$key', value)) key,
    ];
    final designs = [
      for (final MapEntry(:key, :value) in listing.designs.entries)
        if (holds('${DesignStore.designKeyPrefix}$key') &&
            isNew('${DesignStore.designKeyPrefix}$key', value.revision))
          key,
    ];
    final documents = [
      for (final MapEntry(:key, :value) in listing.documents.entries)
        if (syncs(key) && isNew(key, value) && worthIt(key)) key,
    ];

    final arrived = <String>{};
    await _take(prefs, RecordKind.customer, customers, arrived);
    await _take(prefs, RecordKind.design, designs, arrived);
    await _take(prefs, RecordKind.document, documents, arrived);

    // Taken off elsewhere, and not changed here since.
    final gone = listing.whole
        ? {
            for (final key in before.keys)
              if (!_isListed(listing, key) &&
                  synced[key]?.revision == before[key]!.revision)
                key,
          }
        : {
            for (final MapEntry(key: kind, value: ids) in listing.gone.entries)
              for (final id in ids) _keyOf(kind, id),
          };
    for (final key in gone) {
      final local = prefs.get(key);
      final was = synced[key];
      if (local is String && was != null && !_differs(local, was)) {
        await _quietly(() => prefs.remove(key));
        synced.remove(key);
      }
    }

    await _reindex(prefs, listing, arrived);
    await _keepSynced(prefs);
    await _quietly(() => prefs.setInt(upToKey, listing.upTo));
    // Numbers are given out from the highest kept, and records from another
    // device may hold higher ones than this device has given.
    if (arrived.isNotEmpty) {
      await prefs.remove(QuotationStore.sequenceKey);
      await prefs.remove(CustomerStore.receiptSequenceKey);
    }
    onPulled?.call({
      for (final key in arrived)
        if (key.startsWith(DesignStore.designKeyPrefix))
          key.substring(DesignStore.designKeyPrefix.length),
    });
  }

  static String _keyOf(RecordKind kind, String id) => switch (kind) {
    RecordKind.customer => '${CustomerStore.customerKeyPrefix}$id',
    RecordKind.design => '${DesignStore.designKeyPrefix}$id',
    RecordKind.document => id,
  };

  static bool _isListed(FactoryListing listing, String key) {
    if (key.startsWith(CustomerStore.customerKeyPrefix)) {
      return listing.customers.containsKey(
        key.substring(CustomerStore.customerKeyPrefix.length),
      );
    }
    if (key.startsWith(DesignStore.designKeyPrefix)) {
      return listing.designs.containsKey(
        key.substring(DesignStore.designKeyPrefix.length),
      );
    }
    return listing.documents.containsKey(key);
  }

  /// The records of [kind] called [ids], brought down and kept a few at a
  /// time — so one interrupted part way keeps what it had.
  Future<void> _take(
    SharedPreferences prefs,
    RecordKind kind,
    List<String> ids,
    Set<String> arrived,
  ) async {
    for (var i = 0; i < ids.length; i += _batch) {
      final found = await backend.fetch(kind, ids.skip(i).take(_batch));
      for (final MapEntry(key: id, value: kept) in found.entries) {
        final key = _keyOf(kind, id);
        if (await _settle(prefs, kind, key, kept)) arrived.add(key);
      }
    }
  }

  /// [kept], the backend's record of [key], put with what the device has.
  /// True where the device now has something it did not.
  ///
  /// Where the device has nothing newer of its own, the backend's is taken.
  /// **Where both changed, neither is lost.** The backend's is taken — it is
  /// what the factory now has, and what every other device shows — and the
  /// device's goes on beside it: a design as a design of its own, named a
  /// copy, in the same customer's list; a customer's payments, receipts,
  /// discounts and extras into the one record of them; a quotation under a
  /// number of its own. What the device had is kept as it was, too, under
  /// [DeviceData.keptLocalPrefix].
  Future<bool> _settle(
    SharedPreferences prefs,
    RecordKind kind,
    String key,
    Kept kept,
  ) async {
    final synced = _synced(prefs);
    final was = synced[key];
    if (was != null && was.revision >= kept.revision) return false;
    final local = prefs.get(key);
    final arrived = _asKnown(kept.revision, kept.value);
    if (local is String && _isSame(local, kept.value)) {
      // The same thing said in other words: the device's own words are what
      // the backend is known to have.
      synced[key] = _asKnown(kept.revision, local);
      return false;
    }
    final unchanged = local is! String || !_differs(local, was);
    if (unchanged || key.startsWith(PriceRecordStore.keyPrefix)) {
      await _quietly(() => prefs.setString(key, kept.value));
      synced[key] = arrived;
      return true;
    }
    await prefs.setString(
      '${DeviceData.keptLocalPrefix}'
      '${DateTime.now().toUtc().toIso8601String()}.$key',
      local,
    );
    synced[key] = arrived;
    await _quietly(() => prefs.setString(key, kept.value));
    try {
      switch (kind) {
        case RecordKind.customer:
          final joined = joinedCustomer(
            Customer.fromJson(jsonDecode(kept.value) as Map<String, Object?>),
            Customer.fromJson(jsonDecode(local) as Map<String, Object?>),
          );
          // An edit of this device's, sent like any other.
          if (joined != null) {
            await prefs.setString(key, jsonEncode(joined.toJson()));
          }
        case RecordKind.design:
          await _keepBeside(prefs, jsonDecode(local) as Map<String, Object?>);
        case RecordKind.document:
          if (key.startsWith(QuotationStore.keyPrefix)) {
            await _renumber(prefs, kept.value, local);
          }
      }
    } on Object catch (e) {
      // Not readable by this version. It is kept as it was, above.
      debugPrint('ProFrame: $key could not be put together: $e');
    }
    return true;
  }

  /// Whether two records say the same thing, however each is written.
  static bool _isSame(String a, String b) =>
      a == b || _plainly(a) == _plainly(b);

  /// This device's version of a design another device changed too, kept as a
  /// design of its own beside it.
  Future<void> _keepBeside(
    SharedPreferences prefs,
    Map<String, Object?> mine,
  ) async {
    final now = DateTime.now();
    final name = '${mine['name'] ?? ''}';
    final called = copyOf(name);
    final id = 'design-${now.microsecondsSinceEpoch}';
    final copy = {
      ...mine,
      'id': id,
      'name': called,
      'updatedAt': now.toIso8601String(),
    };
    await prefs.setString(
      '${DesignStore.designKeyPrefix}$id',
      jsonEncode(copy),
    );
    final index = _linesOf(prefs, DesignStore.indexKey)
      ..[id] = DesignSummary.of(Design.fromJson(copy)).toJson();
    await _writeLines(prefs, DesignStore.indexKey, index);
    onClash?.call(name, called);
  }

  /// This device's quotation, given a number of its own where another device
  /// gave the same number to another quotation. The same quotation changed
  /// in both places is one, and the backend's is taken.
  Future<void> _renumber(
    SharedPreferences prefs,
    String theirs,
    String mine,
  ) async {
    final a = jsonDecode(theirs) as Map<String, Object?>;
    final b = jsonDecode(mine) as Map<String, Object?>;
    if (a['customerId'] == b['customerId'] &&
        a['createdAt'] == b['createdAt']) {
      return;
    }
    var highest = 0;
    for (final key in prefs.getKeys()) {
      if (!key.startsWith(QuotationStore.keyPrefix)) continue;
      final number = int.tryParse(key.split('-').last);
      if (number != null && number > highest) highest = number;
    }
    final id = Quotation.numbered(highest + 1);
    await prefs.setString(
      '${QuotationStore.keyPrefix}$id',
      jsonEncode({...b, 'id': id, 'number': highest + 1}),
    );
  }

  // -------------------------------------------- the rest of the factory

  /// The newest designs not on the device, brought down — so the ones most
  /// likely wanted open at once, and with no internet.
  Future<void> fillUp() async {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getString(DeviceData.markerKey) == null) return;
    final wanted = [
      for (final id in _linesOf(prefs, DesignStore.indexKey).keys.take(ready))
        if (!prefs.containsKey('${DesignStore.designKeyPrefix}$id')) id,
    ];
    for (var i = 0; i < wanted.length; i += _batch) {
      // Signed out, or another account, meanwhile.
      if (prefs.getString(DeviceData.markerKey) == null) return;
      await _bringNow(wanted.sublist(i, _min(i + _batch, wanted.length)));
    }
  }

  static int _min(int a, int b) => a < b ? a : b;

  final _wanted = <String>{};
  Future<void>? _bringing;

  /// Design [id], which the list has and the device does not, brought down
  /// with its price. Asked for by several cards at once, it is one asking.
  /// Where the backend cannot be reached the device still does not have it.
  Future<void> bring(String id) {
    _wanted.add(id);
    return _bringing ??= Future.microtask(() async {
      final ids = _wanted.toList();
      _wanted.clear();
      _bringing = null;
      try {
        await _bringNow(ids);
      } on BackendError catch (e) {
        debugPrint('ProFrame: a design could not be brought down: ${e.code}');
      }
    });
  }

  Future<void> _bringNow(List<String> ids) async {
    final (designs, prices) = await (
      backend.fetch(RecordKind.design, ids),
      backend.fetch(RecordKind.document, [
        for (final id in ids) PriceRecordStore.keyOf(id),
      ]),
    ).wait;
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getString(DeviceData.markerKey) == null) return;
    final synced = _synced(prefs);
    final index = _linesOf(prefs, DesignStore.indexKey);
    final writes = <Future<bool>>[];
    for (final MapEntry(:key, :value) in <MapEntry<String, Kept>>[
      ...prices.entries,
      for (final e in designs.entries)
        MapEntry('${DesignStore.designKeyPrefix}${e.key}', e.value),
    ]) {
      if (prefs.containsKey(key)) continue;
      writes.add(_quietly(() => prefs.setString(key, value.value)));
      synced[key] = _asKnown(value.revision, value.value);
    }
    for (final MapEntry(key: id, value: kept) in designs.entries) {
      final line = _lineOf(kept.value);
      if (line != null && index.containsKey(id)) index[id] = line;
    }
    writes.add(_writeLines(prefs, DesignStore.indexKey, index));
    await Future.wait(writes);
    await _keepSynced(prefs);
  }

  /// One design as the backend now has it — after an approval the owner
  /// made — kept on the device as synced.
  Future<void> adoptDesign(
    String id,
    Map<String, Object?> data,
    int revision,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final key = '${DesignStore.designKeyPrefix}$id';
    final value = jsonEncode(data);
    await _quietly(() => prefs.setString(key, value));
    _synced(prefs)[key] = _asKnown(revision, value);
    await _keepSynced(prefs);
    final line = _lineOf(value);
    if (line != null) {
      await _writeLines(
        prefs,
        DesignStore.indexKey,
        _linesOf(prefs, DesignStore.indexKey)..[id] = line,
      );
    }
    onPulled?.call({id});
  }

  // --------------------------------------------------------- the lists

  /// The lines of the list kept under [key], by id, in its order.
  static Map<String, Map<String, Object?>> _linesOf(
    SharedPreferences prefs,
    String key,
  ) {
    final text = prefs.getString(key);
    if (text == null) return {};
    try {
      return {
        for (final line in jsonDecode(text) as List<Object?>)
          if (line is Map<String, Object?>) '${line['id']}': line,
      };
    } on Object {
      return {};
    }
  }

  static Future<bool> _writeLines(
    SharedPreferences prefs,
    String key,
    Map<String, Map<String, Object?>> lines,
  ) {
    DateTime at(Map<String, Object?> line) =>
        DateTime.tryParse('${line['updatedAt']}') ??
        DateTime.fromMillisecondsSinceEpoch(0);
    final sorted = [for (final line in lines.values) (at(line), line)]
      ..sort((a, b) => b.$1.compareTo(a.$1));
    return prefs.setString(key, jsonEncode([for (final (_, l) in sorted) l]));
  }

  static Map<String, Object?>? _lineOf(String design) {
    try {
      return DesignSummary.of(
        Design.fromJson(jsonDecode(design) as Map<String, Object?>),
      ).toJson();
    } on Object {
      return null;
    }
  }

  /// The lists put in step with [listing] and what [arrived]: a line for
  /// every record the factory has, and for every one only this device has
  /// yet.
  Future<void> _reindex(
    SharedPreferences prefs,
    FactoryListing listing,
    Set<String> arrived,
  ) async {
    // Read, changed and written with nothing waited on in between, as the
    // stores themselves do.
    final customers = _linesOf(prefs, CustomerStore.indexKey);
    for (final key in arrived) {
      if (!key.startsWith(CustomerStore.customerKeyPrefix)) continue;
      try {
        final c = Customer.fromJson(
          jsonDecode(prefs.getString(key)!) as Map<String, Object?>,
        );
        customers[c.id] = CustomerSummary.of(c).toJson();
      } on Object {
        // A record this version cannot read stays on the device unlisted,
        // as the store itself leaves one.
        continue;
      }
    }
    customers.removeWhere(
      (id, _) => !prefs.containsKey('${CustomerStore.customerKeyPrefix}$id'),
    );
    final customersKept = _writeLines(
      prefs,
      CustomerStore.indexKey,
      customers,
    );

    final designs = _linesOf(prefs, DesignStore.indexKey);
    for (final MapEntry(key: id, value: line) in listing.designs.entries) {
      final key = '${DesignStore.designKeyPrefix}$id';
      final text = prefs.getString(key);
      if (text != null && designs.containsKey(id) && !arrived.contains(key)) {
        continue;
      }
      final now = (text == null ? null : _lineOf(text)) ?? line.toIndex(id);
      if (now != null) designs[id] = now;
    }
    designs.removeWhere((id, _) {
      if (prefs.containsKey('${DesignStore.designKeyPrefix}$id')) return false;
      return listing.whole
          ? !listing.designs.containsKey(id)
          : listing.gone[RecordKind.design]?.contains(id) ?? false;
    });
    final designsKept = _writeLines(prefs, DesignStore.indexKey, designs);
    final quotationsKept = _listQuotations(prefs, arrived);
    await Future.wait([customersKept, designsKept, ...quotationsKept]);
  }

  /// Each customer's list of quotations, worked out again where one arrived.
  static List<Future<bool>> _listQuotations(
    SharedPreferences prefs,
    Set<String> arrived,
  ) {
    if (!arrived.any((k) => k.startsWith(QuotationStore.keyPrefix))) {
      return const [];
    }
    final by = <String, List<(int, String)>>{};
    for (final key in prefs.getKeys()) {
      if (!key.startsWith(QuotationStore.keyPrefix)) continue;
      try {
        final q = jsonDecode(prefs.getString(key)!) as Map<String, Object?>;
        by
            .putIfAbsent('${q['customerId']}', () => [])
            .add(((q['number']! as num).toInt(), '${q['id']}'));
      } on Object {
        continue;
      }
    }
    return [
      for (final MapEntry(key: customer, value: list) in by.entries)
        prefs.setString(
          '${QuotationStore.indexPrefix}$customer',
          jsonEncode([
            for (final (_, id) in list..sort((a, b) => b.$1.compareTo(a.$1)))
              id,
          ]),
        ),
    ];
  }

  // ----------------------------------------------------------- watching

  WatchedPreferences? _watch;

  /// Every write to the device's records sends what changed, from now on,
  /// and a design the device does not have is brought down when it is read.
  void start() {
    if (_watch != null) return;
    final current = SharedPreferencesStorePlatform.instance;
    final watched = current is WatchedPreferences
        ? current
        : WatchedPreferences(current);
    SharedPreferencesStorePlatform.instance = watched;
    watched.listener = (key, {required taken}) {
      if (_applying || !syncs(key)) return;
      _changed?.add(key);
      final known = _seen[key] ?? _off?.contains(key) ?? false;
      _seen[key] = taken;
      if (taken != known) unawaited(_noteTakenOff());
      scheduleMicrotask(() => unawaited(push()));
    };
    _watch = watched;
    DesignStore.bring = bring;
  }

  void stop() {
    if (_watch == null) return;
    _watch?.listener = null;
    _watch = null;
    if (DesignStore.bring == bring) DesignStore.bring = null;
  }
}

/// The device's storage, telling [listener] about every key written or
/// removed. It changes nothing about what is kept or how.
class WatchedPreferences extends SharedPreferencesStorePlatform {
  final SharedPreferencesStorePlatform inner;
  void Function(String key, {required bool taken})? listener;

  WatchedPreferences(this.inner);

  static String _bare(String key) =>
      key.startsWith('flutter.') ? key.substring(8) : key;

  @override
  Future<bool> remove(String key) {
    final done = inner.remove(key);
    listener?.call(_bare(key), taken: true);
    return done;
  }

  @override
  Future<bool> setValue(String valueType, String key, Object value) {
    final done = inner.setValue(valueType, key, value);
    listener?.call(_bare(key), taken: false);
    return done;
  }

  @override
  Future<bool> clear() => inner.clear();

  @override
  Future<bool> clearWithParameters(ClearParameters parameters) =>
      inner.clearWithParameters(parameters);

  @override
  Future<Map<String, Object>> getAll() => inner.getAll();

  @override
  Future<Map<String, Object>> getAllWithParameters(
    GetAllParameters parameters,
  ) => inner.getAllWithParameters(parameters);
}
