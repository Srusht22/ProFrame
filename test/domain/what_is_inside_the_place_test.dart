import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:proframe/app/state/workspace.dart';
import 'package:proframe/domain/dimensions/measurements.dart';
import 'package:proframe/domain/geometry/vec2.dart';
import 'package:proframe/domain/model/design.dart';
import 'package:proframe/domain/model/elements.dart';
import 'package:proframe/domain/model/infill.dart';
import 'package:proframe/domain/model/materials.dart';
import 'package:proframe/domain/site/site_photo.dart';
import 'package:proframe/domain/site/site_plan.dart';
import 'package:proframe/domain/solid/mesh_builder.dart';
import 'package:shared_preferences/shared_preferences.dart';

// The user's words: *when I take a photo by the camera I cannot refer that
// the opening part, and is it contain another line, panel, tool, etc.*
//
// So inside the place on a photograph a line can be drawn, a part said to
// open, and what fills each part and what works it chosen — by the rules
// the sheet is read by, because it is a sheet.

/// A 160 by 200 cm hole, photographed from the side.
SitePlace place({SiteOpening? opens}) => SitePlace(
  corners: const [
    Vec2(300, 200),
    Vec2(920, 260),
    Vec2(910, 1050),
    Vec2(290, 1130),
  ],
  sizes: const {SiteSide.top: 1600, SiteSide.left: 2000},
  opens: opens,
);

ProviderContainer begun(DesignKind kind) {
  final c = ProviderContainer();
  addTearDown(c.dispose);
  c.read(workspaceProvider.notifier).startDesign(kind);
  return c;
}

Design blank(DesignKind kind) => begun(kind).read(workspaceProvider).design;

/// An upright at [x], drawn as a hand does: a little short, a little out.
Design upright(Design plan, double x, {String id = 'm'}) =>
    SitePlan.withLine(plan, Vec2(x, 20), Vec2(x + 12, 1960), id: id)!;

SectionElement at(Design plan, double x, double y) =>
    SitePlan.partAt(plan, Vec2(x, y))!;

