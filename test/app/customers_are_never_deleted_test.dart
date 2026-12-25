import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:proframe/app/screens/customer_screen.dart';
import 'package:proframe/app/screens/customers_screen.dart';
import 'package:proframe/domain/model/customer.dart';
import 'package:proframe/domain/pricing/pricing_access.dart';
import 'package:proframe/infrastructure/customer_store.dart';
import 'package:proframe/infrastructure/design_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'a_customer_s_page_test.dart' as page;
import 'customers_screen_test.dart' as customers;
import 'the_designs_screen_test.dart' as screen;

// Deleting a customer is offered only where the application has
// administrative deletion — somebody entitled to remove a customer. Since
// Phase 33 it has: `customers.delete`, the owner's and a member of staff's
// only where the owner gives it, checked by the store itself. And even then
// a customer is deleted only when nothing of theirs would go with them — no
// design, payment, receipt, discount, quotation or extra charge — so no
// design and no financial record is ever deleted with a customer. This file
// changed with that, as it said it would: it keeps the one way in narrow.
//
// And whatever else happens, the three operations stay apart: deleting a
// design never deletes a customer, editing a customer never deletes a
// design, and nothing deletes a customer silently.

/// Every line under `lib/` that takes something off the device.
List<(String, String)> removals() => [
  for (final file in Directory('lib').listSync(recursive: true))
    if (file is File && file.path.endsWith('.dart'))
      for (final line in file.readAsLinesSync())
        if (line.contains('prefs.remove(')) (file.path, line.trim()),
];

Future<Map<String, Object?>> customersKept(WidgetTester tester) async =>
    (await tester.runAsync(() async {
      final prefs = await SharedPreferences.getInstance();
      return {
        for (final key in prefs.getKeys())
          if (key.startsWith(CustomerStore.customerKeyPrefix) ||
              key == CustomerStore.indexKey)
            key: prefs.get(key),
      };
    }))!;

Future<Map<String, Object?>> designsKept(WidgetTester tester) async =>
    (await tester.runAsync(() async {
      final prefs = await SharedPreferences.getInstance();
      return {
        for (final key in prefs.getKeys())
          if (key.startsWith(DesignStore.designKeyPrefix) ||
              key == DesignStore.indexKey)
            key: prefs.get(key),
      };
    }))!;

Finder deleting() =>
    find.textContaining(RegExp(r'\b(delete|remove)\b', caseSensitive: false));

