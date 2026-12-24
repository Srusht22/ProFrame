import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:proframe/app/state/workspace.dart';
import 'package:proframe/domain/dimensions/measurements.dart';
import 'package:proframe/domain/geometry/vec2.dart';
import 'package:proframe/domain/model/elements.dart';
import 'package:proframe/domain/pricing/pricing_access.dart';
import 'package:proframe/domain/site/homography.dart';
import 'package:proframe/domain/site/site_photo.dart';
import 'package:proframe/infrastructure/cloud/device_data.dart';
import 'package:proframe/infrastructure/site_photo_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

// The user's words, over a picture of a tablet with a wall photographed on
// it: *we took a picture of the place that we want to make a door for and
// drew some lines for its height and its width, and automatically the app
// made labels for writing the numbers down; and we make the way it opens.*
//
// What is marked on a photograph is the user's, exactly as a line on the
// sheet is: nothing is read out of the picture, a size nobody wrote is not
// made up, and a design already drawn is never drawn over.

SitePhoto _photo({
  SitePlace? place,
  List<SiteLine> lines = const [],
  String id = 'site-1',
  String designId = 'design-1',
}) => SitePhoto(
  id: id,
  designId: designId,
  takenAt: DateTime(2026, 12, 24, 9),
  width: 1600,
  height: 1200,
  place: place,
  lines: lines,
);

/// A door's hole in a wall, photographed from the side.
SitePlace _hole({SiteOpening? opens}) => SitePlace(
  corners: const [
    Vec2(300, 200),
    Vec2(720, 260),
    Vec2(710, 1050),
    Vec2(290, 1130),
  ],
  opens: opens,
);

