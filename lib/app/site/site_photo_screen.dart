import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/geometry/polygon.dart';
import '../../domain/geometry/vec2.dart';
import '../../domain/model/design.dart';
import '../../domain/model/infill.dart';
import '../../domain/pricing/pricing_access.dart';
import '../../domain/site/site_photo.dart';
import '../../domain/site/site_plan.dart';
import '../../domain/site/site_to_design.dart';
import '../../infrastructure/site_photo_store.dart';
import '../canvas/view_transform.dart';
import '../l10n/l10n.dart';
import '../screens/app_menu.dart';
import '../state/access.dart';
import '../state/workspace.dart';
import '../theme/app_theme.dart';
import '../viewer/spent_pictures.dart';
import 'design_in_place.dart';
import 'site_dialogs.dart';
import 'site_part_sheet.dart';
import 'site_photo_painter.dart';
import 'site_picture.dart';

/// Where the photographs are kept.
final sitePhotoStoreProvider = Provider<SitePhotoStore>(
  (ref) => SitePhotoStore(),
);

/// What a finger on the photograph does.
enum SiteTool { move, place, line, opening, measure, note }

/// The photographs of the place a design is for.
///
/// The user's words, over a picture of a tablet with a door's opening
/// photographed on it and lines drawn round it: *we took a picture of the
/// place we want to make a door for and drew some lines for its height and
/// its width, and automatically the app made labels for writing the numbers
/// down — it is so useful to look at the place again and see what is round
/// it.*
///
/// So a photograph is taken here, or picked; the place is marked on it with
/// one drag, its four corners then put exactly where they belong; every side
/// has its label at once; what is inside it is marked there too — its lines,
/// the part that opens, glass or panel, the handle (`SitePlan`); and the
/// design is shown standing in it. **What is
/// marked reaches the design only when the user presses Use in my design**,
/// and it goes the way anything the user gives goes: drawn on an empty
/// sheet as they would draw it, or given as sizes to the drawing that is
/// there (`SiteToDesign`).
class SitePhotoScreen extends ConsumerStatefulWidget {
  const SitePhotoScreen({super.key});

  static const buttonKey = ValueKey('site-photo');
  static const takeKey = ValueKey('site-take');
  static const chooseKey = ValueKey('site-choose');
  static const addKey = ValueKey('site-add');
  static const deleteKey = ValueKey('site-delete');
  static const useKey = ValueKey('site-use');
  static const seeKey = ValueKey('site-see');
  static const undoKey = ValueKey('site-undo');
  static const removeKey = ValueKey('site-remove');
  static const pictureKey = ValueKey('site-picture');
  static const wholeKey = ValueKey('site-whole');
  static ValueKey<String> toolKey(SiteTool t) =>
      ValueKey('site-tool-${t.name}');
  static ValueKey<String> opensKey(SiteOpening? way) =>
      ValueKey('site-opens-${way?.name}');
  static ValueKey<String> photoKey(int i) => ValueKey('site-photo-$i');

  static Future<void> open(BuildContext context) => Navigator.of(context)
      .push<void>(MaterialPageRoute(builder: (_) => const SitePhotoScreen()));

  @override
  ConsumerState<SitePhotoScreen> createState() => _SitePhotoScreenState();
}

/// What is being dragged.
sealed class _Held {}

class _Corner extends _Held {
  final int index;
  _Corner(this.index);
}

class _LineEnd extends _Held {
  final String id;
  final bool first;
  _LineEnd(this.id, {required this.first});
}

/// A line inside the place.
class _BarHeld extends _Held {
  final String id;

  /// Where the finger took hold of it, on the plan.
  final Vec2 from;
  _BarHeld(this.id, this.from);
}

class _NoteHeld extends _Held {
  final String id;

  /// From the finger to the note, so it does not jump under it.
  final Vec2 off;
  _NoteHeld(this.id, this.off);
}

class _SitePhotoScreenState extends ConsumerState<SitePhotoScreen> {
  late final String _designId = ref.read(workspaceProvider).design.id;

  /// Null while they are being read.
  List<SitePhoto>? _photos;
  final _pictures = <String, ui.Image>{};
  int _at = 0;

  /// What was marked before each change, for each photograph.
  final _before = <String, List<SitePhoto>>{};

  SiteTool _tool = SiteTool.place;
  String? _selected;
  bool _see = false;

  /// What could not be done just now, said on the photograph where the
  /// finger is, until the next thing is done.
  String? _notice;
  bool _busy = false;

  ViewTransform? _view;
  Size _room = Size.zero;

  Offset? _down;
  Offset? _finger;
  _Held? _held;
  (Offset, Offset)? _drawing;
  double _pinched = 1;
  SitePhoto? _asItWas;

  DesignInPlace? _design;

