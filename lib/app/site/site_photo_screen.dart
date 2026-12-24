import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/geometry/polygon.dart';
import '../../domain/geometry/vec2.dart';
import '../../domain/model/elements.dart';
import '../../domain/pricing/pricing_access.dart';
import '../../domain/site/site_photo.dart';
import '../../domain/site/site_to_design.dart';
import '../../domain/text/names.dart';
import '../../infrastructure/site_photo_store.dart';
import '../canvas/view_transform.dart';
import '../l10n/l10n.dart';
import '../state/access.dart';
import '../state/workspace.dart';
import '../theme/app_theme.dart';
import 'design_in_place.dart';
import 'site_dialogs.dart';
import 'site_photo_painter.dart';
import 'site_picture.dart';

/// Where the photographs are kept.
final sitePhotoStoreProvider = Provider<SitePhotoStore>(
  (ref) => SitePhotoStore(),
);

/// What a finger on the photograph does.
enum SiteTool { move, place, measure, note }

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
/// has its label at once; and the design is shown standing in it. **What is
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
      picture.dispose();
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
        };
      });
    } else if (_mayMark &&
        (_tool == SiteTool.place || _tool == SiteTool.measure)) {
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
    });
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
        photo.copyWith(
          place: made.copyWith(sizes: old?.sizes, opens: old?.opens),
        ),
      );
      setState(() {
        _tool = SiteTool.move;
        _selected = SitePlace.id;
      });
      if (old == null || old.sizes.isEmpty) await _askPlace();
      return;
    }
    if ((to - from).distance < 20) return;
    final line = SiteLine(
      id: 'line-${DateTime.now().microsecondsSinceEpoch}',
      a: a,
      b: b,
    );
    _change(photo.copyWith(lines: [...photo.lines, line]));
    setState(() => _selected = line.id);
    await _askLine(line);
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
    _change(_photo!.without(id));
    setState(() => _selected = null);
  }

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
      (_) => _pictures.remove(photo.id)?.dispose(),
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
    if (!draws && design.frame == null) return _say(l.phUseUnread);
    final widths = photo.widths, heights = photo.heights;
    final empty = widths.isEmpty && heights.isEmpty;
    if (draws ? photo.place == null : empty) return _say(l.phUseEmpty);
    final chosen = await SiteUseDialog.ask(
      context,
      widths: widths,
      heights: heights,
      draws: draws,
    );
    if (chosen == null || !mounted) return;
    final problem = controller.usePlace(
      draws ? photo.place : null,
      widthMm: chosen.widthMm,
      heightMm: chosen.heightMm,
    );
    final messenger = ScaffoldMessenger.of(context)..hideCurrentSnackBar();
    if (draws) {
      // Its drawing is what there is to look at now, and what it still asks
      // is asked there.
      Navigator.of(context).pop();
    }
    messenger.showSnackBar(SnackBar(content: Text(problem ?? l.phDone)));
  }

  // -------------------------------------------------------------- the screen

  /// Whether the design is standing in the place now.
  bool get _shown =>
      _see &&
      _photo?.place != null &&
      ref.read(workspaceProvider).design.frame != null;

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
      appBar: AppBar(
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
        _room = room;
        _view = _fitted(room);
      }
      final view = _view!;
      final layout = SiteLayout(photo, view, room, designShown: _shown);
      final design = ref.watch(workspaceProvider.select((s) => s.design));
      final shown = _shown;
      if (shown && !identical(_design?.design, design)) {
        _design = DesignInPlace.of(design);
      }
      return Listener(
        onPointerDown: (e) => _down = e.localPosition,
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
                      canEdit: mayMark,
                    ),
                  ),
                  if (_finger case final finger?) _loupe(finger, room),
                  if (mayMark && !shown && _drawing == null && _held == null)
                    Positioned(
                      left: 12,
                      right: 12,
                      top: 10,
                      child: IgnorePointer(child: _Hint(text: _hint(photo))),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );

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
        photo.place == null && photo.lines.isEmpty && photo.notes.isEmpty
            ? ''
            : l.phMoveHint,
      SiteTool.place => l.phPlaceHint,
      SiteTool.measure => l.phMeasureHint,
      SiteTool.note => l.phNoteHint,
    };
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
          if (place != null && mayMark && !_see)
            _Opens(
              place: place,
              sliding: design.kind.slides,
              onChosen: (way) => _change(
                photo.copyWith(
                  place: place.copyWith(opens: way, clearOpens: way == null),
                ),
              ),
            ),
          if (place != null && design.frame != null)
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
                    onPressed: _selected == null ? null : _remove,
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
                  (SiteTool.measure, Icons.straighten, l.phMeasure),
                  (SiteTool.note, Icons.text_fields, l.phNote),
                ])
                  Expanded(
                    child: _ToolButton(
                      key: SitePhotoScreen.toolKey(tool),
                      icon: icon,
                      name: name,
                      active: _tool == tool,
                      onTap: () => setState(() {
                        _tool = tool;
                        _see = _see && tool != SiteTool.place;
                        if (tool != SiteTool.move) _selected = null;
                      }),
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
  const _Hint({required this.text});

  @override
  Widget build(BuildContext context) => text.isEmpty
      ? const SizedBox.shrink()
      : Center(
          child: Container(
            constraints: const BoxConstraints(maxWidth: 440),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: const Color(0xCC0B1512),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Text(
              text,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: Color(0xFFFFFFFF),
                fontSize: 13,
                height: 1.35,
              ),
            ),
          ),
        );
}

/// Which way it opens: the four marks the user would draw, each said in
/// words by what it means in this kind of design, and *not chosen*.
class _Opens extends StatelessWidget {
  final SitePlace place;
  final bool sliding;
  final ValueChanged<SiteOpening?> onChosen;

  const _Opens({
    required this.place,
    required this.sliding,
    required this.onChosen,
  });

  /// What [way] means, as the reading of the sheet reads the same mark.
  static OpeningMechanism _means(SiteOpening way, {required bool sliding}) =>
      switch (way) {
        SiteOpening.left =>
          sliding ? OpeningMechanism.slidingLeft : OpeningMechanism.hingedRight,
        SiteOpening.right =>
          sliding ? OpeningMechanism.slidingRight : OpeningMechanism.hingedLeft,
        SiteOpening.up => OpeningMechanism.bottomHung,
        SiteOpening.down => OpeningMechanism.topHung,
      };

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
        for (final way in [
          SiteOpening.left,
          SiteOpening.right,
          if (!sliding) ...[SiteOpening.up, SiteOpening.down],
          null,
        ])
          Padding(
            padding: const EdgeInsetsDirectional.only(end: 8),
            child: ChoiceChip(
              key: SitePhotoScreen.opensKey(way),
              // The mark is a drawing and not a word: left to the line it is
              // in, a right-to-left one turns `<` into `>`.
              avatar: way == null
                  ? null
                  : Text(
                      way.glyph,
                      textDirection: TextDirection.ltr,
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
              showCheckmark: false,
              label: Text(
                way == null
                    ? context.l10n.phOpensUnsaid
                    : _means(way, sliding: sliding).labelIn(context.words),
              ),
              selected: place.opens == way,
              onSelected: (_) => onChosen(way),
            ),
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