ProviderContainer _begun(DesignKind kind) {
  final c = ProviderContainer();
  addTearDown(c.dispose);
  c.read(workspaceProvider.notifier).startDesign(kind);
  return c;
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('what is marked', () {
    test('is kept whole through a save and a load', () {
      final photo =
          _photo(
            place: _hole(opens: SiteOpening.left)
                .sized(SiteSide.top, 900)
                .sized(SiteSide.right, 2102.5),
            lines: const [
              SiteLine(id: 'l', a: Vec2(0, 0), b: Vec2(10, 200), valueMm: 2600),
              SiteLine(id: 'm', a: Vec2(0, 0), b: Vec2(200, 10)),
            ],
          ).copyWith(
            notes: const [SiteNote(id: 'n', at: Vec2(5, 6), text: 'کارەبا')],
          );
      final back = SitePhoto.fromJson(jsonDecode(jsonEncode(photo.toJson())))!;
      expect(jsonEncode(back.toJson()), jsonEncode(photo.toJson()));
    });

    test('a line across is a width and a line down a height, each size once '
        'and none made up', () {
      final photo = _photo(
        place: _hole()
            .sized(SiteSide.top, 900)
            .sized(SiteSide.bottom, 915)
            .sized(SiteSide.left, 2100)
            .sized(SiteSide.right, 2100),
        lines: const [
          SiteLine(id: 'a', a: Vec2(0, 0), b: Vec2(400, 60), valueMm: 3400),
          SiteLine(id: 'b', a: Vec2(0, 0), b: Vec2(20, 500), valueMm: 2600),
          SiteLine(id: 'c', a: Vec2(0, 0), b: Vec2(20, 500)),
        ],
      );
      expect(photo.widths, [900, 915, 3400]);
      expect(photo.heights, [2100, 2600]);
      expect(_photo(place: _hole()).widths, isEmpty);
    });

    test('what is not a photograph\'s record is no photograph', () {
      for (final bad in [
        null,
        3,
        <String, Object?>{},
        {'id': 'a', 'designId': 'b', 'width': 0, 'height': 3},
        {'id': 'a', 'designId': 'b', 'width': 'x', 'height': 3},
      ]) {
        expect(SitePhoto.fromJson(bad), isNull);
      }
      final odd = SitePhoto.fromJson({
        'id': 'a',
        'designId': 'b',
        'width': 10,
        'height': 10,
        'place': {
          'corners': [
            [1, 2],
          ],
        },
        'lines': [
          7,
          {
            'id': 'l',
            'a': [0, 0],
            'b': [1, 1],
            'mm': -4,
          },
        ],
      })!;
      expect(odd.place, isNull);
      expect(odd.lines.single.valueMm, isNull);
    });
  });

  test('the perspective takes each corner exactly to its own, and a point '
      'between them between them', () {
    const from = [Vec2(0, 0), Vec2(900, 0), Vec2(900, 2100), Vec2(0, 2100)];
    final to = _hole().corners;
    final h = Homography.between(from, to)!;
    for (var i = 0; i < 4; i++) {
      expect(h.apply(from[i]).distanceTo(to[i]), lessThan(1e-6));
    }
    final middle = h.apply(const Vec2(450, 1050));
    expect(middle.x, inExclusiveRange(290, 720));
    expect(middle.y, inExclusiveRange(200, 1130));
    expect(_hole().isConvex, isTrue);
    // Four corners in one line are no place at all.
    expect(
      Homography.between(from, const [
        Vec2(0, 0),
        Vec2(1, 0),
        Vec2(2, 0),
        Vec2(3, 0),
      ]),
      isNull,
    );
  });

  group('put into the design', () {
    test('an empty sheet is drawn as the user would draw it: the place, its '
        'sizes and the way it opens', () {
      for (final (kind, way, mechanism) in [
        (DesignKind.door, SiteOpening.right, OpeningMechanism.hingedLeft),
        (DesignKind.window, SiteOpening.left, OpeningMechanism.hingedRight),
        (DesignKind.window, SiteOpening.up, OpeningMechanism.bottomHung),
        (DesignKind.window, SiteOpening.down, OpeningMechanism.topHung),
        (DesignKind.sliding, SiteOpening.left, OpeningMechanism.slidingLeft),
        (DesignKind.angled, SiteOpening.right, OpeningMechanism.hingedLeft),
      ]) {
        final c = _begun(kind);
        final controller = c.read(workspaceProvider.notifier);
        expect(
          controller.usePlace(_hole(opens: way), widthMm: 900, heightMm: 2100),
          isNull,
        );
        final d = c.read(workspaceProvider).design;
        expect(d.widthMm, closeTo(900, 1e-6), reason: kind.name);
        expect(d.heightMm, closeTo(2100, 1e-6));
        expect(d.openings.single.mechanism, mechanism);
        // Two strokes, and nothing the user did not mark.
        expect(d.sketch.strokes, hasLength(2));
        expect(d.dividers, isEmpty);
        expect(d.sections, hasLength(1));
        // Both sizes given, so neither is asked again.
        expect(Measurements.knowsOverall(d, MeasureAxis.across), isTrue);
        expect(Measurements.knowsOverall(d, MeasureAxis.down), isTrue);
        // One step to take back, and reading it again is the same design.
        controller.readDrawing();
        final again = c.read(workspaceProvider).design;
        expect(again.widthMm, closeTo(900, 1e-6));
        controller
          ..undo()
          ..undo();
        expect(c.read(workspaceProvider).design.sketch.strokes, isEmpty);
        expect(controller.canUndo, isFalse);
      }
    });

    test('nothing is opened where nobody said it opens, and a size not '
        'written is still asked for', () {
      final c = _begun(DesignKind.window);
      c.read(workspaceProvider.notifier).usePlace(_hole(), widthMm: 900);
      final d = c.read(workspaceProvider).design;
      expect(d.openings, isEmpty);
      expect(d.widthMm, closeTo(900, 1e-6));
      expect(Measurements.knowsOverall(d, MeasureAxis.across), isTrue);
      expect(Measurements.knowsOverall(d, MeasureAxis.down), isFalse);
      // In the proportion of the place, not a size chosen for it.
      expect(
        d.heightMm / d.widthMm,
        closeTo(_hole().seen(level: false) / _hole().seen(level: true), 1e-6),
      );
    });

    test('a design already drawn is only given the sizes', () {
      final c = _begun(DesignKind.window);
      final controller = c.read(workspaceProvider.notifier)
        ..usePlace(
          _hole(opens: SiteOpening.right),
          widthMm: 900,
          heightMm: 2100,
        );
      final before = c.read(workspaceProvider).design;
      controller.usePlace(
        _hole(opens: SiteOpening.left),
        widthMm: 1000,
        heightMm: 2000,
      );
      final after = c.read(workspaceProvider).design;
      expect(after.widthMm, closeTo(1000, 1e-6));
      expect(after.heightMm, closeTo(2000, 1e-6));
      expect(after.sketch.strokes, hasLength(2));
      expect(after.openings.single.id, before.openings.single.id);
      expect(after.openings.single.mechanism, OpeningMechanism.hingedLeft);
    });
  });

  group('kept on the device', () {
    final picture = Uint8List.fromList([1, 2, 3, 250]);

    test('beside the designs and never in them, the oldest first, each with '
        'its own design', () async {
      final store = SitePhotoStore();
      const owner = WorkshopRole.owner;
      await store.add(_photo(), picture, by: owner);
      await store.add(
        _photo(id: 'site-2', designId: 'design-2'),
        picture,
        by: owner,
      );
      await store.save(
        _photo(place: _hole().sized(SiteSide.top, 900)),
        by: owner,
      );
      final mine = await store.of('design-1', by: owner);
      expect(mine.single.widths, [900]);
      // Marking it keeps the picture.
      expect(await store.picture('site-1', by: owner), picture);

      // Not one of the records an account sends, clears or moves aside.
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getKeys(), isNotEmpty);
      expect(prefs.getKeys().where(DeviceData.isRecord), isEmpty);

      await store.discardOf('design-1', by: owner);
      expect(await store.of('design-1', by: owner), isEmpty);
      expect(await store.picture('site-1', by: owner), isNull);
      expect(await store.of('design-2', by: owner), hasLength(1));
    });

    test('and only by somebody who may change the design', () async {
      final store = SitePhotoStore();
      const looking = _Looking();
      await store.add(_photo(), picture, by: WorkshopRole.owner);
      expect(await store.of('design-1', by: looking), hasLength(1));
      await expectLater(
        store.add(_photo(id: 'x'), picture, by: looking),
        throwsA(isA<AccessDenied>()),
      );
      await expectLater(
        store.save(_photo(), by: looking),
        throwsA(isA<AccessDenied>()),
      );
      await expectLater(
        store.discard('site-1', by: looking),
        throwsA(isA<AccessDenied>()),
      );
      expect(await store.of('design-1', by: looking), hasLength(1));
    });
  });
}

class _Looking implements Authority {
  const _Looking();
  @override
  String get label => 'Looking';
  @override
  bool can(Capability capability) => capability == Capability.designsView;
}
