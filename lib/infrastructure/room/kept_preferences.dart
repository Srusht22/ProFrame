import 'package:flutter/foundation.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';
import 'package:shared_preferences_platform_interface/types.dart';

/// What the device was asked to keep and did not.
///
/// The stores keep a record by writing it to the device's storage. Where the
/// device has no room left, that write is refused — and the record goes on
/// being shown, because it is still in memory, until the application is
/// closed and it is gone. So every refused write is remembered here, whole,
/// for as long as the application is open: the user is told
/// (`SaveTroubleStrip`), and [retry] writes it again once there is room.
class SaveTrouble extends ChangeNotifier {
  SaveTrouble._();

  /// The one for the device the application is on.
  static final instance = SaveTrouble._();

  final _waiting = <String, ({String type, Object value})>{};
  SharedPreferencesStorePlatform? _store;

  /// Whether anything is not kept.
  bool get isThere => _waiting.isNotEmpty;

  /// The keys not kept, for a test or a log.
  Iterable<String> get keys => _waiting.keys;

  void _refused(
    SharedPreferencesStorePlatform store,
    String key,
    String type,
    Object value,
  ) {
    _store = store;
    _waiting[key] = (type: type, value: value);
    notifyListeners();
  }

  void _settled(String key) {
    if (_waiting.remove(key) != null) notifyListeners();
  }

  /// Everything not kept, written again. True where all of it now is.
  Future<bool> retry() async {
    final store = _store;
    if (store == null) return !isThere;
    for (final MapEntry(:key, :value) in _waiting.entries.toList()) {
      try {
        await store.setValue(value.type, key, value.value);
      } on Object {
        // Still no room: it stays waiting, and is still said.
        continue;
      }
    }
    return !isThere;
  }

  /// Forgotten — for a test that starts afresh.
  @visibleForTesting
  void clear() {
    _waiting.clear();
    _store = null;
    notifyListeners();
  }
}

/// The device's storage, with every write that was refused remembered in
/// [SaveTrouble]. It changes nothing about what is kept or how: a refused
/// write is refused to whoever asked for it too.
class KeptPreferences extends SharedPreferencesStorePlatform {
  final SharedPreferencesStorePlatform inner;

  KeptPreferences(this.inner);

  /// Puts itself round the device's storage, once.
  static void install() {
    final current = SharedPreferencesStorePlatform.instance;
    if (current is KeptPreferences) return;
    SharedPreferencesStorePlatform.instance = KeptPreferences(current);
  }

  @override
  Future<bool> setValue(String valueType, String key, Object value) async {
    final bool kept;
    try {
      kept = await inner.setValue(valueType, key, value);
    } on Object {
      SaveTrouble.instance._refused(this, key, valueType, value);
      rethrow;
    }
    if (kept) {
      SaveTrouble.instance._settled(key);
    } else {
      SaveTrouble.instance._refused(this, key, valueType, value);
    }
    return kept;
  }

  @override
  Future<bool> remove(String key) {
    // Taken away: nothing of it is waiting to be kept any more.
    SaveTrouble.instance._settled(key);
    return inner.remove(key);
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