/// Everything built, but for what an id is.
String built(Design d) => jsonEncode([
  d.frame!.outline.toJson(),
  for (final b in d.dividers) [b.id, b.parentId, b.a.toJson(), b.b.toJson()],
  for (final s in d.sections)
    [s.parentId, s.outline.toJson(), s.finish.toJson()],
  for (final o in d.openings) o.toJson(),
  for (final h in d.hardware) h.toJson(),
]);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test(
    'a place is seen square on, and a point goes to the picture and back',
    () {
      final p = place();
      final plan = SitePlan.of(p, blank(DesignKind.window));
      expect(plan.widthMm, closeTo(1600, 1e-6));
      expect(plan.heightMm, closeTo(2000, 1e-6));
      final laid = SitePlan.laidIn(plan, p)!;
      expect(
        laid.onto.apply(const Vec2(1600, 2000)).distanceTo(p.corners[2]),
        lessThan(1e-6),
      );
      final back = laid.back.apply(laid.onto.apply(const Vec2(400, 700)));
      expect(back.distanceTo(const Vec2(400, 700)), lessThan(1e-6));
      // Corners in one line are nothing a plan could be laid in.
      expect(
        SitePlan.laidIn(
          plan,
          p.copyWith(
            corners: const [Vec2(0, 0), Vec2(1, 0), Vec2(2, 0), Vec2(3, 0)],
          ),
        ),
        isNull,
      );
    },
  );

  test('one part opens and the other does not; a line drawn in it is its own, '
      'glass over panel, and the handle', () {
    var plan = upright(SitePlan.of(place(), blank(DesignKind.door)), 700);
    expect(plan.topLevelSections, hasLength(2));
    expect(plan.openings, isEmpty, reason: 'nobody has said it opens');

    // The right part is the opening.
    plan = SitePlan.opened(
      plan,
      const Vec2(1200, 900),
      const Vec2(1200, 900),
      SiteOpening.left,
      id: 'o',
    )!;
    final opening = plan.openings.single;
    expect(opening.mechanism, OpeningMechanism.hingedRight);
    expect(opening.sectionId, at(plan, 1200, 900).id);
    expect(SitePlan.wayOf(opening), SiteOpening.left);

    // A rail in it, stopped short of its far side.
    plan = SitePlan.withLine(
      plan,
      const Vec2(800, 1200),
      const Vec2(1450, 1190),
      id: 'r',
    )!;
    final rail = plan.dividers.singleWhere((d) => d.fromStrokeId == 'r');
    expect(rail.parentId, opening.id);
    expect(plan.topLevelDividers, hasLength(1));
    expect(plan.topLevelSections, hasLength(2));
    expect(Infill.partsOf(plan), hasLength(3));

    plan = SitePlan.filled(
      plan,
      at(plan, 1200, 1600).id,
      PanelColour.white.finish,
    );
    plan = SitePlan.furnished(plan, opening.id, handle: HardwareKind.knob);
    expect(at(plan, 1200, 1600).finish.material, MaterialKind.panel);
    expect(Infill.isGlass(at(plan, 1200, 500).finish), isTrue);
    expect(Infill.isGlass(at(plan, 300, 900).finish), isTrue);
    expect(
      plan.hardware.where((h) => h.kind == HardwareKind.knob),
      hasLength(1),
    );
    expect(plan.hardware.every((h) => h.parentId == opening.id), isTrue);

    // Kept with the photograph, and back whole.
    final photo = SitePhoto(
      id: 'p',
      designId: 'd',
      takenAt: DateTime(2026, 12, 24),
      width: 1600,
      height: 1200,
      place: place().planned(plan),
    );
    final again = SitePhoto.fromJson(jsonDecode(jsonEncode(photo.toJson())))!;
    expect(jsonEncode(again.toJson()), jsonEncode(photo.toJson()));
    expect(built(again.place!.plan!), built(plan));

    // Into an empty design: exactly that, one step back, and the same when
    // the sheet is read again.
    final c = begun(DesignKind.door);
    final controller = c.read(workspaceProvider.notifier);
    expect(
      controller.usePlace(again.place, widthMm: 1600, heightMm: 2000),
      isNull,
    );
    Design design() => c.read(workspaceProvider).design;
    expect(built(design()), built(plan));
    expect(Measurements.knowsOverall(design(), MeasureAxis.across), isTrue);
    expect(design().construction, Construction.both);
    expect(design().partsAsked, isTrue, reason: 'said on the photograph');
    expect(design().sketchUnread, isFalse);
    expect(MeshBuilder.build(design()).isEmpty, isFalse);
    controller.readDrawing();
    expect(design().openings.single.handleKind, HardwareKind.knob);
    expect(design().dividers.map((d) => d.parentId), [null, opening.id]);
    expect(at(design(), 1200, 1600).finish.material, MaterialKind.panel);
    controller
      ..undo()
      ..undo();
    expect(design().sketch.strokes, isEmpty);
    expect(controller.canUndo, isFalse);
  });

  test('a place said to open as a whole keeps opening, and a line drawn in it '
      'is the opening\'s', () {
    final plan = SitePlan.withLine(
      SitePlan.of(place(opens: SiteOpening.right), blank(DesignKind.window)),
      const Vec2(60, 800),
      const Vec2(1500, 810),
      id: 'r',
    )!;
    expect(plan.openings.single.mechanism, OpeningMechanism.hingedLeft);
    expect(plan.dividers.single.parentId, plan.openings.single.id);
    expect(plan.topLevelSections, hasLength(1));
  });

  test('a finger drawn over several parts makes them one opening with the '
      'lines between them inside it, however they were filled', () {
    var plan = upright(SitePlan.of(place(), blank(DesignKind.window)), 700);
    plan = SitePlan.withLine(
      plan,
      const Vec2(720, 700),
      const Vec2(1580, 700),
      id: 'r1',
    )!;
    plan = SitePlan.withLine(
      plan,
      const Vec2(720, 1300),
      const Vec2(1580, 1300),
      id: 'r2',
    )!;
    expect(plan.topLevelSections, hasLength(4));
    plan = SitePlan.filled(
      plan,
      at(plan, 1200, 1700).id,
      PanelColour.brown.finish,
    );
    plan = SitePlan.filled(
      plan,
      at(plan, 300, 900).id,
      GlassLook.frosted.finish,
    );
    // One of them already opened by itself.
    plan = SitePlan.opened(
      plan,
      const Vec2(1200, 300),
      const Vec2(1200, 300),
      SiteOpening.up,
      id: 'first',
    )!;
    final fixed = at(plan, 300, 900);

    final next = SitePlan.opened(
      plan,
      const Vec2(1000, 200),
      const Vec2(1300, 1800),
      SiteOpening.right,
      id: 'o',
    )!;
    expect(next.openings, hasLength(1));
    expect(next.topLevelSections, hasLength(2));
    expect(next.topLevelDividers, hasLength(1));
    expect(next.dividers.where((d) => d.parentId == 'opening-o'), hasLength(2));
    expect(at(next, 1200, 1700).finish, PanelColour.brown.finish);
    expect(at(next, 300, 900).finish, GlassLook.frosted.finish);
    expect(
      jsonEncode(at(next, 300, 900).outline.toJson()),
      jsonEncode(fixed.outline.toJson()),
      reason: 'the fixed part beside it is not touched',
    );

    // And a reading of that sheet says the same.
    final c = begun(DesignKind.window);
    final controller = c.read(workspaceProvider.notifier)
      ..usePlace(place().planned(next), widthMm: 1600, heightMm: 2000)
      ..readDrawing();
    final design = c.read(workspaceProvider).design;
    expect(controller.mayEdit, isTrue);
    expect(design.openings.single.sectionId, isNotEmpty);
    expect(design.topLevelSections, hasLength(2));
    expect(Infill.partsOf(design), hasLength(4));
  });

  test('parts a line runs on past are not one opening, and are left as they '
      'are', () {
    var plan = SitePlan.withLine(
      SitePlan.of(place(), blank(DesignKind.window)),
      const Vec2(30, 900),
      const Vec2(1570, 900),
      id: 'rail',
    )!;
    plan = SitePlan.withLine(
      plan,
      const Vec2(800, 930),
      const Vec2(800, 1970),
      id: 'post',
    )!;
    expect(plan.topLevelSections, hasLength(3));
    // The top and the lower left: the rail runs on over the lower right.
    expect(
      SitePlan.opened(
        plan,
        const Vec2(200, 400),
        const Vec2(400, 1500),
        SiteOpening.right,
        id: 'o',
      ),
      isNull,
    );
    // The two below are one.
    final both = SitePlan.opened(
      plan,
      const Vec2(200, 1500),
      const Vec2(1300, 1500),
      SiteOpening.right,
      id: 'o',
    )!;
    expect(both.topLevelSections, hasLength(2));
    expect(both.openings.single.sectionId, isNot(at(both, 800, 400).id));
  });

  test('turned, closed, a line moved and a line taken out each change that '
      'and nothing else', () {
    var plan = upright(SitePlan.of(place(), blank(DesignKind.both)), 700);
    plan = SitePlan.opened(
      plan,
      const Vec2(300, 900),
      const Vec2(300, 900),
      SiteOpening.right,
      id: 'o',
    )!;
    plan = SitePlan.withLine(
      plan,
      const Vec2(60, 1000),
      const Vec2(600, 1000),
      id: 'r',
    )!;
    final id = plan.openings.single.id;
    expect(plan.kindOf(plan.openings.single), isNull);
    plan = SitePlan.furnished(plan, id, kind: DesignKind.door);
    expect(plan.hardware.any((h) => h.kind == HardwareKind.lock), isTrue);

    final turned = SitePlan.turned(plan, id, SiteOpening.left);
    expect(turned.openings.single.id, id);
    expect(turned.openings.single.mechanism, OpeningMechanism.hingedRight);
    expect(turned.openings.single.kind, DesignKind.door);
    expect(turned.dividers.map((d) => d.parentId), [null, id]);

    final closed = SitePlan.turned(turned, id, null);
    expect(closed.openings, isEmpty);
    expect(closed.hardware, isEmpty);
    expect(closed.topLevelSections, hasLength(2));
    expect(Infill.partsOf(closed), hasLength(3), reason: 'its line stays');

    final post = plan.topLevelDividers.single;
    final moved = SitePlan.moved(plan, post.id, const Vec2(900, 500));
    expect(moved.dividerById(post.id)!.segment.midpoint.x, closeTo(900, 1));
    expect(moved.openings.single.id, id);
    // Its ink went with it, so a reading leaves it there.
    final ink = moved.sketch.byId('m')!;
    expect(ink.points.every((p) => (p.x - 900).abs() < 15), isTrue);

    final without = SitePlan.withoutLine(
      plan,
      plan.dividers.singleWhere((d) => d.parentId == id).id,
    );
    expect(without.sketch.byId('r'), isNull);
    expect(Infill.partsOf(without), hasLength(2));
    expect(without.openings.single.id, id);
  });

  test('a sliding design\'s part slides the way the mark points', () {
    var plan = upright(SitePlan.of(place(), blank(DesignKind.sliding)), 800);
    plan = SitePlan.opened(
      plan,
      const Vec2(300, 900),
      const Vec2(300, 900),
      SiteOpening.right,
      id: 'o',
    )!;
    expect(plan.openings.single.mechanism, OpeningMechanism.slidingRight);
    expect(plan.hardware.single.kind, HardwareKind.pull);
  });

  test('an angled design keeps the slope of a line, and a line outside the '
      'place is none', () {
    final plan = SitePlan.of(place(), blank(DesignKind.angled));
    final sloped = SitePlan.withLine(
      plan,
      const Vec2(30, 600),
      const Vec2(1570, 1000),
      id: 'r',
    )!;
    final bar = sloped.dividers.single.segment;
    expect(
      (bar.b.y - bar.a.y) / (bar.b.x - bar.a.x),
      closeTo(400 / 1540, 0.01),
    );
    expect(
      SitePlan.withLine(
        plan,
        const Vec2(-400, 0),
        const Vec2(-300, 900),
        id: 'x',
      ),
      isNull,
    );
  });

  test('a design already drawn is only given the sizes, until the user says to '
      'draw it again', () {
    final c = begun(DesignKind.window);
    final controller = c.read(workspaceProvider.notifier)
      ..usePlace(place(opens: SiteOpening.right), widthMm: 900, heightMm: 2100);
    Design design() => c.read(workspaceProvider).design;
    final before = design();
    final plan = upright(SitePlan.of(place(), before), 700);
    controller.usePlace(place().planned(plan), widthMm: 1000);
    expect(design().dividers, isEmpty);
    expect(design().openings.single.id, before.openings.single.id);

    controller.usePlace(
      place().planned(plan),
      widthMm: 1600,
      heightMm: 2000,
      redraw: true,
    );
    expect(design().dividers, hasLength(1));
    expect(design().openings, isEmpty);
    expect(design().id, before.id);
    expect(design().widthMm, closeTo(1600, 1e-6));
    controller.undo();
    expect(design().widthMm, closeTo(1000, 1e-6), reason: 'one step back');
    expect(design().openings.single.id, before.openings.single.id);
  });

  test('a plan that cannot be read leaves the place', () {
    final json = place().toJson();
    for (final bad in [
      3,
      <String, Object?>{},
      {'id': 4},
    ]) {
      final back = SitePlace.fromJson({...json, 'plan': bad})!;
      expect(back.plan, isNull);
      expect(back.sizes[SiteSide.top], 1600);
    }
  });
}