// Since Phase 32 the stores ask who is writing (`by:`) and refuse anybody
// without the capability; the writes here are the owner's, who may do
// everything, because what these tests hold is not about permissions.
void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('nothing in the application takes a customer off the device but '
      'deleteCustomer — only a design, the list of designs kept before '
      'customers existed, and a customer with nothing of theirs kept', () {
    final found = removals();
    expect(found, isNotEmpty, reason: 'the scan reads the code');
    for (final (path, line) in found) {
      // Since Phase 36, signed in, the device's records are a cache of what
      // the backend holds, and the backend never deletes a customer (it
      // keeps them, marked). What the cache's own code removes is held
      // below, in `the device's cache removes only what it may`.
      if (path.contains('/infrastructure/cloud/')) continue;
      if (path.endsWith('customer_store.dart')) {
        // The one way a customer goes: their own record, by
        // `deleteCustomer` (held below).
        expect(line, contains('_customerKey(id)'), reason: line);
        continue;
      }
      // A design's record, the list of designs kept before customers, and
      // a deleted design's own price, which goes with it.
      expect(
        line.contains('_designKey(') ||
            line.contains('legacyKey') ||
            line.contains('PriceRecordStore.keyOf('),
        isTrue,
        reason: '$path: $line',
      );
      expect(path, endsWith('design_store.dart'), reason: line);
    }
    // And the customers' own store has one way to remove one, which asks
    // for `customers.delete` before anything else and refuses a customer
    // with anything kept.
    final store = File('lib/infrastructure/customer_store.dart')
        .readAsStringSync();
    expect('.remove('.allMatches(store), hasLength(1));
    expect(
      RegExp(r'Future<[^\n]*> (delete|remove)\w*\(')
          .allMatches(store)
          .map((m) => m.group(0)),
      [contains('deleteCustomer(')],
    );
    final body = store.substring(store.indexOf('deleteCustomer('));
    expect(
      body.indexOf('by.require(Capability.customersDelete)'),
      lessThan(body.indexOf('prefs.remove(')),
    );
    for (final kept in [
      'designs > 0',
      'customer.payments.isNotEmpty',
      'customer.receipts.isNotEmpty',
      'customer.discounts.isNotEmpty',
      'quotations > 0',
      'customer.extras.isNotEmpty',
    ]) {
      expect(body, contains(kept));
    }
  });

  test('the device\'s cache removes only what it may: a cache, only once it '
      'is a cache; a record from before accounts, only once it is copied '
      'aside; a record the backend no longer has, only if unchanged here; '
      'and the session', () {
    String read(String name) =>
        File('lib/infrastructure/cloud/$name').readAsStringSync();
    final lines = [
      for (final (path, line) in removals())
        if (path.contains('/infrastructure/cloud/')) (path, line),
    ];
    expect(lines, isNotEmpty, reason: 'the scan reads the cache\'s code');
    for (final (path, line) in lines) {
      expect(
        path.endsWith('device_data.dart') ||
            path.endsWith('owner_sync.dart') ||
            path.endsWith('supabase_backend.dart'),
        isTrue,
        reason: '$path: $line',
      );
    }
    final device = read('device_data.dart');
    // Clearing is only of a cache: with no marker naming whose it is, the
    // records were made before accounts, and nothing is cleared.
    final clear = device.substring(device.indexOf('clearCache()'));
    expect(
      clear.indexOf('if (prefs.getString(markerKey) == null) return;'),
      lessThan(clear.indexOf('prefs.remove(')),
    );
    // Archiving removes a record only where its copy was kept.
    expect(device, contains('if (ok) await prefs.remove(key);'));
    // Bringing an archive back removes the archive only after every record
    // is back.
    final back = device.substring(device.indexOf('bringBack('));
    expect(
      back.indexOf('await _put(prefs, key.substring'),
      lessThan(back.indexOf('await prefs.remove(key);')),
    );
    // The sync removes a record only where the backend no longer has it and
    // the device had not changed it since.
    final sync = read('owner_sync.dart');
    final gone = sync.substring(
      sync.indexOf('for (final key in gone) {'),
    );
    expect(
      gone.indexOf('was != null && !_differs(local, was)'),
      inInclusiveRange(0, gone.indexOf('prefs.remove(key)')),
    );
    // And what it takes off besides is its own notes, and the two
    // counters, which are worked out again from the records there are.
    expect(
      [
        for (final (p, l) in lines)
          if (p.endsWith('owner_sync.dart')) l,
      ],
      [
        // What was put aside for an owner, once it is back; the mark of how
        // far the device had seen, so everything is asked for again.
        r"await prefs.remove('$asidePrefix$owner');",
        'await prefs.remove(upToKey);',
        'await _quietly(() => prefs.remove(key));',
        'await prefs.remove(QuotationStore.sequenceKey);',
        'await prefs.remove(CustomerStore.receiptSequenceKey);',
      ],
    );
    // The session is the only thing the client removes of its own.
    expect(
      [
        for (final (p, l) in lines)
          if (p.endsWith('supabase_backend.dart')) l,
      ],
      ['await prefs.remove(sessionKey);'],
    );
  });

  testWidgets('the customers list and a customer\'s page offer no way to '
      'delete the customer', (tester) async {
    await customers.keepThreeCustomers();
    await screen.openTheApp(tester, size: const Size(390, 844));
    await customers.toCustomers(tester);
    expect(deleting(), findsNothing);
    // Pressing and holding a customer is not a way in to deleting them.
    await tester.longPress(customers.cardOf('Adam'));
    await tester.pumpAndSettle();
    expect(deleting(), findsNothing);
    expect(find.byType(BottomSheet), findsNothing);
    expect(find.byType(AlertDialog), findsNothing);

    // Holding a customer is taken as a tap — it opens their page, and
    // nothing more.
    if (find.byType(CustomerScreen).evaluate().isEmpty) {
      await page.openCustomer(tester, 'Adam');
    }
    // On Adam's page, before any design's ⋮ is opened, nothing says delete.
    expect(deleting(), findsNothing);
    expect(find.byType(CustomerScreen), findsOneWidget);
  });

  testWidgets('deleting every one of Adam\'s designs deletes no customer — '
      'Adam, Sara and Karwan are kept byte for byte', (tester) async {
    final kept = await customers.keepThreeCustomers();
    await screen.openTheApp(tester, size: const Size(390, 844));
    final before = await customersKept(tester);
    await tester.runAsync(() async {
      final store = DesignStore();
      for (final id in ['adam-0', 'adam-1', 'adam-2', 'adam-3']) {
        await store.remove(id, by: WorkshopRole.owner);
      }
    });
    expect(await customersKept(tester), before);
    expect(await tester.runAsync(() => CustomerStore().count()), 3);
    await customers.toCustomers(tester);
    expect(customers.shown(tester), containsAll(['Adam', 'Sara', 'Karwan']));
    await page.openCustomer(tester, 'Adam');
    expect(find.text('No designs yet'), findsOneWidget);
    expect(
      await tester.runAsync(() => CustomerStore().load(kept['Adam']!.id)),
      isA<Customer>(),
    );
  });

  testWidgets('editing Adam\'s information deletes none of his designs, nor '
      'anybody\'s', (tester) async {
    final kept = await customers.keepThreeCustomers();
    await screen.openTheApp(tester, size: const Size(390, 844));
    final before = await designsKept(tester);
    await tester.runAsync(
      () => CustomerStore().save(
        kept['Adam']!.copyWith(
          name: 'Adam Karim',
          phone: '',
          address: 'Erbil',
          notes: '',
        ),
        by: WorkshopRole.owner,
      ),
    );
    expect(await designsKept(tester), before);
    final adams = await tester.runAsync(
      () => DesignStore().page(customerId: kept['Adam']!.id),
    );
    expect(adams!.total, 4);
  });

  testWidgets('a whole design lifecycle — made, renamed, copied, deleted — '
      'never takes a customer with it', (tester) async {
    final kept = await customers.keepThreeCustomers();
    await screen.openTheApp(tester, size: const Size(390, 844));
    final before = await customersKept(tester);
    await tester.runAsync(() async {
      final store = DesignStore();
      final copy = await store.duplicate('adam-0', by: WorkshopRole.owner);
      await store.retitle(
        'adam-1',
        'Front Entrance Door - New PVC',
        by: WorkshopRole.owner,
      );
      await store.remove(copy!.id, by: WorkshopRole.owner);
      await store.remove('sara-0', by: WorkshopRole.owner);
    });
    expect(await customersKept(tester), before);
    expect(
      await tester.runAsync(() => CustomerStore().load(kept['Sara']!.id)),
      isA<Customer>(),
      reason: 'Sara stays with no designs',
    );
    await customers.toCustomers(tester);
    expect(find.byType(CustomersScreen), findsOneWidget);
    expect(customers.shown(tester), containsAll(['Adam', 'Sara', 'Karwan']));
  });
}
