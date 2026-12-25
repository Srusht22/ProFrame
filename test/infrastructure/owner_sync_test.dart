// What an owner's device sends to the backend and brings down from it, and
// what the device keeps of anybody once there are accounts.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:proframe/domain/accounts/accounts.dart';
import 'package:proframe/domain/model/customer.dart';
import 'package:proframe/domain/model/design.dart';
import 'package:proframe/domain/model/payment.dart';
import 'package:proframe/domain/pricing/pricing_access.dart';
import 'package:proframe/infrastructure/cloud/backend.dart';
import 'package:proframe/infrastructure/cloud/device_data.dart';
import 'package:proframe/infrastructure/cloud/owner_sync.dart';
import 'package:proframe/infrastructure/customer_store.dart';
import 'package:proframe/infrastructure/design_store.dart';
import 'package:proframe/infrastructure/owner_access_store.dart';
import 'package:proframe/infrastructure/quotation_store.dart';
import 'package:proframe/infrastructure/staff_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../app/fake_backend.dart';

final _at = DateTime(2026, 10, 13);

Customer adam() =>
    Customer(id: 'customer-adam', name: 'Adam', createdAt: _at, updatedAt: _at);

Design door({String name = 'Front door', double depth = 70}) => Design.empty(
  id: 'design-front',
  kind: DesignKind.door,
  name: name,
  customerId: 'customer-adam',
  now: _at,
  measured: const {},
).copyWith(depthMm: depth);

