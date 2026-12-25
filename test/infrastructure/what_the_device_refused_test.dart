import 'package:flutter_test/flutter_test.dart';
import 'package:proframe/domain/model/design.dart';
import 'package:proframe/domain/pricing/pricing_access.dart';
import 'package:proframe/infrastructure/design_store.dart';
import 'package:proframe/infrastructure/room/kept_preferences.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

// A device with no room left refuses a write. The design was then gone when
// the application was closed, and nobody had been told. Now what was refused
// is remembered whole, and written again when there is room.

/// A device's storage that holds so much and then refuses — by saying no, or
/// by throwing as a browser's small storage does.
class FullDevice extends InMemorySharedPreferencesStore {
  bool full = false;
  bool throws = false;
  FullDevice() : super.empty();

  @override
  Future<bool> setValue(String valueType, String key, Object value) async {
    if (full && throws) throw StateError('QuotaExceededError');
    if (full) return false;
    return super.setValue(valueType, key, value);
  }
}

Design door(String id) => Design.empty(
  id: id,
  kind: DesignKind.door,
  name: 'Door $id',
  customer: 'Adam',
  now: DateTime(2026, 12, 25),
  measured: const {},
);

void main() {
  late FullDevice device;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    device = FullDevice();
    SharedPreferencesStorePlatform.instance = device;
    KeptPreferences.install();
    SaveTrouble.instance.clear();
  });
  tearDown(SaveTrouble.instance.clear);

  for (final throws in [false, true]) {
    test('refused by ${throws ? 'throwing' : 'saying no'}: remembered, told, '
        'and kept once there is room', () async {
      await DesignStore().save(door('a'), by: WorkshopRole.owner);
      expect(SaveTrouble.instance.isThere, isFalse);

      var told = 0;
      void count() => told++;
      SaveTrouble.instance.addListener(count);
      addTearDown(() => SaveTrouble.instance.removeListener(count));

      device
        ..full = true
        ..throws = throws;
      try {
        await DesignStore().save(door('b'), by: WorkshopRole.owner);
      } on Object {
        expect(throws, isTrue);
      }
      expect(SaveTrouble.instance.isThere, isTrue);
      expect(told, greaterThan(0));
      expect(
        (await device.getAll()).keys.where((k) => k.contains('design.v2.b')),
        isEmpty,
      );

      // Still no room: still said.
      expect(await SaveTrouble.instance.retry(), isFalse);

      device.full = false;
      expect(await SaveTrouble.instance.retry(), isTrue);
      expect(SaveTrouble.instance.isThere, isFalse);
      // As a fresh start finds it.
      SharedPreferences.resetStatic();
      expect((await DesignStore().load('b'))!.name, 'Door b');
      expect((await DesignStore().page()).total, 2);
    });
  }

  test('kept by a later write of the same thing, it is no longer said', () async {
    final prefs = await SharedPreferences.getInstance();
    device.full = true;
    await prefs.setString('proframe.x', '1');
    expect(SaveTrouble.instance.keys, ['flutter.proframe.x']);
    device.full = false;
    await prefs.setString('proframe.x', '2');
    expect(SaveTrouble.instance.isThere, isFalse);
  });

  test('taken away, there is nothing of it left to keep', () async {
    final prefs = await SharedPreferences.getInstance();
    device.full = true;
    await prefs.setString('proframe.x', '1');
    await prefs.remove('proframe.x');
    expect(SaveTrouble.instance.isThere, isFalse);
  });
}
