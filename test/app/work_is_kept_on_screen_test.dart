// Whether the user's work is kept, said on the real application: a device
// that has no room, a phone with no internet, and the same designs on every
// device of one owner.
import 'dart:convert';

import 'package:flutter/material.dart' hide factory;
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:proframe/app/screens/app_menu.dart';
import 'package:proframe/app/screens/customers_screen.dart';
import 'package:proframe/app/screens/keeping_strip.dart';
import 'package:proframe/app/state/cloud.dart';
import 'package:proframe/app/state/kept_online.dart';
import 'package:proframe/app/state/workspace.dart';
import 'package:proframe/domain/model/design.dart';
import 'package:proframe/domain/pricing/pricing_access.dart';
import 'package:proframe/infrastructure/design_store.dart';
import 'package:proframe/infrastructure/room/kept_preferences.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shared_preferences_platform_interface/shared_preferences_platform_interface.dart';

import '../infrastructure/what_the_device_refused_test.dart' show FullDevice;
import 'accounts_and_approvals_on_screen_test.dart'
    show factory, frontDoor, openApp, signIn, signOut;

void noOverflow(WidgetTester tester) {
  expect(tester.takeException(), isNull);
  for (final r in tester.allRenderObjects.whereType<RenderFlex>()) {
    expect(r.toStringShort(), isNot(contains('OVERFLOWING')));
  }
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    SaveTrouble.instance.clear();
  });
  tearDown(SaveTrouble.instance.clear);

  for (final size in const [Size(360, 740), Size(1280, 860)]) {
    testWidgets('a device with no room says so, wherever the user is, until '
        'it is kept — ${size.width}', (tester) async {
      final device = FullDevice();
      SharedPreferencesStorePlatform.instance = device;
      KeptPreferences.install();
      SharedPreferences.resetStatic();
      await openApp(tester, null, size: size);
      expect(find.byKey(KeepingStrip.notKeptKey), findsNothing);

      device.full = true;
      await DesignStore().save(
        Design.fromJson(frontDoor()),
        by: WorkshopRole.owner,
      );
      await tester.pumpAndSettle();
      expect(find.byKey(KeepingStrip.notKeptKey), findsOneWidget);
      expect(find.byType(CustomersScreen), findsOneWidget);
      noOverflow(tester);
      // Heard by a screen reader, and above the page.
      expect(find.bySemanticsLabel(RegExp('^Not saved')), findsOneWidget);
      expect(find.bySemanticsLabel('Try again'), findsOneWidget);
      expect(tester.getTopLeft(find.byKey(KeepingStrip.notKeptKey)).dy, 0);

      // Trying again while there is still no room goes on saying it.
      await tester.tap(find.byKey(KeepingStrip.buttonKey));
      await tester.pumpAndSettle();
      expect(find.byKey(KeepingStrip.notKeptKey), findsOneWidget);

      device.full = false;
      await tester.tap(find.byKey(KeepingStrip.buttonKey));
      await tester.pumpAndSettle();
      expect(find.byKey(KeepingStrip.notKeptKey), findsNothing);
      SharedPreferences.resetStatic();
      expect(await DesignStore().load('design-front'), isNotNull);
    });
  }

  testWidgets('with no internet the owner is told what is waiting, and it is '
      'sent by itself when it is back', (tester) async {
    final f = factory();
    final c = await openApp(tester, f.backend, size: const Size(390, 844));
    await signIn(tester, 'soran@x.test', 'owner-pass');
    expect(find.byKey(KeepingStrip.waitingKey), findsNothing);
    f.backend.reachable = false;
    final store = c.read(designStoreProvider);
    final door = (await store.load('design-front'))!;
    await store.save(door.copyWith(depthMm: 91), by: WorkshopRole.owner);
    await tester.pumpAndSettle();
    expect(find.byKey(KeepingStrip.waitingKey), findsOneWidget);
    expect(find.textContaining('1 change is waiting'), findsOneWidget);
    noOverflow(tester);

    f.backend.reachable = true;
    await tester.pump(OnlineKeeper.every);
    await tester.pumpAndSettle();
    expect(find.byKey(KeepingStrip.waitingKey), findsNothing);
    expect(f.backend.design(f.owner, 'design-front')!['depthMm'], 91);
    // And the menu says all of it is online.
    await tester.tap(find.byKey(AppMenu.buttonKey).first);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Everything is saved online'),
      120,
      scrollable: find.descendant(
        of: find.byKey(AppMenu.listKey),
        matching: find.byType(Scrollable),
      ),
    );
    noOverflow(tester);
  });

  testWidgets('a design drawn on one device is on the next one signed in, '
      'and a change made there comes back by itself', (tester) async {
    final f = factory();
    // The phone.
    final phone = await openApp(tester, f.backend, size: const Size(390, 844));
    await signIn(tester, 'soran@x.test', 'owner-pass');
    await phone
        .read(designStoreProvider)
        .save(
          Design.fromJson(frontDoor(id: 'design-2', name: 'Basement Door')),
          by: WorkshopRole.owner,
        );
    await tester.pumpAndSettle();
    expect(f.backend.design(f.owner, 'design-2')!['name'], 'Basement Door');
    await signOut(tester);

    // The laptop, with nothing on it.
    await tester.pumpWidget(const SizedBox());
    SharedPreferences.setMockInitialValues({});
    final laptop = await openApp(tester, f.backend);
    await signIn(tester, 'soran@x.test', 'owner-pass');
    final store = laptop.read(designStoreProvider);
    expect((await store.load('design-2'))!.name, 'Basement Door');

    // Open there, and changed from the iPad: what is in hand follows, and
    // nothing of it is sent back.
    laptop.read(workspaceProvider.notifier).openDesign(
      (await store.load('design-2'))!,
    );
    final theirs = f.backend.design(f.owner, 'design-2')!;
    await f.backend.putDesign(
      'design-2',
      jsonEncode({...theirs, 'depthMm': 104}),
      f.backend.revisionOf(f.owner, 'design-2'),
    );
    final revision = f.backend.revisionOf(f.owner, 'design-2');
    await tester.pump(OnlineKeeper.every);
    await tester.pumpAndSettle();
    expect(laptop.read(workspaceProvider).design.depthMm, 104);
    await tester.pump(OnlineKeeper.every);
    await tester.pumpAndSettle();
    expect(f.backend.revisionOf(f.owner, 'design-2'), revision);
  });

  testWidgets('one design changed on two devices: the user is told both are '
      'kept', (tester) async {
    final f = factory();
    final c = await openApp(tester, f.backend, size: const Size(360, 740));
    await signIn(tester, 'soran@x.test', 'owner-pass');
    final theirs = f.backend.design(f.owner, 'design-front')!;
    await f.backend.putDesign(
      'design-front',
      jsonEncode({...theirs, 'depthMm': 104}),
      1,
    );
    final store = c.read(designStoreProvider);
    final mine = (await store.load('design-front'))!.copyWith(depthMm: 66);
    await store.save(mine, by: WorkshopRole.owner);
    await tester.pumpAndSettle();
    expect(find.byKey(KeepingStrip.clashKey), findsOneWidget);
    expect(find.textContaining('Front door (copy)'), findsWidgets);
    noOverflow(tester);
    expect((await store.page()).total, 2);
    expect((await store.load('design-front'))!.depthMm, 104);
    expect(c.read(ownerSyncProvider)!.state.value.isDone, isTrue);
    await tester.tap(find.byKey(KeepingStrip.buttonKey));
    await tester.pumpAndSettle();
    expect(find.byKey(KeepingStrip.clashKey), findsNothing);
  });
}