void main() {
  late FakeBackend backend;
  late String owner;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    backend = FakeBackend();
    owner = backend.addOwner('o@x.test', 'pw');
    backend.current = owner;
    await DeviceData.claimFor(owner);
  });

  Future<SharedPreferences> prefs() => SharedPreferences.getInstance();

  test('the owner\'s records are sent, customers before their designs, and '
      'the indexes, PIN and local staff list are not', () async {
    await CustomerStore().save(adam(), by: WorkshopRole.owner);
    await DesignStore().save(door(), by: WorkshopRole.owner);
    final p = await prefs();
    await p.setString(OwnerAccessStore.key, 'pin-hash');
    await p.setString(StaffStore.key, '[]');
    await p.setString('proframe.pricelist.v2', '{"x":1}');
    await p.setString('proframe.language', 'ckb');
    await OwnerSync(backend).push();
    final f = backend.accounts[owner]!.factoryId;
    expect(backend.customers[f]!.keys, ['customer-adam']);
    expect(backend.designs[f]!.keys, ['design-front']);
    expect(backend.documents[f]!.keys, ['proframe.pricelist.v2']);
  });

  test('a record is sent again only when it changed, with the revision it '
      'was based on', () async {
    await CustomerStore().save(adam(), by: WorkshopRole.owner);
    await DesignStore().save(door(), by: WorkshopRole.owner);
    final sync = OwnerSync(backend);
    await sync.push();
    await sync.push();
    expect(backend.revisionOf(owner, 'design-front'), 1);
    await DesignStore().save(door(depth: 90), by: WorkshopRole.owner);
    await sync.push();
    expect(backend.revisionOf(owner, 'design-front'), 2);
    expect(backend.design(owner, 'design-front')!['depthMm'], 90);
  });

  test('changed in both places: the backend\'s is taken and the device\'s '
      'kept beside it — neither lost', () async {
    await CustomerStore().save(adam(), by: WorkshopRole.owner);
    await DesignStore().save(door(), by: WorkshopRole.owner);
    final sync = OwnerSync(backend);
    await sync.push();
    // Another device moves the backend on.
    await backend.putDesign(
      'design-front',
      jsonEncode(door(name: 'Theirs').toJson()),
      1,
    );
    await DesignStore().save(door(name: 'Mine'), by: WorkshopRole.owner);
    await sync.pull();
    // The device's version was refused as a conflict, not written over.
    expect(
      sync.unsent['${DesignStore.designKeyPrefix}design-front'],
      'conflict',
    );
    expect((await DesignStore().load('design-front'))!.name, 'Theirs');
    final kept = (await prefs()).getKeys().where(
      (k) => k.startsWith(DeviceData.keptLocalPrefix),
    );
    expect(kept, hasLength(1));
    expect((await prefs()).getString(kept.single), contains('Mine'));
  });

  test('pulling brings down what the device does not have, listed', () async {
    backend.seed(owner, adam().toJson(), door().toJson());
    await OwnerSync(backend).pull();
    expect((await DesignStore().load('design-front'))!.name, 'Front door');
    expect((await DesignStore().page()).total, 1);
    expect((await CustomerStore().page()).total, 1);
  });

  test('a design deleted on the device is deleted on the backend', () async {
    await CustomerStore().save(adam(), by: WorkshopRole.owner);
    await DesignStore().save(door(), by: WorkshopRole.owner);
    // Started, as the application does: since 1.11.0 only what somebody is
    // seen to take off is taken off the backend.
    final sync = OwnerSync(backend)..start();
    addTearDown(sync.stop);
    await sync.push();
    await DesignStore().remove('design-front', by: WorkshopRole.owner);
    await sync.push();
    expect(backend.design(owner, 'design-front'), isNull);
  });

  test('a record the device lost is brought down again, never deleted from '
      'the backend', () async {
    backend.seed(owner, adam().toJson(), door().toJson());
    await OwnerSync(backend).pull();
    // The browser cleared some of the site's storage while it was closed.
    final p = await prefs();
    await p.remove('${DesignStore.designKeyPrefix}design-front');
    await p.remove('${CustomerStore.customerKeyPrefix}customer-adam');
    final next = OwnerSync(backend)..start();
    addTearDown(next.stop);
    await next.push();
    await next.pull();
    expect(backend.design(owner, 'design-front'), isNotNull);
    expect((await DesignStore().load('design-front'))!.name, 'Front door');
    expect((await CustomerStore().load('customer-adam'))!.name, 'Adam');
  });

  test('taken off with no internet, and the application closed: taken off the '
      'backend the next time', () async {
    backend.seed(owner, adam().toJson(), door().toJson());
    final sync = OwnerSync(backend)..start();
    await sync.pull();
    backend.reachable = false;
    await DesignStore().remove('design-front', by: WorkshopRole.owner);
    await sync.push();
    expect(sync.state.value.waiting, greaterThan(0));
    sync.stop();
    backend.reachable = true;
    final next = OwnerSync(backend)..start();
    addTearDown(next.stop);
    await next.pull();
    expect(backend.design(owner, 'design-front'), isNull);
    expect(await DesignStore().load('design-front'), isNull);
  });

  test('signed out with work that never reached the backend: it is put aside '
      'for that owner, and sent when they sign in again', () async {
    backend.seed(owner, adam().toJson(), door().toJson());
    final sync = OwnerSync(backend)..start();
    await sync.pull();
    backend.reachable = false;
    await DesignStore().save(door(depth: 88), by: WorkshopRole.owner);
    final made = Design.empty(
      id: 'design-new',
      kind: DesignKind.window,
      name: 'Kitchen',
      customerId: 'customer-adam',
      now: _at,
      measured: const {},
    );
    await DesignStore().save(made, by: WorkshopRole.owner);
    await sync.push();
    sync.stop();
    await OwnerSync.clearDevice();
    final p = await prefs();
    expect(p.getKeys().where(DeviceData.isRecord), isEmpty);
    // Somebody else signs in and out: it is not theirs.
    await DeviceData.claimFor('somebody-else');
    await OwnerSync.putBack('somebody-else');
    expect(p.getKeys().where(DeviceData.isRecord), isEmpty);
    await OwnerSync.clearDevice();

    backend.reachable = true;
    await DeviceData.claimFor(owner);
    await OwnerSync.putBack(owner);
    final next = OwnerSync(backend)..start();
    addTearDown(next.stop);
    await next.pull();
    expect(backend.design(owner, 'design-front')!['depthMm'], 88);
    expect(backend.design(owner, 'design-new')!['name'], 'Kitchen');
    expect((await DesignStore().page()).total, 2);
    expect(p.getKeys().where((k) => k.startsWith(OwnerSync.asidePrefix)),
        isEmpty);
  });

  group('the backend is where every design lives', () {
    Map<String, Object?> design(int n) => Design.empty(
      id: 'design-$n',
      kind: DesignKind.window,
      name: 'Window $n',
      customerId: 'customer-adam',
      now: _at.add(Duration(minutes: n)),
      measured: const {},
    ).toJson();

    /// A second device of the same owner: its own storage, the same backend.
    Future<OwnerSync> freshDevice({void Function(String, String)? onClash}) async {
      SharedPreferences.setMockInitialValues({});
      await DeviceData.claimFor(owner);
      final sync = OwnerSync(backend, onClash: onClash)..start();
      addTearDown(sync.stop);
      return sync;
    }

    test('a big factory: every design listed, the newest on the device, and '
        'the rest brought down when opened', () async {
      const many = OwnerSync.ready + 60;
      for (var n = 0; n < many; n++) {
        backend.seed(owner, adam().toJson(), design(n));
      }
      final sync = await freshDevice();
      await sync.pull();
      expect((await DesignStore().page()).total, many);
      expect(backend.sent[RecordKind.design], OwnerSync.ready);
      final p = await prefs();
      bool held(int n) => p.containsKey('${DesignStore.designKeyPrefix}design-$n');
      expect(held(many - 1), isTrue);
      expect(held(0), isFalse);
      // Three cards asking at once are one asking.
      final read = await Future.wait([
        for (final n in [0, 1, 2]) DesignStore().load('design-$n'),
      ]);
      expect([for (final d in read) d!.name], ['Window 0', 'Window 1', 'Window 2']);
      expect(backend.sent[RecordKind.design], OwnerSync.ready + 3);
      expect(held(0), isTrue);
      // Bringing one down is not a change to send back.
      await sync.push();
      expect(backend.revisionOf(owner, 'design-0'), 1);
    });

    test('a design not on the device can still be deleted', () async {
      const many = OwnerSync.ready + 5;
      for (var n = 0; n < many; n++) {
        backend.seed(owner, adam().toJson(), design(n));
      }
      final sync = await freshDevice();
      await sync.pull();
      await DesignStore().remove('design-0', by: WorkshopRole.owner);
      await sync.push();
      expect(backend.design(owner, 'design-0'), isNull);
      expect(backend.design(owner, 'design-1'), isNotNull);
      expect((await DesignStore().page()).total, many - 1);
    });

    test('with nothing changed nothing is asked for but whether anything '
        'was; with one changed, that one', () async {
      for (var n = 0; n < 5; n++) {
        backend.seed(owner, adam().toJson(), design(n));
      }
      final sync = await freshDevice();
      await sync.pull();
      final listed = backend.listings;
      final sent = backend.sent[RecordKind.design]!;
      await sync.pull();
      await sync.pull();
      expect(backend.listings, listed);
      await backend.putDesign(
        'design-3',
        jsonEncode({...design(3), 'name': 'Kitchen'}),
        1,
      );
      await sync.pull();
      expect(backend.sent[RecordKind.design], sent + 1);
      expect((await DesignStore().load('design-3'))!.name, 'Kitchen');
      expect(
        [for (final d in (await DesignStore().page()).items) d.name],
        contains('Kitchen'),
      );
      // And one deleted elsewhere goes.
      await backend.deleteDesign('design-4');
      await sync.pull();
      expect(await DesignStore().load('design-4'), isNull);
      expect((await DesignStore().page()).total, 4);
    });

    test('with no internet the work waits, is counted, and is sent when it '
        'is back', () async {
      final sync = await freshDevice();
      await CustomerStore().save(adam(), by: WorkshopRole.owner);
      await sync.push();
      backend.reachable = false;
      await DesignStore().save(door(), by: WorkshopRole.owner);
      await sync.push();
      expect(sync.state.value.waiting, greaterThan(0));
      expect(sync.state.value.problem, 'network');
      // Still there after more is done.
      await DesignStore().save(door(depth: 88), by: WorkshopRole.owner);
      await sync.push();
      expect(sync.state.value.isDone, isFalse);
      backend.reachable = true;
      await sync.pull();
      expect(sync.state.value.isDone, isTrue);
      expect(backend.design(owner, 'design-front')!['depthMm'], 88);
    });

    test('changed on two devices: both are designs in the list, on the '
        'backend, and the user is told', () async {
      backend.seed(owner, adam().toJson(), door().toJson());
      final told = <(String, String)>[];
      final sync = await freshDevice(onClash: (a, b) => told.add((a, b)));
      await sync.pull();
      await backend.putDesign(
        'design-front',
        jsonEncode(door(depth: 100).toJson()),
        1,
      );
      await DesignStore().save(door(depth: 55), by: WorkshopRole.owner);
      await sync.push();
      await sync.pull();
      await sync.push();
      expect((await DesignStore().load('design-front'))!.depthMm, 100);
      final page = await DesignStore().page(customerId: 'customer-adam');
      expect({for (final d in page.items) d.name}, {
        'Front door',
        'Front door (copy)',
      });
      expect(told, [('Front door', 'Front door (copy)')]);
      final copy = page.items.singleWhere((d) => d.name.endsWith('(copy)'));
      expect(backend.design(owner, copy.id)!['depthMm'], 55);
      expect(sync.state.value.isDone, isTrue);
    });

    test('the backend writing a record in another order is not a change: '
        'nothing goes back and forth', () async {
      final json = door().toJson();
      backend.seed(owner, adam().toJson(), {
        for (final k in json.keys.toList().reversed) k: json[k],
      });
      final sync = await freshDevice();
      await sync.pull();
      final opened = (await DesignStore().load('design-front'))!;
      await DesignStore().save(opened, by: WorkshopRole.owner);
      await sync.push();
      await sync.pull();
      expect(backend.revisionOf(owner, 'design-front'), 1);
    });

    test('money taken for one customer on two devices is all there', () async {
      backend.seed(owner, adam().toJson(), door().toJson());
      PaymentTransaction paid(int cents, int minute) => PaymentTransaction(
        // Each device counts its own, so both call theirs the first.
        id: 'PAY-20261013-0001',
        customerId: 'customer-adam',
        type: PaymentType.payment,
        amountCents: cents,
        at: _at,
        method: PaymentMethod.cash,
        createdAt: _at.add(Duration(minutes: minute)),
      );
      final sync = await freshDevice();
      await sync.pull();
      await backend.putCustomer(
        'customer-adam',
        jsonEncode(
          adam()
              .copyWith(payments: [paid(50000, 1)], phone: '0750')
              .toJson(),
        ),
        1,
      );
      await CustomerStore().record(
        paid(30000, 2),
        by: WorkshopRole.owner,
      );
      await sync.push();
      await sync.pull();
      await sync.push();
      final kept = (await CustomerStore().load('customer-adam'))!;
      expect({for (final t in kept.payments) t.amountCents}, {50000, 30000});
      expect({for (final t in kept.payments) t.id}, hasLength(2));
      expect(kept.phone, '0750');
      final there = jsonDecode(
        backend.customers.values.single['customer-adam']!.value,
      ) as Map;
      expect(there['payments'], hasLength(2));
    });

    test('two devices giving one number to two quotations: both are kept, '
        'and listed', () async {
      String quotation(String customer, int minute) => jsonEncode({
        'id': 'Q-000001',
        'number': 1,
        'customerId': customer,
        'createdAt': _at.add(Duration(minutes: minute)).toIso8601String(),
      });
      const key = '${QuotationStore.keyPrefix}Q-000001';
      backend.seed(owner, adam().toJson(), door().toJson());
      final sync = await freshDevice();
      await sync.pull();
      await backend.putDocument(key, quotation('customer-adam', 1), null);
      await (await prefs()).setString(key, quotation('customer-sara', 2));
      await sync.push();
      await sync.pull();
      await sync.push();
      final docs = backend.documents.values.single;
      expect(docs[key]!.value, contains('customer-adam'));
      expect(
        docs['${QuotationStore.keyPrefix}Q-000002']!.value,
        contains('customer-sara'),
      );
      final p = await prefs();
      expect(
        p.getString('${QuotationStore.indexPrefix}customer-sara'),
        '["Q-000002"]',
      );
    });
  });

  test('a worker\'s device sends nothing the backend keeps', () async {
    final worker = backend.addWorker(owner, 'w@x.test', 'pw');
    backend.current = worker;
    await CustomerStore().save(adam(), by: WorkshopRole.owner);
    final sync = OwnerSync(backend);
    await sync.push();
    expect(sync.unsent.values.toSet(), {'not_owner'});
    expect(backend.customers, isEmpty);
  });

  group('the device', () {
    test('records from before accounts are archived, never deleted', () async {
      SharedPreferences.setMockInitialValues({
        'proframe.design.v2.old': '{"id":"old"}',
        'proframe.language': 'ckb',
      });
      expect(await DeviceData.hasUnclaimed(), isTrue);
      expect(await DeviceData.archive(now: _at), 1);
      final p = await prefs();
      expect(p.getString('proframe.design.v2.old'), isNull);
      expect(
        p.getString(
          '${DeviceData.archivePrefix}${_at.toUtc().toIso8601String()}'
          '.proframe.design.v2.old',
        ),
        '{"id":"old"}',
      );
      expect(p.getString('proframe.language'), 'ckb');
      expect(await DeviceData.archives(), [_at.toUtc().toIso8601String()]);
      expect(
        await DeviceData.bringBack(_at.toUtc().toIso8601String(), 'u'),
        isTrue,
      );
      expect(p.getString('proframe.design.v2.old'), '{"id":"old"}');
    });

    test('clearing a cache clears only the records it cached', () async {
      final p = await prefs();
      await p.setString('proframe.design.v2.x', '{}');
      await p.setString('proframe.language', 'ckb');
      await p.setString(
        '${DeviceData.archivePrefix}a.proframe.design.v2.y',
        '{}',
      );
      await p.setString(
        '${DeviceData.keptLocalPrefix}a.proframe.design.v2.z',
        '{}',
      );
      await DeviceData.clearCache();
      expect(p.getKeys(), {
        'proframe.language',
        '${DeviceData.archivePrefix}a.proframe.design.v2.y',
        '${DeviceData.keptLocalPrefix}a.proframe.design.v2.z',
      });
    });

    test('records nobody claimed are never cleared as a cache', () async {
      await (await prefs()).remove(DeviceData.markerKey);
      await (await prefs()).setString('proframe.design.v2.x', '{}');
      await DeviceData.clearCache();
      expect((await prefs()).getString('proframe.design.v2.x'), '{}');
    });
  });

  group('what an account may do on the device', () {
    Account account(
      AccountRole role, {
      AccountStatus status = AccountStatus.active,
    }) => Account(
      userId: 'u',
      factoryId: 'f',
      factoryName: 'F',
      role: role,
      name: 'N',
      login: 'n@x',
      status: status,
    );

    test('an owner everything; a worker only to look; suspended nothing', () {
      for (final c in Capability.values) {
        expect(account(AccountRole.owner).can(c), isTrue);
        expect(
          account(AccountRole.labour).can(c),
          c == Capability.designsView,
          reason: c.key,
        );
        expect(
          account(AccountRole.owner, status: AccountStatus.suspended).can(c),
          isFalse,
        );
      }
    });

    test('a role the backend does not name is no account', () {
      expect(
        Account.fromJson({'role': 'admin', 'user_id': 'u', 'factory_id': 'f'}),
        isNull,
      );
    });
  });
}