  SitePhoto? get _photo =>
      _photos == null || _photos!.isEmpty ? null : _photos![_at];

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    for (final picture in _pictures.values) {
      SpentPictures.add(picture);
    }
    super.dispose();
  }

  SitePhotoStore get _store => ref.read(sitePhotoStoreProvider);

  Future<void> _load() async {
    var found = const <SitePhoto>[];
    try {
      found = await _store.of(_designId, by: await ref.actorNow());
    } on Object {
      found = const [];
    }
    if (!mounted) return;
    setState(() {
      _photos = found;
      _at = math.max(0, found.length - 1);
    });
    await _show(_at);
  }

  /// Turns to the photograph [at], and opens its picture.
  Future<void> _show(int at) async {
    final photos = _photos;
    if (photos == null || at >= photos.length) return;
    final photo = photos[at];
    setState(() {
      _at = at;
      _view = null;
      _selected = null;
      _tool = photo.place == null ? SiteTool.place : SiteTool.move;
    });
    if (_pictures.containsKey(photo.id)) return;
    ui.Image? picture;
    try {
      final bytes = await _store.picture(photo.id, by: await ref.actorNow());
      picture = bytes == null ? null : await SitePicture.open(bytes);
    } on Object {
      picture = null;
    }
    if (!mounted) return picture?.dispose();
    if (picture == null) return _say(context.l10n.phBad);
    setState(() => _pictures[photo.id] = picture!);
  }

  void _say(String what) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(what)));

  void _tell(String what) => setState(() => _notice = what);

  Future<void> _take({required bool camera}) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final bytes = await ref.read(takeSitePictureProvider)(camera: camera);
      if (bytes == null || !mounted) return;
      final picture = await SitePicture.open(bytes);
      if (!mounted) return picture?.dispose();
      if (picture == null) return _say(context.l10n.phBad);
      final now = DateTime.now();
      final photo = SitePhoto(
        id: 'site-${now.microsecondsSinceEpoch}',
        designId: _designId,
        takenAt: now,
        width: picture.width.toDouble(),
        height: picture.height.toDouble(),
      );
      try {
        await _store.add(photo, bytes, by: await ref.actorNow());
      } on Object {
        picture.dispose();
        if (mounted) _say(context.l10n.phNotKept);
        return;
      }
      if (!mounted) return picture.dispose();
      _pictures[photo.id] = picture;
      _photos = [...?_photos, photo];
      await _show(_photos!.length - 1);
    } on Object {
      // The camera refused, or a picture that cannot be read.
      if (mounted) _say(context.l10n.phBad);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // ---------------------------------------------------------------- marking

  /// [next] in place of the photograph as it is; kept at once, with what it
  /// was to go back to.
  void _change(SitePhoto next, {SitePhoto? from}) {
    final photo = from ?? _photo!;
    (_before[photo.id] ??= []).add(photo);
    _put(next);
    unawaited(_keep(next));
  }

  void _put(SitePhoto next) => setState(
    () => _photos = [for (final p in _photos!) p.id == next.id ? next : p],
  );

  Future<void> _keep(SitePhoto photo) async {
    try {
      await _store.save(photo, by: await ref.actorNow());
    } on Object {
      if (mounted) _say(context.l10n.phNotKept);
    }
  }

  void _undo() {
    final before = _before[_photo!.id];
    if (before == null || before.isEmpty) return;
    final back = before.removeLast();
    _put(back);
    setState(() => _selected = null);
    unawaited(_keep(back));
  }

  /// What the place looks like inside as it is marked now, and where the
  /// screen is on it. Null where no place is marked, or it is no shape a
  /// door could be seen in.
  ({Design plan, Vec2 Function(Offset) at, Path Function(Polygon) path})?
  _inside() {
    final place = _photo?.place;
    if (place == null) return null;
    final plan = SitePlan.of(place, ref.read(workspaceProvider).design);
    final laid = SitePlan.laidIn(plan, place);
    if (laid == null) return null;
    final view = _view!;
    return (
      plan: plan,
      at: (p) => laid.back.apply(view.toSheet(p)),
      path: (shape) => Path()
        ..addPolygon([
          for (final c in shape.corners) view.toScreen(laid.onto.apply(c)),
        ], true),
    );
  }

  void _planned(Design plan, {SitePhoto? from}) {
    final photo = _photo!;
    _change(photo.copyWith(place: photo.place!.planned(plan)), from: from);
  }

  static String _newId(String what) =>
      '$what-${DateTime.now().microsecondsSinceEpoch}';

  Vec2 _inPicture(Offset at) {
    final on = _view!.toSheet(at);
    return Vec2(
      on.x.clamp(0.0, _photo!.width),
      on.y.clamp(0.0, _photo!.height),
    );
  }

  static const _reach = 30.0;

  _Held? _grab(Offset at) {
    final photo = _photo!;
    final layout = SiteLayout(photo, _view!, _room, designShown: _shown);
    _Held? found;
    var nearest = _reach;
    void near(Offset grip, _Held held) {
      final far = (grip - at).distance;
      if (far < nearest) {
        nearest = far;
        found = held;
      }
    }

    for (final (i, corner) in layout.corners.indexed) {
      if (_shown) break;
      near(corner, _Corner(i));
    }
    for (final line in photo.lines) {
      // Whichever is picked; the ends of the others lie about unmarked.
      if (_tool != SiteTool.move && line.id != _selected) continue;
      near(layout.on(line.a), _LineEnd(line.id, first: true));
      near(layout.on(line.b), _LineEnd(line.id, first: false));
    }
    if (found != null) return found;
    final label = layout.labelAt(at);
    for (final note in photo.notes) {
      if (note.id == label?.target.id) {
        return _NoteHeld(note.id, note.at - _view!.toSheet(at));
      }
    }
    if (_tool == SiteTool.move && label == null) {
      if (layout.barAt(at) case final bar?) {
        return _BarHeld(bar.id, layout.planAt(at)!);
      }
    }
    return null;
  }

  void _start(ScaleStartDetails d) {
    _pinched = 1;
    if (d.pointerCount > 1) return _letGo();
    final at = _down ?? d.localFocalPoint;
    _asItWas = _photo;
    _held = _mayMark ? _grab(at) : null;
    if (_held != null) {
      setState(() {
        _finger = at;
        _selected = switch (_held!) {
          _Corner() => SitePlace.id,
          _LineEnd(:final id) => id,
          _NoteHeld(:final id) => id,
          _BarHeld(:final id) => id,
        };
      });
    } else if (_mayMark && _tool != SiteTool.move && _tool != SiteTool.note) {
      setState(() {
        _drawing = (at, d.localFocalPoint);
        _finger = d.localFocalPoint;
      });
    }
  }

  void _letGo() => setState(() {
    // What a second finger interrupts is not a change.
    if (_held != null && _asItWas != null) _put(_asItWas!);
    _held = null;
    _drawing = null;
    _finger = null;
  });

  void _update(ScaleUpdateDetails d) {
    if (d.pointerCount > 1) {
      if (_held != null || _drawing != null) _letGo();
      final by = d.scale / _pinched;
      _pinched = d.scale;
      setState(
        () => _view = _bounded(
          _view!.panned(d.focalPointDelta).zoomed(by, d.localFocalPoint),
        ),
      );
      return;
    }
    final at = d.localFocalPoint;
    if (_drawing case (final from, _)) {
      setState(() {
        _drawing = (from, at);
        _finger = at;
      });
      return;
    }
    final held = _held;
    if (held == null) {
      setState(() => _view = _bounded(_view!.panned(d.focalPointDelta)));
      return;
    }
    final to = _inPicture(at);
    final photo = _photo!;
    _finger = at;
    _put(switch (held) {
      _Corner(:final index) => photo.copyWith(
        place: photo.place!.copyWith(
          corners: [
            for (final (i, c) in photo.place!.corners.indexed)
              i == index ? to : c,
          ],
        ),
      ),
      _LineEnd(:final id, :final first) => photo.copyWith(
        lines: [
          for (final l in photo.lines)
            l.id != id
                ? l
                : first
                ? l.copyWith(a: to)
                : l.copyWith(b: to),
        ],
      ),
      _NoteHeld(:final id, :final off) => photo.copyWith(
        notes: [
          for (final n in photo.notes)
            n.id == id ? n.copyWith(at: _view!.toSheet(at) + off) : n,
        ],
      ),
      _BarHeld(:final id, :final from) => _slid(photo, id, from, at),
    });
  }

  /// [photo] with the line called [id] under the finger, as far as it can
  /// go: never so far that a part of the place is squeezed out.
  SitePhoto _slid(SitePhoto photo, String id, Vec2 from, Offset at) {
    final was = _asItWas!.place!.plan!;
    final to = SiteLayout(photo, _view!, _room).planAt(at);
    final bar = was.dividerById(id);
    if (to == null || bar == null) return photo;
    final next = SitePlan.moved(was, id, bar.segment.midpoint + (to - from));
    return Infill.partsOf(next).length < Infill.partsOf(was).length ||
            next.openings.length < was.openings.length
        ? photo
        : photo.copyWith(place: photo.place!.planned(next));
  }

  Future<void> _end(ScaleEndDetails _) async {
    final drawn = _drawing, held = _held, was = _asItWas;
    setState(() {
      _drawing = null;
      _held = null;
      _finger = null;
    });
    if (held != null && was != null) {
      final now = _photo!;
      if (!identical(now, was)) _change(now, from: was);
      return;
    }
    if (drawn == null) return;
    final (from, to) = drawn;
    final a = _inPicture(from), b = _inPicture(to);
    final photo = _photo!;
    if (_tool == SiteTool.place) {
      // Too small to be a place: a tap that slid.
      if ((to.dx - from.dx).abs() < 24 || (to.dy - from.dy).abs() < 24) return;
      final made = SitePlace.between(a, b);
      final old = photo.place;
      _change(
        photo.copyWith(place: old?.copyWith(corners: made.corners) ?? made),
      );
      setState(() {
        _tool = SiteTool.move;
        _selected = SitePlace.id;
      });
      if (old == null || old.sizes.isEmpty) await _askPlace();
      return;
    }
    if (_tool == SiteTool.opening) return _opened(from, to);
    if ((to - from).distance < 20) return;
    if (_tool == SiteTool.line) return _lined(from, to);
    final line = SiteLine(
      id: 'line-${DateTime.now().microsecondsSinceEpoch}',
      a: a,
      b: b,
    );
    _change(photo.copyWith(lines: [...photo.lines, line]));
    setState(() => _selected = line.id);
    await _askLine(line);
  }

  /// A line inside the place, from one point of the screen to another.
  void _lined(Offset from, Offset to) {
    final inside = _inside();
    if (inside == null) return;
    final id = _newId('line');
    final next = SitePlan.withLine(
      inside.plan,
      inside.at(from),
      inside.at(to),
      id: id,
    );
    if (next == null) return _tell(context.l10n.phNoLine);
    _planned(next);
    setState(
      () => _selected = next.dividers
          .where((d) => d.fromStrokeId == id)
          .firstOrNull
          ?.id,
    );
  }

  /// The part from one point of the screen to another opens, once the user
  /// has said how.
  Future<void> _opened(Offset from, Offset to) async {
    final inside = _inside();
    if (inside == null) return;
    final a = inside.at(from), b = inside.at(to);
    if (SitePlan.partsBetween(inside.plan, a, b).isEmpty) return;
    final way = await SiteWayDialog.ask(
      context,
      sliding: inside.plan.kind.slides,
    );
    if (way == null || !mounted) return;
    final next = SitePlan.opened(inside.plan, a, b, way, id: _newId('mark'));
    if (next == null) return _tell(context.l10n.phNotOnePart);
    _planned(next);
    setState(() {
      _tool = SiteTool.move;
      _selected = next.openings
          .where(
            (o) => next.sectionById(o.sectionId)!.outline.contains((a + b) / 2),
          )
          .firstOrNull
          ?.sectionId;
    });
  }

  /// Everything there is to say about the part under [at].
  Future<void> _part(Offset at) async {
    final inside = _inside();
    final part = inside == null
        ? null
        : SitePlan.partAt(inside.plan, inside.at(at));
    setState(() => _selected = part?.id);
    if (part == null) return;
    await SitePartSheet.open(
      context,
      plan: inside!.plan,
      partId: part.id,
      newId: () => _newId('mark'),
      onChanged: _planned,
    );
  }

  Future<void> _tap(Offset at) async {
    if (!_mayMark) return;
    final photo = _photo!;
    final label = SiteLayout(
      photo,
      _view!,
      _room,
      designShown: _shown,
    ).labelAt(at);
    if (label != null) {
      setState(() => _selected = label.target.id);
      if (label.target.side case final side?) return _askSide(side);
      for (final line in photo.lines) {
        if (line.id == label.target.id) return _askLine(line);
      }
      for (final note in photo.notes) {
        if (note.id == label.target.id) return _askNote(note);
      }
      return;
    }
    if (_tool == SiteTool.note) {
      final text = await SiteNoteDialog.ask(context);
      if (text == null || text.isEmpty || !mounted) return;
      final note = SiteNote(
        id: 'note-${DateTime.now().microsecondsSinceEpoch}',
        at: _inPicture(at),
        text: text,
      );
      _change(_photo!.copyWith(notes: [..._photo!.notes, note]));
      setState(() {
        _tool = SiteTool.move;
        _selected = note.id;
      });
      return;
    }
    if (_tool == SiteTool.opening) return _opened(at, at);
    if (_tool == SiteTool.move && !_shown) {
      final bar = SiteLayout(photo, _view!, _room).barAt(at);
      if (bar != null) return setState(() => _selected = bar.id);
      return _part(at);
    }
    setState(() => _selected = null);
  }

  Future<void> _askPlace() async {
    final l = context.l10n;
    final given = await SiteSizeDialog.ask(
      context,
      title: l.phPlaceSizes,
      fields: [(l.phWidth, null), (l.phHeight, null)],
    );
    final place = _photo?.place;
    if (given == null || place == null || !mounted) return;
    _change(
      _photo!.copyWith(
        place: place
            .sized(SiteSide.top, given[0])
            .sized(SiteSide.left, given[1]),
      ),
    );
  }

  Future<void> _askSide(SiteSide side) async {
    final l = context.l10n;
    final given = await SiteSizeDialog.ask(
      context,
      title: l.phPlaceSizes,
      fields: [
        (side.isLevel ? l.phWidth : l.phHeight, _photo!.place!.sizes[side]),
      ],
    );
    final place = _photo?.place;
    if (given == null || place == null || !mounted) return;
    _change(_photo!.copyWith(place: place.sized(side, given.single)));
  }

  Future<void> _askLine(SiteLine line) async {
    final l = context.l10n;
    final given = await SiteSizeDialog.ask(
      context,
      title: l.phLineSize,
      fields: [(l.phLength, line.valueMm)],
    );
    if (given == null || !mounted) return;
    final mm = given.single;
    _change(
      _photo!.copyWith(
        lines: [
          for (final l in _photo!.lines)
            l.id == line.id
                ? l.copyWith(valueMm: mm, clearValue: mm == null)
                : l,
        ],
      ),
    );
  }

  Future<void> _askNote(SiteNote note) async {
    final text = await SiteNoteDialog.ask(context, text: note.text);
    if (text == null || !mounted) return;
    _change(
      text.isEmpty
          ? _photo!.without(note.id)
          : _photo!.copyWith(
              notes: [
                for (final n in _photo!.notes)
                  n.id == note.id ? n.copyWith(text: text) : n,
              ],
            ),
    );
  }

  void _remove() {
    final id = _selected;
    if (id == null) return;
    final photo = _photo!;
    final plan = photo.place?.plan;
    if (plan?.dividerById(id) != null) {
      _planned(SitePlan.withoutLine(plan!, id));
    } else {
      _change(photo.without(id));
    }
    setState(() => _selected = null);
  }

  /// Whether what is picked can be taken away: anything marked, and not a
  /// part, which is only what the lines round it make.
  bool get _removable =>
      _selected != null && _photo?.place?.plan?.sectionById(_selected!) == null;

  Future<void> _deletePhoto() async {
    final l = context.l10n;
    final photo = _photo!;
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l.phDelete),
        content: Text(l.phDeleteBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(l.actCancel),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(l.actDelete),
          ),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    await _store.discard(photo.id, by: await ref.actorNow());
    if (!mounted) return;
    setState(() {
      _photos = [
        for (final p in _photos!)
          if (p.id != photo.id) p,
      ];
      _at = math.max(0, math.min(_at, _photos!.length - 1));
      _see = false;
    });
    // Once it is no longer painted.
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => SpentPictures.add(_pictures.remove(photo.id)),
    );
    await _show(_at);
  }

  // -------------------------------------------------------- into the design

  Future<void> _use() async {
    final l = context.l10n;
    final photo = _photo!;
    final controller = ref.read(workspaceProvider.notifier);
    final design = ref.read(workspaceProvider).design;
    final draws = SiteToDesign.canDraw(design);
    final planned = photo.place?.plan != null;
    if (!draws && !planned && design.frame == null) {
      return _say(l.phUseUnread);
    }
    final widths = photo.widths, heights = photo.heights;
    final empty = widths.isEmpty && heights.isEmpty;
    if (draws ? photo.place == null : empty && !planned) {
      return _say(l.phUseEmpty);
    }
    final chosen = await SiteUseDialog.ask(
      context,
      widths: widths,
      heights: heights,
      draws: draws,
      planned: planned,
      sizable: design.frame != null,
    );
    if (chosen == null || !mounted) return;
    final drawn = draws || chosen.redraw;
    final problem = controller.usePlace(
      drawn ? photo.place : null,
      widthMm: chosen.widthMm,
      heightMm: chosen.heightMm,
      redraw: chosen.redraw,
    );
    final messenger = ScaffoldMessenger.of(context)..hideCurrentSnackBar();
    if (drawn) {
      if (planned) {
        unawaited(_keep(photo.copyWith(place: photo.place!.onSheet)));
      }
      // Its drawing is what there is to look at now, and what it still asks
      // is asked there.
      Navigator.of(context).pop();
    }
    messenger.showSnackBar(
      SnackBar(
        content: Text(problem ?? (drawn && planned ? l.phDrawn : l.phDone)),
      ),
    );
  }

  // -------------------------------------------------------------- the screen

  /// Whether the design is standing in the place now.
  bool get _shown =>
      _see && _standing(ref.read(workspaceProvider).design) != null;

  /// What is shown standing in the place: what is marked on this photograph
  /// while it is not on the sheet yet, and otherwise the design.
  Design? _standing(Design design) {
    final place = _photo?.place;
    if (place == null) return null;
    final marked = place.plan;
    if (marked != null && (!place.drawn || design.frame == null)) {
      return marked;
    }
    return design.frame == null ? null : design;
  }

  bool get _mayMark => ref.read(workspaceProvider.notifier).mayEdit;

  ViewTransform _fitted(Size room) => ViewTransform.fit(
    Polygon([
      Vec2.zero,
      Vec2(_photo!.width, 0),
      Vec2(_photo!.width, _photo!.height),
      Vec2(0, _photo!.height),
    ]),
    room,
    marginFraction: 0,
  );

  /// Never smaller than the whole picture, and never pushed off the screen.
  ViewTransform _bounded(ViewTransform view) {
    final whole = _fitted(_room);
    final scale = view.scale.clamp(whole.scale, whole.scale * 8);
    if (scale != view.scale) {
      view = view.zoomed(scale / view.scale, _room.center(Offset.zero));
    }
    double held(double from, double long, double room) =>
        long <= room ? (room - long) / 2 : from.clamp(room - long, 0.0);
    return ViewTransform(
      scale: view.scale,
      origin: Offset(
        held(view.origin.dx, _photo!.width * view.scale, _room.width),
        held(view.origin.dy, _photo!.height * view.scale, _room.height),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final photo = _photo;
    final mayMark =
        ref.offers(Capability.designsEdit) &&
        !ref.watch(workspaceProvider.select((s) => s.design)).isUnsupported;
    return Scaffold(
      appBar: AppNavBar(
        title: Text(l.phTitle),
        actions: [
          if (photo != null && mayMark) ...[
            IconButton(
              key: SitePhotoScreen.addKey,
              tooltip: l.phAdd,
              onPressed: _busy ? null : _another,
              icon: const Icon(Icons.add_a_photo_outlined),
            ),
            IconButton(
              key: SitePhotoScreen.deleteKey,
              tooltip: l.phDelete,
              onPressed: _deletePhoto,
              icon: const Icon(Icons.delete_outline),
            ),
          ],
          const SizedBox(width: 4),
        ],
      ),
      body: SafeArea(
        top: false,
        child: _photos == null
            ? const Center(child: CircularProgressIndicator())
            : photo == null
            ? _Begin(
                mayTake: mayMark,
                busy: _busy,
                onTake: (camera) => _take(camera: camera),
              )
            : Column(
                children: [
                  if (_photos!.length > 1) _switcher(),
                  Expanded(child: _picture(photo, mayMark)),
                  _controls(photo, mayMark),
                ],
              ),
      ),
    );
  }

  Future<void> _another() async {
    final camera = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              key: SitePhotoScreen.takeKey,
              leading: const Icon(Icons.photo_camera_outlined),
              title: Text(context.l10n.phTake),
              onTap: () => Navigator.of(context).pop(true),
            ),
            ListTile(
              key: SitePhotoScreen.chooseKey,
              leading: const Icon(Icons.photo_library_outlined),
              title: Text(context.l10n.phChoose),
              onTap: () => Navigator.of(context).pop(false),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (camera != null) await _take(camera: camera);
  }

  Widget _switcher() => SizedBox(
    height: 52,
    child: ListView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      children: [
        for (var i = 0; i < _photos!.length; i++)
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 8),
            child: ChoiceChip(
              key: SitePhotoScreen.photoKey(i),
              label: Text(context.l10n.phNumber('${i + 1}')),
              selected: i == _at,
              onSelected: (_) => _show(i),
            ),
          ),
      ],
    ),
  );

  Widget _picture(SitePhoto photo, bool mayMark) => LayoutBuilder(
    builder: (context, box) {
      final room = box.biggest;
      final picture = _pictures[photo.id];
      if (picture == null) {
        return const ColoredBox(
          color: Color(0xFF101614),
          child: Center(child: CircularProgressIndicator()),
        );
      }
      if (room != _room || _view == null) {
        final was = _view, old = _room;
        _room = room;
        // Somebody looking closely goes on looking at the same thing when
        // the room round it changes; the whole picture stays whole.
        _view = was == null || was.scale <= _fitted(old).scale * 1.01
            ? _fitted(room)
            : _bounded(
                was.panned(room.center(Offset.zero) - old.center(Offset.zero)),
              );
      }
      final view = _view!;
      final layout = SiteLayout(
        photo,
        view,
        room,
        designShown: _shown,
        names: (glass: context.l10n.fillGlass, panel: context.l10n.fillPanel),
      );
      final design = _standing(
        ref.watch(workspaceProvider.select((s) => s.design)),
      );
      final shown = _shown;
      if (shown && design != null && !identical(_design?.design, design)) {
        _design = DesignInPlace.of(design);
      }
      return Listener(
        onPointerDown: (e) {
          _down = e.localPosition;
          if (_notice != null) setState(() => _notice = null);
        },
        onPointerSignal: (e) {
          if (e is PointerScrollEvent) {
            setState(
              () => _view = _bounded(
                view.zoomed(
                  e.scrollDelta.dy > 0 ? 0.92 : 1.08,
                  e.localPosition,
                ),
              ),
            );
          }
        },
        // A corner is put exactly, a few millimetres at a time, so a finger
        // takes hold after hardly moving at all.
        child: MediaQuery(
          data: MediaQuery.of(context).copyWith(
            gestureSettings: const DeviceGestureSettings(touchSlop: 3),
          ),
          child: GestureDetector(
            key: SitePhotoScreen.pictureKey,
            behavior: HitTestBehavior.opaque,
            onTapUp: (d) => _tap(d.localPosition),
            onScaleStart: _start,
            onScaleUpdate: _update,
            onScaleEnd: _end,
            child: ColoredBox(
              color: const Color(0xFF101614),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  RepaintBoundary(
                    child: CustomPaint(
                      painter: SitePicturePainter(
                        picture: picture,
                        view: view,
                        design: shown ? _design : null,
                        corners: shown ? layout.corners : const [],
                        moving: _held != null,
                      ),
                    ),
                  ),
                  CustomPaint(
                    painter: SiteMarksPainter(
                      layout: layout,
                      selected: _selected,
                      drawing: _drawing,
                      drawingPlace: _tool == SiteTool.place,
                      drawingLine: _tool == SiteTool.line,
                      over: _over(),
                      canEdit: mayMark,
                    ),
                  ),
                  if (_finger case final finger?) _loupe(finger, room),
                  if (view.scale > _fitted(room).scale * 1.05 &&
                      _drawing == null &&
                      _held == null)
                    PositionedDirectional(
                      end: 10,
                      bottom: 10,
                      child: IconButton.filled(
                        key: SitePhotoScreen.wholeKey,
                        tooltip: context.l10n.phWhole,
                        style: IconButton.styleFrom(
                          backgroundColor: const Color(0xCC0B1512),
                          foregroundColor: const Color(0xFFFFFFFF),
                        ),
                        onPressed: () => setState(() => _view = _fitted(room)),
                        icon: const Icon(Icons.zoom_out_map),
                      ),
                    ),
                  if (mayMark && !shown && _drawing == null && _held == null)
                    Positioned(
                      left: 12,
                      right: 12,
                      top: 10,
                      child: IgnorePointer(
                        child: _Hint(
                          text: _notice ?? _hint(photo),
                          said: _notice != null,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );

  /// The parts a finger is going over with the Opening tool.
  List<Path> _over() {
    final drawing = _drawing;
    if (drawing == null || _tool != SiteTool.opening) return const [];
    final inside = _inside();
    if (inside == null) return const [];
    return [
      for (final part in SitePlan.partsBetween(
        inside.plan,
        inside.at(drawing.$1),
        inside.at(drawing.$2),
      ))
        inside.path(part.outline),
    ];
  }

  /// What is under the finger, larger and beside it: a corner is put to the
  /// millimetre and a finger covers the wall it goes on.
  Widget _loupe(Offset finger, Size room) {
    const size = 116.0;
    final onLeft = finger.dx > room.width / 2;
    final at = Offset(
      onLeft ? 12 + size / 2 : room.width - 12 - size / 2,
      12 + size / 2,
    );
    return Positioned(
      left: at.dx - size / 2,
      top: at.dy - size / 2,
      child: IgnorePointer(
        child: RawMagnifier(
          size: const Size.square(size),
          magnificationScale: 2,
          focalPointOffset: finger - at,
          decoration: const MagnifierDecoration(
            shape: CircleBorder(
              side: BorderSide(color: Color(0xFFFFFFFF), width: 3),
            ),
          ),
        ),
      ),
    );
  }

  String _hint(SitePhoto photo) {
    final l = context.l10n;
    return switch (_tool) {
      SiteTool.move =>
        photo.place?.plan?.dividerById(_selected ?? '') != null
            ? l.phPickedLineHint
            : photo.place != null
            ? l.phPartHint
            : photo.lines.isEmpty && photo.notes.isEmpty
            ? ''
            : l.phMoveHint,
      SiteTool.line => l.phLineHint,
      SiteTool.opening => l.phOpeningHint,
      SiteTool.place => l.phPlaceHint,
      SiteTool.measure => l.phMeasureHint,
      SiteTool.note => l.phNoteHint,
    };
  }

  /// Looks at the place close enough to draw in it with a finger, where it
  /// is a small part of the picture. Only ever closer than it is now.
  void _closer() {
    final view = _view, place = _photo?.place;
    if (view == null || place == null || _room.isEmpty) return;
    final near = _bounded(
      ViewTransform.fit(
        Polygon(place.corners),
        _room,
        marginFraction: 0.12,
        // Clear of what the tool says, over the top of the picture.
        padding: const EdgeInsets.only(top: 56),
      ),
    );
    if (near.scale > view.scale * 1.15) _view = near;
  }

  void _useTool(SiteTool tool) {
    final inside = tool == SiteTool.line || tool == SiteTool.opening;
    final first = inside && _photo!.place == null;
    setState(() {
      _notice = first ? context.l10n.phPlaceFirst : null;
      _tool = first ? SiteTool.place : tool;
      _see = _see && tool != SiteTool.place && !inside;
      if (inside && !first) _closer();
      if (tool != SiteTool.move) _selected = null;
    });
  }

  Widget _controls(SitePhoto photo, bool mayMark) {
    final l = context.l10n;
    final p = context.palette;
    final design = ref.watch(workspaceProvider.select((s) => s.design));
    final place = photo.place;
    return Material(
      color: p.surface,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (place != null && place.plan == null && mayMark && !_see)
            _Opens(
              place: place,
              sliding: design.kind.slides,
              onChosen: (way) => _change(
                photo.copyWith(
                  place: place.copyWith(opens: way, clearOpens: way == null),
                ),
              ),
            ),
          if (_standing(design) != null)
            SwitchListTile(
              key: SitePhotoScreen.seeKey,
              dense: true,
              secondary: const Icon(Icons.view_in_ar_outlined),
              title: Text(
                l.phSee,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
              value: _see,
              onChanged: (on) => setState(() => _see = on),
            ),
          if (mayMark) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
              child: Row(
                children: [
                  Expanded(
                    child: FilledButton.icon(
                      key: SitePhotoScreen.useKey,
                      onPressed: _use,
                      icon: const Icon(Icons.check_circle_outline, size: 20),
                      label: Text(l.phUse),
                    ),
                  ),
                  const SizedBox(width: 4),
                  IconButton(
                    key: SitePhotoScreen.undoKey,
                    tooltip: l.undo,
                    onPressed: (_before[photo.id]?.isEmpty ?? true)
                        ? null
                        : _undo,
                    icon: const Icon(Icons.undo),
                  ),
                  IconButton(
                    key: SitePhotoScreen.removeKey,
                    tooltip: l.phRemove,
                    onPressed: _removable ? _remove : null,
                    icon: const Icon(Icons.backspace_outlined),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: p.hairline),
            Row(
              children: [
                for (final (tool, icon, name) in [
                  (SiteTool.move, Icons.open_with, l.phMove),
                  (SiteTool.place, Icons.crop_free, l.phPlace),
                  (SiteTool.line, Icons.horizontal_rule, l.phLine),
                  (SiteTool.opening, Icons.sensor_door_outlined, l.phOpening),
                  (SiteTool.measure, Icons.straighten, l.phMeasure),
                  (SiteTool.note, Icons.text_fields, l.phNote),
                ])
                  Expanded(
                    child: _ToolButton(
                      key: SitePhotoScreen.toolKey(tool),
                      icon: icon,
                      name: name,
                      active: _tool == tool,
                      onTap: () => _useTool(tool),
                    ),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// No photograph yet: what one is for, and the two ways to have one.
class _Begin extends StatelessWidget {
  final bool mayTake;
  final bool busy;
  final ValueChanged<bool> onTake;

  const _Begin({
    required this.mayTake,
    required this.busy,
    required this.onTake,
  });

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final p = context.palette;
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 96,
                  height: 96,
                  decoration: BoxDecoration(
                    color: p.primary.withValues(alpha: 0.08),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    Icons.photo_camera_outlined,
                    size: 44,
                    color: p.primary,
                  ),
                ),
              ),
              const SizedBox(height: 22),
              Text(
                mayTake ? l.phIntro : l.phNone,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 16, height: 1.5),
              ),
              if (mayTake) ...[
                const SizedBox(height: 26),
                FilledButton.icon(
                  key: SitePhotoScreen.takeKey,
                  onPressed: busy ? null : () => onTake(true),
                  icon: const Icon(Icons.photo_camera_outlined),
                  label: Text(l.phTake),
                ),
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  key: SitePhotoScreen.chooseKey,
                  onPressed: busy ? null : () => onTake(false),
                  icon: const Icon(Icons.photo_library_outlined),
                  label: Text(l.phChoose),
                ),
                const SizedBox(height: 18),
                Text(
                  l.phStays,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 13, color: p.muted),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// What the tool in hand does, over the picture.
class _Hint extends StatelessWidget {
  final String text;

  /// Whether it answers something just tried, rather than saying what the
  /// tool does.
  final bool said;
  const _Hint({required this.text, this.said = false});

  @override
  Widget build(BuildContext context) => text.isEmpty
      ? const SizedBox.shrink()
      : Center(
          child: Container(
            constraints: const BoxConstraints(maxWidth: 440),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: said ? AppTheme.accent : const Color(0xCC0B1512),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Text(
              text,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: said ? AppTheme.primary : const Color(0xFFFFFFFF),
                fontSize: 13,
                fontWeight: said ? FontWeight.w700 : null,
                height: 1.35,
              ),
            ),
          ),
        );
}

/// Which way the whole place opens, while nothing is marked inside it.
class _Opens extends StatelessWidget {
  final SitePlace place;
  final bool sliding;
  final ValueChanged<SiteOpening?> onChosen;

  const _Opens({
    required this.place,
    required this.sliding,
    required this.onChosen,
  });

  @override
  Widget build(BuildContext context) => SizedBox(
    height: 52,
    child: ListView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
      children: [
        Center(
          child: Padding(
            padding: const EdgeInsetsDirectional.only(end: 10),
            child: Text(
              context.l10n.phOpens,
              style: TextStyle(
                fontWeight: FontWeight.w600,
                color: context.palette.muted,
              ),
            ),
          ),
        ),
        SiteWays(
          sliding: sliding,
          chosen: place.opens,
          none: context.l10n.phOpensUnsaid,
          keyOf: SitePhotoScreen.opensKey,
          onChosen: onChosen,
          inRow: true,
        ),
      ],
    ),
  );
}

class _ToolButton extends StatelessWidget {
  final IconData icon;
  final String name;
  final bool active;
  final VoidCallback onTap;

  const _ToolButton({
    super.key,
    required this.icon,
    required this.name,
    required this.active,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    final colour = active ? p.primary : p.muted;
    return Semantics(
      button: true,
      selected: active,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(4, 7, 4, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 52,
                height: 30,
                decoration: BoxDecoration(
                  color: active ? p.band : null,
                  borderRadius: BorderRadius.circular(15),
                ),
                child: Icon(icon, size: 20, color: active ? p.onBand : colour),
              ),
              const SizedBox(height: 3),
              Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                  color: colour,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
