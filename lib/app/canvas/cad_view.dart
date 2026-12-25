import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/dimensions/measurements.dart';
import '../../domain/dimensions/units.dart';
import '../../domain/editing/cad_snap.dart';
import '../../domain/editing/design_edits.dart';
import '../../domain/geometry/polygon.dart';
import '../../domain/geometry/segment.dart';
import '../../domain/geometry/tolerances.dart';
import '../../domain/geometry/vec2.dart';
import '../../domain/model/design.dart';
import '../../domain/model/elements.dart';
import '../../domain/text/names.dart';
import '../l10n/l10n.dart';
import '../l10n/latin_digits.dart';
import '../sheet/sheet_screen.dart';
import '../state/everything_shown.dart';
import '../state/workspace.dart';
import '../theme/app_theme.dart';
import 'cad_layers.dart';
import 'cad_painter.dart';
import 'dimension_handles.dart';
import 'dimension_layout.dart';
import 'floating_bar.dart';
import 'view_controls.dart';
import 'view_transform.dart';

/// The technical drawing, and the drafting board it sits on.
///
/// The same design as every other view, drawn to drafting conventions and
/// editable by taking hold of it. Opening this view changes nothing: it
/// reads the design and draws it.
class CadView extends ConsumerStatefulWidget {
  final Set<String> highlighted;

  const CadView({super.key, this.highlighted = const {}});

  static const sheetKey = ValueKey('cad-sheet');

  @override
  ConsumerState<CadView> createState() => _CadViewState();
}

class _CadViewState extends ConsumerState<CadView> {
  ViewTransform? _view;
  Size _size = Size.zero;
  Polygon? _fittedTo;

  Grip? _holding;
  Vec2? _pointer;
  Vec2? _snapped;
  Offset? _panFrom;

  /// The figure the user has opened for typing, if any.
  DimensionHandle? _editing;

  /// What the next click inside the selected opening does.
  InsideTool _inside = InsideTool.select;

  /// A shape being drawn inside the opening: where the drag started, or the
  /// corners clicked so far. Kept here rather than in the design, because
  /// nothing half-drawn is part of anybody's door.
  Vec2? _from;
  final List<Vec2> _corners = [];

  /// Room round the drawing for the things that sit beside it: two rows of
  /// dimensions and their names along the bottom and down the left, and the
  /// status bar under everything.
  static const EdgeInsets _sheetPadding =
      EdgeInsets.only(left: 118, right: 70, top: 20, bottom: 150);

  /// [_sheetPadding], and the room the design's own rows along the head and
  /// down the right need — its openings and its divisions — so every figure
  /// is on the sheet when it is fitted.
  EdgeInsets _padding = _sheetPadding;

  ViewTransform _fitted(Polygon? content, Size size) => ViewTransform.fit(
        content,
        size,
        marginFraction: 0.06,
        padding: _padding,
      );

  ViewTransform get _transform => _view ?? _fitted(_fittedTo, _size);

  void _fitIfNeeded(Polygon? content) {
    if (content == null) return;
    final previous = _fittedTo;
    final changed = previous == null ||
        (previous.width - content.width).abs() > previous.width * 0.35 ||
        (previous.height - content.height).abs() > previous.height * 0.35;
    if (!changed) return;
    _fittedTo = content;
    _view = _fitted(content, _size);
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watchWork();
    final controller = ref.read(workspaceProvider.notifier);
    final layers = state.layers;

    // An opening is a container. Pick any part of one and the tools for
    // drawing inside it appear, because from there a line is the opening's.
    final insideId =
        DesignEdits.openingAround(state.design, state.selectedId);
    final insideSection =
        insideId == null ? null : state.design.sectionById(insideId);

    // Simple unless the user asked for everything: the drawing and its
    // zoom, and the layers, the tools inside an opening and the status
    // line one tap away under **More**.
    final everything = ref.watch(everythingShownProvider);

    return Column(
      children: [
        if (everything) ...[
          _LayerBar(
            layers: layers,
            onChanged: controller.setLayers,
            onFit: () => setState(() {
              _fittedTo = state.design.bounds;
              _view = _fitted(state.design.bounds, _size);
            }),
          ),
          const Divider(height: 1),
        ],
        if (insideSection != null && everything)
          _InsideBar(
            design: state.design,
            opening: insideSection,
            mechanism: state.design.openingOf(insideSection.id),
            tool: _inside,
            selected: state.selected,
            onTool: (tool) => setState(() => _inside = tool),
            onErase: controller.deleteSelected,
          ),
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final size = Size(constraints.maxWidth, constraints.maxHeight);
              // The room round the drawing for its rows of figures, worked
              // out here, where the room there is is known. Worked out in
              // the build above, it read the size of the last layout, so the
              // refit it called for waited for the next rebuild — which was
              // often the user's first press on zoom, and undid it.
              final padding = layers.dimensions
                  ? _sheetPadding +
                        DimensionLayout.roomFor(
                          state.design,
                          // A phone's width is the drawing's: its rows down
                          // the right come in as it is looked at closer.
                          rightToo: size.width >= 600,
                        )
                  : _sheetPadding;
              if (size != _size) {
                // Still as it was fitted, it is fitted again to the room it
                // now has; moved by the user, it stays where they put it.
                final asFitted = _view == null ||
                    _view!.isSameAs(_fitted(_fittedTo, _size));
                _size = size;
                _padding = padding;
                if (asFitted) _view = _fitted(_fittedTo, size);
              } else if (padding != _padding) {
                // A row along the head or down the right that comes or goes
                // — an opening marked, a part divided — refits the drawing
                // round it, so no figure is ever left off the sheet.
                _padding = padding;
                if (_fittedTo != null) _view = _fitted(_fittedTo, size);
              }
              _fitIfNeeded(state.design.bounds);
              final view = _transform;
              final grips = _gripsFor(state.design, state.selectedId);
              final figures = CadDimensions.of(
                state.design,
                view,
                layers,
                canvas: size,
                words: context.words,
              );

              // The opening the user is working inside, if they have picked
              // any part of one. A line tool only exists while there is
              // somewhere for its line to belong.
              final insideOf =
                  DesignEdits.openingAround(state.design, state.selectedId);
              if (insideOf == null && _inside != InsideTool.select) {
                _inside = InsideTool.select;
              }
              final within = insideOf == null
                  ? null
                  : state.design.sectionById(insideOf)?.outline;
              final ghost = _inside == InsideTool.select || within == null
                  ? null
                  : _lineAt(_pointer, within, _inside);

              // The figure being typed into stands *above* the drawing's own
              // pointer handling, not inside it. Inside it, pressing Apply
              // was first a press on the drawing — away from any figure —
              // which put the editor away before the button could take the
              // tap, so a typed figure was sometimes applied and sometimes
              // not, depending on what lay under the button.
              return ClipRect(
                child: Stack(
                  children: [
                    Positioned.fill(child: MouseRegion(
                  cursor: _holding == null
                      ? SystemMouseCursors.precise
                      : SystemMouseCursors.move,
                  onHover: (event) => setState(
                    () => _pointer = view.toSheet(event.localPosition),
                  ),
                  onExit: (_) => setState(() => _pointer = null),
                  child: Listener(
                    onPointerDown: (event) => _down(
                          event,
                          view,
                          grips,
                          figures,
                          insideOf,
                          controller,
                        ),
                    onPointerMove: (event) => _move(event, view, controller),
                    onPointerUp: (_) => _up(controller, insideSection?.id),
                    onPointerCancel: (_) => _up(controller, null),
                    onPointerSignal: (event) {
                      if (event is PointerScrollEvent) {
                        setState(() {
                          _view = view.zoomed(
                            event.scrollDelta.dy > 0 ? 0.9 : 1.1,
                            event.localPosition,
                          );
                        });
                      }
                    },
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onScaleStart: (details) {
                        if (details.pointerCount < 2) return;
                        _panFrom = details.localFocalPoint;
                      },
                      onScaleUpdate: (details) {
                        if (details.pointerCount < 2) return;
                        final from = _panFrom ?? details.localFocalPoint;
                        setState(() {
                          _view = _transform
                              .panned(details.localFocalPoint - from)
                              .zoomed(
                                details.scale == 0
                                    ? 1
                                    : 1 + (details.scale - 1) * 0.25,
                                details.localFocalPoint,
                              );
                        });
                        _panFrom = details.localFocalPoint;
                      },
                      onScaleEnd: (_) => _panFrom = null,
                      child: Stack(
                        children: [
                          Positioned.fill(
                            child: CustomPaint(
                              size: size,
                              painter: CadPainter(
                                design: state.design,
                                view: view,
                                layers: layers,
                                selectedId: state.selectedId,
                                highlighted: widget.highlighted,
                                snapAt: _snapped,
                                grips: grips,
                                guide: ghost,
                                guideWithin:
                                    _inside == InsideTool.select ? null : within,
                                ink: context.palette.cad,
                                words: context.words,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                )),
                    // The view's own controls and, under More, the status
                    // bar — laid over the drawing rather than inside its
                    // pointer handling, so a press on either is never also a
                    // press on the drawing, which would pick or put down
                    // whatever was under it.
                    Positioned(
                      left: 0,
                      right: 0,
                      bottom: 0,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Padding(
                            padding: const EdgeInsets.all(12),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                if (state.design.frame != null)
                                  Flexible(
                                    child: _SheetButton(
                                      onTap: () => Navigator.of(context).push(
                                        SheetScreen.route(state.design),
                                      ),
                                    ),
                                  )
                                else
                                  const SizedBox.shrink(),
                                const SizedBox(width: 12),
                                ViewControls(
                              fitTooltip: context.l10n.cadFit,
                              onIn: () => setState(
                                () => _view = _transform.zoomed(
                                  1.25,
                                  size.center(Offset.zero),
                                ),
                              ),
                              onOut: () => setState(
                                () => _view = _transform.zoomed(
                                  0.8,
                                  size.center(Offset.zero),
                                ),
                              ),
                              onFit: () => setState(() {
                                _fittedTo = state.design.bounds;
                                _view = _fitted(state.design.bounds, size);
                              }),
                                ),
                              ],
                            ),
                          ),
                          if (everything)
                            _StatusBar(
                              state: state,
                              pointer: _pointer,
                              scale: view.scale,
                            ),
                        ],
                      ),
                    ),
                    if (_editing case final figure?)
                      _FigureEditor(
                        figure: figure,
                        within: size,
                        onApply: (value) {
                          _applyFigure(figure, value, controller);
                          setState(() => _editing = null);
                        },
                        onCancel: () => setState(() => _editing = null),
                      ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  // ------------------------------------------------------------------ grips

  /// The handles for whatever is selected.
  ///
  /// A section's handles sit on its own edges but move the bars and frame
  /// sides that make them, because a pane is the space between those and has
  /// no edges of its own. That is what lets a boundary be dragged from
  /// either side of it.
  List<Grip> _gripsFor(Design design, String? selectedId) {
    if (selectedId == null) return const [];
    final element = design.elementById(selectedId);
    return switch (element) {
      DividerElement() => [
          Grip(at: element.a, elementId: element.id, kind: GripKind.endStart),
          Grip(
            at: element.segment.midpoint,
            elementId: element.id,
            kind: GripKind.boundary,
            dividerId: element.id,
          ),
          Grip(at: element.b, elementId: element.id, kind: GripKind.endFinish),
        ],
      FrameElement() => [
          for (final member in design.frameMembers)
            Grip(
              at: member.run.midpoint,
              elementId: element.id,
              kind: GripKind.boundary,
              memberIndex: member.index,
            ),
        ],
      FrameMemberElement() => [
          Grip(
            at: element.run.midpoint,
            elementId: element.id,
            kind: GripKind.boundary,
            memberIndex: element.index,
          ),
        ],
      SectionElement() => _sectionGrips(design, element),
      OpeningElement() => () {
          final section = design.sectionById(element.sectionId);
          return section == null
              ? const <Grip>[]
              : _sectionGrips(design, section, on: element.id);
        }(),
      HardwareElement() => [
          Grip(at: element.at, elementId: element.id, kind: GripKind.move),
        ],
      DimensionElement() => [
          Grip(at: element.a, elementId: element.id, kind: GripKind.endStart),
          Grip(at: element.b, elementId: element.id, kind: GripKind.endFinish),
          Grip(
            at: element.anchor +
                Segment(element.a, element.b).unit.perpendicular *
                    element.offsetMm,
            elementId: element.id,
            kind: GripKind.offset,
          ),
        ],
      TextElement() => [
          Grip(at: element.at, elementId: element.id, kind: GripKind.move),
        ],
      ArrowElement() => [
          Grip(at: element.from, elementId: element.id, kind: GripKind.endStart),
          Grip(at: element.to, elementId: element.id, kind: GripKind.endFinish),
        ],
      _ => const [],
    };
  }

  /// A handle on the middle of each of a section's edges, moving whatever
  /// makes that edge.
  List<Grip> _sectionGrips(
    Design design,
    SectionElement section, {
    String? on,
  }) {
    final grips = <Grip>[];
    final elementId = on ?? section.id;

    for (final edge in section.outline.edges) {
      final middle = edge.midpoint;

      // A bar whose face runs along this edge.
      String? dividerId;
      for (final divider in design.dividers) {
        final half = divider.widthMm / 2;
        final across = divider.segment.unit.perpendicular;
        for (final side in [across * half, -across * half]) {
          final face = Segment(divider.a + side, divider.b + side);
          if (face.distanceTo(middle) <= math.max(2, divider.widthMm * 0.15)) {
            dividerId = divider.id;
          }
        }
      }
      if (dividerId != null) {
        grips.add(Grip(
          at: middle,
          elementId: elementId,
          kind: GripKind.boundary,
          dividerId: dividerId,
        ));
        continue;
      }

      // Otherwise it is the daylight edge of the frame, and moving it moves
      // that side of the frame.
      for (final member in design.frameMembers) {
        if (member.run.distanceTo(middle) >
            (design.frame!.profileMm * 1.4)) {
          continue;
        }
        grips.add(Grip(
          at: middle,
          elementId: elementId,
          kind: GripKind.boundary,
          memberIndex: member.index,
        ));
        break;
      }
    }
    return grips;
  }

  // --------------------------------------------------------------- pointers

  void _down(
    PointerDownEvent event,
    ViewTransform view,
    List<Grip> grips,
    List<DimensionHandle> figures,
    String? insideOf,
    WorkspaceController controller,
  ) {
    final at = view.toSheet(event.localPosition);
    final reach = view.lengthToSheet(13);

    // A tool has been picked, so this click draws rather than selects. What
    // it makes goes in the opening and nowhere else: a click outside puts
    // the tool down without drawing, and the opening is never asked about.
    if (_inside != InsideTool.select && insideOf != null) {
      final design = ref.read(workspaceProvider).design;
      final within = design.sectionById(insideOf)?.outline;
      if (within == null || !within.contains(at)) {
        setState(() {
          _inside = InsideTool.select;
          _corners.clear();
          _from = null;
        });
        return;
      }

      switch (_inside.gesture) {
        case InsideGesture.click:
          _clickInside(controller, insideOf, at);
        case InsideGesture.drag:
          setState(() {
            _from = at;
            _holding = null;
            _editing = null;
          });
        case InsideGesture.chain:
          _cornerInside(controller, insideOf, at, view);
      }
      return;
    }

    for (final grip in grips) {
      if (grip.at.distanceTo(at) <= reach) {
        setState(() {
          _holding = grip;
          _editing = null;
        });
        return;
      }
    }

    // A figure on the drawing is the geometry it measures, so tapping one
    // opens it for typing rather than selecting whatever is behind it.
    final figure = CadDimensions.at(figures, event.localPosition);
    if (figure != null) {
      setState(() {
        _editing = figure;
        _holding = null;
      });
      return;
    }
    if (_editing != null) setState(() => _editing = null);

    controller.selectAt(at, slopMm: view.lengthToSheet(12));
    setState(() {
      _holding = null;
      _pointer = at;
    });
  }

  /// Where [tool] would lay a line if the user clicked at [at].
  ///
  /// The same arithmetic that places the line for real, so what is shown is
  /// what is drawn rather than a sketch of roughly where it might go.
  Segment? _lineAt(Vec2? at, Polygon within, InsideTool tool) {
    if (at == null || !within.contains(at)) return null;
    return DesignEdits.spanAcross(
      within,
      Segment(
        at,
        tool == InsideTool.horizontalLine
            ? at + const Vec2(1, 0)
            : at + const Vec2(0, 1),
      ),
    );
  }

  /// Types a new figure over a dimension, which moves the geometry it
  /// measures and nothing else.
  void _applyFigure(
    DimensionHandle figure,
    double valueMm,
    WorkspaceController controller,
  ) {
    final id = figure.elementId;
    switch (figure.of) {
      case DimensionOf.overallWidth:
        controller.resizeFrame(widthMm: valueMm);
      case DimensionOf.overallHeight:
        controller.resizeFrame(heightMm: valueMm);
      case DimensionOf.sectionWidth:
        if (id != null) controller.setSectionWidth(id, valueMm);
      case DimensionOf.sectionHeight:
        if (id != null) controller.setSectionHeight(id, valueMm);
      case DimensionOf.drawn:
        if (id != null) controller.setDimensionValue(id, valueMm);
      case DimensionOf.side:
        if (id != null) controller.measure({id: valueMm});
    }
  }

  void _move(
    PointerMoveEvent event,
    ViewTransform view,
    WorkspaceController controller,
  ) {
    final raw = view.toSheet(event.localPosition);
    setState(() => _pointer = raw);

    final grip = _holding;
    if (grip == null) return;

    final state = ref.read(workspaceProvider);
    final design = state.design;
    final within = view.lengthToSheet(11);

    final Vec2 at;
    final bool snapped;
    if (state.layers.snap && CadSnap.byGeometry(design)) {
      // An angled design snaps to its geometry as it is, slopes and all:
      // see [CadSnap].
      final landed = _byGeometry(design, grip, raw, within);
      at = landed?.at ?? raw;
      snapped = landed != null;
    } else {
      double? snapX;
      double? snapY;
      if (state.layers.snap) {
        snapX = DesignEdits.snapTo(
          DesignEdits.snapCandidates(
            design,
            horizontal: true,
            ignoreId: grip.elementId,
          ),
          raw.x,
          withinMm: within,
        );
        snapY = DesignEdits.snapTo(
          DesignEdits.snapCandidates(
            design,
            horizontal: false,
            ignoreId: grip.elementId,
          ),
          raw.y,
          withinMm: within,
        );
      }
      at = Vec2(snapX ?? raw.x, snapY ?? raw.y);
      snapped = snapX != null || snapY != null;
    }

    switch (grip.kind) {
      case GripKind.boundary:
        if (grip.dividerId != null) {
          controller.moveDividerAcross(grip.dividerId!, at);
        } else if (grip.memberIndex != null) {
          controller.moveFrameMember(
            grip.memberIndex!,
            DesignEdits.frameMemberOffset(design, grip.memberIndex!, at),
          );
        }
        setState(() => _snapped = snapped ? at : null);
      case GripKind.move:
        final element = design.elementById(grip.elementId);
        if (element is DividerElement) {
          controller.moveDividerTo(grip.elementId, at);
        } else if (element != null) {
          controller.select(grip.elementId);
          controller.dragElement(grip.elementId, at - element.anchor);
        }
        setState(() => _snapped = snapped ? at : null);
      case GripKind.endStart:
      case GripKind.endFinish:
        final start = grip.kind == GripKind.endStart;
        final element = design.elementById(grip.elementId);
        switch (element) {
          case DividerElement():
            controller.moveDividerEnd(
              grip.elementId,
              startEnd: start,
              to: at,
            );
          case DimensionElement():
            controller.moveDimensionEnd(
              grip.elementId,
              to: at,
              startEnd: start,
            );
          case ArrowElement():
            controller.moveArrowEnd(grip.elementId, to: at, startEnd: start);
          default:
            break;
        }
        setState(() => _snapped = snapped ? at : null);
      case GripKind.offset:
        controller.setDimensionOffset(grip.elementId, raw);
        setState(() => _snapped = null);
    }
  }

  /// Where a drag on an angled design lands, snapped to the design's own
  /// geometry — the point, the line or the alignment nearest it — or null
  /// where nothing is near. Each grip snaps the way it moves: an end as a
  /// point, a bar or a side of the frame square to itself, a whole element
  /// by alignment.
  Snapped? _byGeometry(Design design, Grip grip, Vec2 raw, double within) {
    switch (grip.kind) {
      case GripKind.boundary:
        if (grip.dividerId case final id?) {
          final bar = design.dividerById(id);
          if (bar == null) return null;
          return CadSnap.across(
            design,
            bar.segment,
            raw,
            withinMm: within,
            bandMm: bar.widthMm / 2 + Tol.samePointMm,
            ignoreId: id,
            insideOf: design.sectionHolding(bar.parentId),
          );
        }
        final frame = design.frame;
        final index = grip.memberIndex;
        if (frame == null || index == null) return null;
        final corners = frame.outline.corners;
        if (index < 0 || index >= corners.length) return null;
        return CadSnap.across(
          design,
          Segment(corners[index], corners[(index + 1) % corners.length]),
          raw,
          withinMm: within,
          bandMm: frame.profileMm + Tol.samePointMm,
        );
      case GripKind.endStart:
      case GripKind.endFinish:
        final element = design.elementById(grip.elementId);
        return CadSnap.point(
          design,
          raw,
          withinMm: within,
          ignoreId: grip.elementId,
          insideOf: element is DividerElement
              ? design.sectionHolding(element.parentId)
              : null,
        );
      case GripKind.move:
        return CadSnap.aligned(
          design,
          raw,
          withinMm: within,
          ignoreId: grip.elementId,
        );
      case GripKind.offset:
        return null;
    }
  }

  /// Asks for the note's words, then puts it where the user clicked.
  Future<void> _askForNote(WorkspaceController controller, Vec2 at) async {
    final text = await showDialog<String>(
      context: context,
      builder: (context) {
        final field = TextEditingController();
        return AlertDialog(
          title: Text(context.l10n.cadNoteTitle),
          content: TextField(
            controller: field,
            autofocus: true,
            decoration: InputDecoration(hintText: context.l10n.cadNoteHint),
            onSubmitted: (value) => Navigator.of(context).pop(value),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: Text(context.l10n.actCancel),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(field.text),
              child: Text(context.l10n.actAdd),
            ),
          ],
        );
      },
    );
    if (text != null) controller.addNote(text, at);
  }

  /// A one-click tool: the line tools, and the note.
  void _clickInside(WorkspaceController controller, String inside, Vec2 at) {
    switch (_inside) {
      case InsideTool.horizontalLine:
        controller.addLineInside(inside, at, horizontal: true);
      case InsideTool.verticalLine:
        controller.addLineInside(inside, at, horizontal: false);
      case InsideTool.note:
        _askForNote(controller, at);
      default:
        break;
    }
    setState(() {
      _inside = InsideTool.select;
      _holding = null;
      _editing = null;
    });
  }

  /// A corner of a polyline. Clicking the first corner again closes it;
  /// clicking anywhere else adds another corner.
  void _cornerInside(
    WorkspaceController controller,
    String inside,
    Vec2 at,
    ViewTransform view,
  ) {
    final reach = view.lengthToSheet(13);
    if (_corners.length >= 2 && _corners.first.distanceTo(at) <= reach) {
      controller.addShapeInside(inside, [..._corners], closed: true);
      setState(() {
        _corners.clear();
        _inside = InsideTool.select;
      });
      return;
    }
    setState(() => _corners.add(at));
  }

  /// The end of a drag with a shape tool: what the user dragged out is made,
  /// inside the opening they are editing.
  void _finishDrag(WorkspaceController controller, String inside, Vec2 to) {
    final from = _from;
    if (from == null) return;
    if (from.distanceTo(to) >= Tol.minLineMm) {
      switch (_inside) {
        case InsideTool.straightLine:
          controller.addShapeInside(inside, [from, to]);
        case InsideTool.rectangle:
          controller.addShapeInside(
            inside,
            [
              from,
              Vec2(to.x, from.y),
              to,
              Vec2(from.x, to.y),
            ],
            closed: true,
          );
        case InsideTool.dimension:
          controller.addDimension(from, to);
        case InsideTool.arrow:
          controller.addArrow(from, to);
        default:
          break;
      }
    }
    setState(() {
      _from = null;
      _inside = InsideTool.select;
    });
  }

  void _up(WorkspaceController controller, String? insideOf) {
    final pointer = _pointer;
    if (_from != null && insideOf != null && pointer != null) {
      _finishDrag(controller, insideOf, pointer);
    }
    controller.endGesture();
    setState(() {
      _holding = null;
      _snapped = null;
    });
  }
}

/// What the pointer does inside the opening being edited.
///
/// The same tools as the sheet, working on the opening instead of the
/// design. Which one is picked says what to make; the **opening** says where
/// it belongs, so nothing is asked after a line is drawn.
enum InsideTool {
  /// Pick something, which is what a click does the rest of the time.
  select('Select', Icons.near_me_outlined, InsideGesture.click),

  /// Lay a horizontal line across the opening where the user clicks.
  horizontalLine('Horizontal line', Icons.horizontal_rule, InsideGesture.click),

  /// The same, standing up.
  verticalLine('Vertical line', Icons.vertical_align_center,
      InsideGesture.click),

  /// A line at whatever angle it is dragged at.
  straightLine('Straight line', Icons.show_chart, InsideGesture.drag),

  /// Four bars enclosing a pane, dragged corner to opposite corner.
  rectangle('Rectangle', Icons.crop_square, InsideGesture.drag),

  /// A chain of bars: a click for each corner, and the first one again to
  /// close it.
  polyline('Polyline', Icons.timeline, InsideGesture.chain),

  /// A figure measuring two points inside the opening.
  dimension('Dimension', Icons.straighten, InsideGesture.drag),

  /// An arrow, dragged from its tail to its point.
  arrow('Arrow', Icons.north_east, InsideGesture.drag),

  /// A note, typed where it is put.
  note('Note', Icons.title, InsideGesture.click);

  const InsideTool(this.label, this.icon, this.gesture);
  final String label;
  final IconData icon;
  final InsideGesture gesture;

  /// [label], in [l].
  String labelIn(AppLocalizations l) => switch (this) {
    select => l.toolSelect,
    horizontalLine => l.inHorizontalLine,
    verticalLine => l.inVerticalLine,
    straightLine => l.toolLine,
    rectangle => l.toolRectangle,
    polyline => l.toolPolyline,
    dimension => l.toolDimension,
    arrow => l.toolArrow,
    note => l.toolNote,
  };

  /// True when what this tool makes is part of the opening: a bar, and the
  /// panes it divides the opening into. A figure, an arrow and a note
  /// describe the design rather than build it, so they have no parent —
  /// `_carryContents` transforms declared children and nothing else.
  bool get builds => switch (this) {
        horizontalLine || verticalLine || straightLine || rectangle ||
            polyline =>
          true,
        select || dimension || arrow || note => false,
      };
}

/// How a tool is worked: one click, a drag, or a click for each corner.
enum InsideGesture { click, drag, chain }

/// The tools for drawing inside an opening.
///
/// An opening is a container, not a single pane: it can hold its own bars
/// and its own glass and panels. This strip appears whenever any part of an
/// opening is picked, and every line it draws belongs to that opening —
/// dividing it, never ending it, and travelling with it ever afterwards.
///
/// Nothing here divides an opening on its own. An opening with no line drawn
/// in it stays one pane, however tall it is.
class _InsideBar extends StatelessWidget {
  final Design design;
  final SectionElement opening;
  final OpeningElement? mechanism;
  final InsideTool tool;
  final DesignElement? selected;
  final ValueChanged<InsideTool> onTool;
  final VoidCallback onErase;

  const _InsideBar({
    required this.design,
    required this.opening,
    required this.mechanism,
    required this.tool,
    required this.selected,
    required this.onTool,
    required this.onErase,
  });

  @override
  Widget build(BuildContext context) {
    final erasable = selected != null &&
        (selected is DividerElement &&
            design.sectionHolding((selected! as DividerElement).parentId) ==
                opening.id);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: context.palette.surface,
        border: Border(bottom: BorderSide(color: context.palette.hairline)),
      ),
      // The strip flows onto another line rather than running off the edge.
      //
      // A row of ten tools and a caption is wider than the drawing is on any
      // ordinary screen, and a `Row` has no answer to that but to overflow —
      // which put the render error over the whole view the moment any part
      // of an opening was picked, because picking one is what puts this
      // strip up. Wrapping is what a toolbar does when it runs out of room:
      // every tool stays reachable, and the drawing below simply starts
      // lower. The caption is bounded by the width there actually is, which
      // is a relationship and not a chosen number, so it ellipsises rather
      // than pushing the tools off on a narrow window.
      child: LayoutBuilder(
        builder: (context, constraints) => Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 6,
          runSpacing: 6,
          children: [
            ConstrainedBox(
              constraints: BoxConstraints(maxWidth: constraints.maxWidth),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.account_tree_outlined,
                      size: 15, color: context.palette.primary),
                  const SizedBox(width: 7),
                  Flexible(
                    child: Text(
                      context.l10n.cadInside(
                        mechanism?.mechanism
                                .labelIn(context.words)
                                .toLowerCase() ??
                            context.l10n.cadThisOpening,
                        Measurements.sizeOf(design, opening),
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontFamily: AppTheme.fontFamily,
                        fontFamilyFallback: AppTheme.fontFallback,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: context.palette.ink,
                      ),
                    ),
                  ),
                  const SizedBox(width: 7),
                ],
              ),
            ),
            for (final option in InsideTool.values)
              _InsideButton(
                label: option.labelIn(context.l10n),
                icon: option.icon,
                on: tool == option,
                onTap: () => onTool(option),
              ),
            const SizedBox(width: 2),
            _InsideButton(
              label: context.l10n.inErase,
              icon: Icons.backspace_outlined,
              on: false,
              enabled: erasable,
              onTap: onErase,
            ),
          ],
        ),
      ),
    );
  }
}

class _InsideButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool on;
  final bool enabled;
  final VoidCallback onTap;

  const _InsideButton({
    required this.label,
    required this.icon,
    required this.on,
    required this.onTap,
    this.enabled = true,
  });

  @override
  Widget build(BuildContext context) {
    final colour = !enabled
        ? context.palette.muted.withValues(alpha: 0.45)
        : on
            ? context.palette.onNotice
            : context.palette.ink;
    return Material(
      color: on ? context.palette.notice : Colors.transparent,
      borderRadius: BorderRadius.circular(7),
      child: InkWell(
        onTap: enabled ? onTap : null,
        borderRadius: BorderRadius.circular(7),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 15, color: colour),
              const SizedBox(width: 5),
              Text(
                label,
                style: TextStyle(
                  fontFamily: AppTheme.fontFamily,
                  fontFamilyFallback: AppTheme.fontFallback,
                  fontSize: 12,
                  fontWeight: on ? FontWeight.w700 : FontWeight.w500,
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

/// Typing a new figure over one on the drawing.
///
/// It opens where the figure is written, so what is being changed is never
/// in doubt, and it shows centimetres because that is what the user works
/// in. Applying it moves the geometry the figure measures. There is no way
/// from here to change the number alone: a figure that did not match the
/// design would be a lie about what gets built.
class _FigureEditor extends StatefulWidget {
  final DimensionHandle figure;
  final Size within;
  final ValueChanged<double> onApply;
  final VoidCallback onCancel;

  const _FigureEditor({
    required this.figure,
    required this.within,
    required this.onApply,
    required this.onCancel,
  });

  @override
  State<_FigureEditor> createState() => _FigureEditorState();
}

class _FigureEditorState extends State<_FigureEditor> {
  static const double _width = 212;
  static const double _height = 128;

  // A figure the user has not given opens empty: the sketch's reading of
  // it is a guess, and offering it would be writing the guess down.
  late final String _shown =
      widget.figure.known ? Units.format(widget.figure.valueMm) : '';
  late final TextEditingController _field = TextEditingController(
    text: _shown,
  )..selection = TextSelection(baseOffset: 0, extentOffset: _shown.length);
  final FocusNode _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance
        .addPostFrameCallback((_) => _focus.requestFocus());
  }

  @override
  void dispose() {
    _field.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _apply() {
    final value = Units.parse(_field.text);
    if (value == null || value <= 0) {
      widget.onCancel();
      return;
    }
    widget.onApply(value);
  }

  @override
  Widget build(BuildContext context) {
    // Beside the figure, and always on the sheet: a card off the edge of the
    // view would be a figure the user could not type into.
    final at = widget.figure.rect.center;
    final left = (at.dx - _width / 2).clamp(8.0, widget.within.width - _width - 8);
    final top = (at.dy + 16).clamp(8.0, widget.within.height - _height - 8);

    return Positioned(
      left: left,
      top: top,
      width: _width,
      child: Material(
        elevation: 6,
        borderRadius: BorderRadius.circular(10),
        color: context.palette.surface,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                widget.figure.label,
                style: TextStyle(
                  fontFamily: AppTheme.fontFamily,
                  fontFamilyFallback: AppTheme.fontFallback,
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.6,
                  color: context.palette.muted,
                ),
              ),
              const SizedBox(height: 6),
              TextField(
                controller: _field,
                focusNode: _focus,
                autofocus: true,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [
                  const LatinDigits(),
                  FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
                ],
                style: const TextStyle(
                  fontFamily: AppTheme.fontFamily,
                  fontFamilyFallback: AppTheme.fontFallback,
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
                decoration: const InputDecoration(
                  suffixText: Units.symbol,
                  isDense: true,
                  contentPadding:
                      EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                ),
                onSubmitted: (_) => _apply(),
              ),
              const SizedBox(height: 8),
              // Each button takes its share of the card, so Apply is never
              // pushed off its edge where a press could miss it.
              Row(
                children: [
                  Expanded(
                    child: TextButton(
                      onPressed: widget.onCancel,
                      child: Text(context.l10n.actCancel, maxLines: 1),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: FilledButton(
                      onPressed: _apply,
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                      ),
                      child: Text(context.l10n.actApply, maxLines: 1),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// What the drawing is showing, as a row of switches.
class _LayerBar extends StatelessWidget {
  final CadLayers layers;
  final ValueChanged<CadLayers> onChanged;
  final VoidCallback onFit;

  const _LayerBar({
    required this.layers,
    required this.onChanged,
    required this.onFit,
  });

  @override
  Widget build(BuildContext context) => Container(
        color: context.palette.surface,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              _Chip(
                label: context.l10n.layDimensions,
                icon: Icons.straighten,
                on: layers.dimensions,
                onTap: () =>
                    onChanged(layers.copyWith(dimensions: !layers.dimensions)),
              ),
              _Chip(
                label: context.l10n.layHatching,
                icon: Icons.texture,
                on: layers.hatching,
                onTap: () =>
                    onChanged(layers.copyWith(hatching: !layers.hatching)),
              ),
              _Chip(
                label: context.l10n.layOpenings,
                icon: Icons.door_sliding_outlined,
                on: layers.openings,
                onTap: () =>
                    onChanged(layers.copyWith(openings: !layers.openings)),
              ),
              _Chip(
                label: context.l10n.layCentreLines,
                icon: Icons.more_vert,
                on: layers.centreLines,
                onTap: () => onChanged(
                  layers.copyWith(centreLines: !layers.centreLines),
                ),
              ),
              _Chip(
                label: context.l10n.layNotes,
                icon: Icons.short_text,
                on: layers.annotations,
                onTap: () => onChanged(
                  layers.copyWith(annotations: !layers.annotations),
                ),
              ),
              _Chip(
                label: context.l10n.layMyDrawing,
                icon: Icons.gesture,
                on: layers.sketch,
                onTap: () => onChanged(layers.copyWith(sketch: !layers.sketch)),
              ),
              // What is round the back — a door's hinges — dashed. Off by
              // default, because the drawing is of the face you are at.
              _Chip(
                label: context.l10n.layHidden,
                icon: Icons.visibility_off_outlined,
                on: layers.hiddenDetail,
                onTap: () => onChanged(
                  layers.copyWith(hiddenDetail: !layers.hiddenDetail),
                ),
              ),
              _Chip(
                label: context.l10n.layGrid,
                icon: Icons.grid_4x4,
                on: layers.grid,
                onTap: () => onChanged(layers.copyWith(grid: !layers.grid)),
              ),
              const SizedBox(width: 6),
              const SizedBox(
                height: 22,
                child: VerticalDivider(width: 12),
              ),
              _Chip(
                label: context.l10n.layHandles,
                icon: Icons.open_with,
                on: layers.grips,
                onTap: () => onChanged(layers.copyWith(grips: !layers.grips)),
              ),
              _Chip(
                label: context.l10n.laySnap,
                icon: Icons.control_point,
                on: layers.snap,
                onTap: () => onChanged(layers.copyWith(snap: !layers.snap)),
              ),
              const SizedBox(width: 6),
              TextButton.icon(
                onPressed: onFit,
                icon: const Icon(Icons.fit_screen_outlined, size: 17),
                label: Text(context.l10n.layFit),
              ),
            ],
          ),
        ),
      );
}

class _Chip extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool on;
  final VoidCallback onTap;

  const _Chip({
    required this.label,
    required this.icon,
    required this.on,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(right: 6),
        child: Material(
          color: on
              ? context.palette.primary.withValues(alpha: 0.1)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(8),
            child: Padding(
              padding:
                  const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              child: Row(
                children: [
                  Icon(
                    icon,
                    size: 15,
                    color: on ? context.palette.primary : context.palette.muted,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    label,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: on ? FontWeight.w600 : FontWeight.w500,
                      color: on ? context.palette.primary : context.palette.muted,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
}

/// The strip along the bottom that a drafting program has: where the pointer
/// is, what is selected, what the drawing is at.
/// Opens the design set out on a sheet of paper.
class _SheetButton extends StatelessWidget {
  final VoidCallback onTap;

  const _SheetButton({required this.onTap});

  @override
  Widget build(BuildContext context) => FloatingBar(
    child: InkWell(
      key: CadView.sheetKey,
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.article_outlined,
              size: 19,
              color: context.palette.primary,
            ),
            const SizedBox(width: 7),
            Flexible(
              child: Text(
                context.l10n.shTitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: context.palette.primary,
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _StatusBar extends StatelessWidget {
  final WorkspaceState state;
  final Vec2? pointer;
  final double scale;

  const _StatusBar({
    required this.state,
    required this.pointer,
    required this.scale,
  });

  @override
  Widget build(BuildContext context) {
    final selected = state.selected;
    final design = state.design;

    // The drawing scale, as a drawing states it: one to something.
    final ratio = scale <= 0 ? 0 : (1 / scale);
    final rounded = _nearestDrawingScale(ratio.toDouble());

    return Container(
      decoration: BoxDecoration(
        color: context.palette.surface,
        border: Border(top: BorderSide(color: context.palette.cad.border)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
      child: DefaultTextStyle(
        // The family has to be named. A DefaultTextStyle replaces the
        // inherited one rather than merging with it, so leaving it out drops
        // the theme's font and the text renders blank on the web.
        style: TextStyle(
          fontFamily: AppTheme.fontFamily,
          fontFamilyFallback: AppTheme.fontFallback,
          fontSize: 12,
          color: context.palette.muted,
          fontFeatures: [FontFeature.tabularFigures()],
        ),
        child: LayoutBuilder(
          builder: (context, constraints) {
            // A status bar that overflows is worse than one that says less,
            // so the middle of it goes first as the panel narrows.
            final roomy = constraints.maxWidth > 620;
            return Row(
              // Space between, with a group either end: the readings belong
              // at the left of the bar and what is selected at the right,
              // and neither should drift towards the middle as the panel
              // changes width.
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Flexible(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // The readout gives way before anything overflows:
                      // with the list of parts open beside a narrow window
                      // the whole bar can be under three hundred pixels.
                      Flexible(
                        child: Text(
                          pointer == null
                              ? 'X —   Y —'
                              : 'X ${Units.format(pointer!.x)}   '
                                  'Y ${Units.format(pointer!.y)} '
                                  '${Units.symbol}',
                          maxLines: 1,
                          softWrap: false,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 18),
                      Text(
                        context.figure('1 : $rounded'),
                        maxLines: 1,
                        softWrap: false,
                      ),
                      if (roomy) ...[
                        const SizedBox(width: 18),
                        Flexible(
                          child: Text(
                            context.l10n.cadCounts(
                              design.sections.length,
                              design.dividers.length,
                              design.openings.length,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 16),
                Flexible(
                  child: Text(
                    (selected == null
                            ? null
                            : elementLabelIn(context.words, selected)) ??
                        (roomy ? context.l10n.cadTapSomething : ''),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.end,
                    style: TextStyle(
                      fontFamily: AppTheme.fontFamily,
                      fontFamilyFallback: AppTheme.fontFallback,
                      fontSize: 12,
                      fontWeight: selected == null
                          ? FontWeight.w500
                          : FontWeight.w600,
                      color:
                          selected == null ? context.palette.muted : context.palette.ink,
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  /// The nearest of the ratios drawings are actually issued at.
  int _nearestDrawingScale(double ratio) {
    const steps = [1, 2, 5, 10, 20, 25, 50, 100, 200, 500, 1000];
    var best = steps.first;
    var bestGap = double.infinity;
    for (final step in steps) {
      final gap = (step - ratio).abs();
      if (gap < bestGap) {
        bestGap = gap;
        best = step;
      }
    }
    return best;
  }
}

