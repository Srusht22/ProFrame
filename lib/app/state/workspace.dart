import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/dimensions/measurements.dart';
import '../../domain/dimensions/scale.dart';
import '../../domain/editing/design_edits.dart';
import '../../domain/editing/ink_follows.dart';
import '../../domain/geometry/tolerances.dart';
import '../../domain/geometry/vec2.dart';
import '../../domain/hardware/opening_hardware.dart';
import '../../domain/model/design.dart';
import '../../domain/model/design_completion.dart';
import '../../domain/model/elements.dart';
import '../../domain/model/infill.dart';
import '../../domain/model/materials.dart';
import '../../domain/model/new_design_setup.dart';
import '../../domain/model/question.dart';
import '../../domain/pricing/price_readiness.dart';
import '../../domain/pricing/price_result.dart';
import '../../domain/pricing/pricing_access.dart';
import '../../domain/pricing/profile_selection.dart';
import '../../domain/recognition/geometry_feedback.dart';
import '../../domain/recognition/interpreter.dart';
import '../../domain/recognition/opening_symbol.dart';
import '../../domain/sections/section_builder.dart';
import '../../domain/site/site_photo.dart';
import '../../domain/site/site_plan.dart';
import '../../domain/site/site_to_design.dart';
import '../../domain/sketch/stroke.dart';
import '../../domain/solid/camera.dart';
import '../../domain/solid/mesh.dart';
import '../../domain/text/names.dart';
import '../../infrastructure/customer_store.dart';
import '../../infrastructure/design_store.dart';
import '../canvas/cad_layers.dart';
import '../viewer/view_mode.dart';
import 'access.dart';
import 'cloud.dart';
import 'language.dart';
import 'tools.dart';

/// Everything on screen at once.
@immutable
class WorkspaceState {
  final Design design;
  final Tool tool;
  final WorkspaceView view;

  /// The id of the part the user has picked, if any.
  final String? selectedId;

  /// Questions the reading could not answer. Shown to the user; never
  /// answered by the application.
  final List<DesignQuestion> questions;

  /// Questions this design has already had put to it and settled — answered
  /// or waved away. They do not come back at the next reading: being asked
  /// the same thing twice is being asked to say twice what was said once.
  final Set<String> settledQuestions;

  /// Everything to put to the user: what the reading could not answer, and
  /// what a new opening still needs saying about.
  ///
  /// **The second kind is worked out from the design, not stored.** An
  /// opening with no answer on it is an opening nobody has been asked about,
  /// so the question appears the moment the opening exists — however it was
  /// made — and is gone the moment it is answered, because the answer is on
  /// the opening and the opening is in the file. Nothing has to remember to
  /// raise it, and nothing can raise it twice: not a re-reading, not
  /// switching between the drawing and the model, not a line drawn inside
  /// it, and not opening the design again tomorrow.
  ///
  /// **Only a design begun as holding both is asked.** The user's words:
  /// *for the door and the window category there is no need to ask whether
  /// it is a door or a window.* A door design's leaves are doors and a
  /// window design's are windows — the user said so when they chose what to
  /// draw — and a sliding design's leaves follow a door. Only a Door &
  /// window assembly says nothing about any one leaf, so only there is the
  /// question put. Every leaf can still be made the other kind on its own
  /// panel.
  ///
  /// A design of a category this version does not know is asked nothing:
  /// it is shown as it was saved, and an answer would change it.
  List<DesignQuestion> get allQuestions => design.isUnsupported
      ? const []
      : [
    ...questions,
    for (final opening in design.openingsInOrder)
      if (opening.kind == null &&
          design.kind.leafDefault == null &&
          !settledQuestions.contains(openingKindQuestion(opening.id)))
        DesignQuestion.said((w) => DesignQuestion(
          id: openingKindQuestion(opening.id),
          prompt: w.qKindPrompt(design.nameOfIn(w, opening)),
          detail: w.qKindDetail,
          aboutIds: [opening.id, opening.sectionId],
          // A leaf is one or the other. `both` is what the assembly
          // can be and never what a single leaf is, so it is not among
          // the answers to this question.
          options: [
            for (final kind in DesignKind.leafKinds)
              QuestionOption(
                key: kind.name,
                label: kind.labelIn(w),
                detail: kind == DesignKind.door
                    ? w.qKindDoorDetail
                    : w.qKindWindowDetail,
              ),
          ],
        )),
  ];

  /// The outstanding "what is this opening" questions, in drawing order.
  ///
  /// These are put as an alert over the whole workspace rather than in the
  /// panel below it, because a new leaf's kind is the one question the user
  /// is expected to answer there and then — it is about something the
  /// application has just built for them, and it changes what is built on it.
  /// The design stands either way: **Not now** leaves the leaf following the
  /// design and the opening exactly as the mark made it.
  List<DesignQuestion> get openingKindQuestions => [
    for (final q in allQuestions)
      if (q.id.startsWith('kind-')) q,
  ];

  /// What the validator finds wrong with an angled design's geometry, in
  /// words — worked out from the design on the screen, never stored, so a
  /// problem put right is gone with the design it was found in. Nothing for
  /// a standard design (see [GeometryFeedback]).
  GeometryFeedback get geometryFeedback => GeometryFeedback.of(design);

  /// The questions the panel under the drawing shows: everything the reading
  /// could not settle, which is about the sheet rather than about one leaf.
  List<DesignQuestion> get sheetQuestions => [
    for (final q in allQuestions)
      if (!q.id.startsWith('kind-') &&
          q.id != SketchInterpreter.outlineGapQuestion)
        q,
  ];

  /// The outline drawn with one side missing, if it has not been answered.
  ///
  /// Put as an alert over the work rather than in the panel below it: the
  /// whole design waits on it — there is no frame, no section and nothing to
  /// open until the user says whether that side is meant to be open — and
  /// it is the first thing they need to know after reading the drawing.
  DesignQuestion? get outlineGapQuestion => allQuestions
      .where((q) => q.id == SketchInterpreter.outlineGapQuestion)
      .firstOrNull;

  /// What a new door or door & window design is built of — panel, glass or
  /// both — while it has not been said; or null.
  ///
  /// Asked as the design starts, before anything is drawn: the user's words,
  /// *when starting a new door, ask how it should be constructed*. Only a
  /// design whose kind [DesignKind.asksConstruction] starts
  /// [Construction.pending], so a window, a sliding set and every design
  /// kept before this question existed are never asked. **Not now** puts it
  /// away for good, and the **Material** tool does the same work part by
  /// part whenever the user likes.
  DesignQuestion? get constructionQuestion {
    if (design.construction != Construction.pending) return null;
    if (settledQuestions.contains(constructionQuestionId)) return null;
    final door = design.kind == DesignKind.door;
    return DesignQuestion.said((w) => DesignQuestion(
      id: constructionQuestionId,
      prompt: door ? w.qConstructionDoor : w.qConstructionDesign,
      detail: w.qConstructionDetail,
      options: [
        for (final c in const [
          Construction.panel,
          Construction.glass,
          Construction.both,
        ])
          QuestionOption(key: c.name, label: c.labelIn(w)),
      ],
    ));
  }

  /// Which parts are glass and which are panel, in a design said to be
  /// both, once the drawing has been read and nothing else is waiting; or
  /// null.
  ///
  /// The parts are the user's own: the ones their lines made. Where there is
  /// only one, nothing is divided for them — the question says so, and
  /// offers the drawing back to draw a divider. That is a different
  /// question, so putting it away does not put away the one that follows
  /// once there are parts to choose between.
  DesignQuestion? get partsQuestion {
    if (design.construction != Construction.both || design.partsAsked) {
      return null;
    }
    if (design.frame == null || needsReading) return null;
    if (outlineGapQuestion != null || openingKindQuestions.isNotEmpty) {
      return null;
    }
    final parts = Infill.partsOf(design);
    if (parts.isEmpty) return null;
    final id = parts.length < 2 ? onePartQuestionId : partsQuestionId;
    if (settledQuestions.contains(id)) return null;
    return DesignQuestion.said((w) => DesignQuestion(
      id: id,
      prompt: parts.length < 2 ? w.qOnePart : w.qParts,
      detail: parts.length < 2 ? w.qOnePartDetail : w.qPartsDetail,
      aboutIds: [for (final part in parts) part.id],
      options: const [],
    ));
  }

  static const constructionQuestionId = 'construction';
  static const partsQuestionId = 'parts';
  static const onePartQuestionId = 'parts-one';

  /// Whether one of the alerts over the work is up, or waiting to be:
  /// the side left open, what a leaf is, what a door is built of, or which
  /// parts are glass and which panel.
  ///
  /// A door said to be both is waiting on which parts are which — even
  /// while the user is off drawing the divider that makes the parts — and
  /// what comes after (the sizes, the note that the drawing was
  /// straightened) comes after, not over the drawing they are making.
  bool get waitingOnAnAlert =>
      outlineGapQuestion != null ||
      openingKindQuestions.isNotEmpty ||
      constructionQuestion != null ||
      (design.construction == Construction.both && !design.partsAsked);

  /// The sizes still to be given, once the design is ready to be asked for
  /// them — its outline read, the sheet read, and nothing else waiting on
  /// the user — as their keys joined into one string; or empty.
  ///
  /// A string, so that watching it says both whether to ask and whether
  /// what is outstanding has changed since the user was last asked: a line
  /// drawn and read makes a new size, and that is worth asking about, where
  /// the same list again is not.
  String get sizesToAsk {
    final said = design.measured;
    if (said == null || design.frame == null || needsReading) return '';
    // Shown, not changed: no size is asked of it.
    if (design.isUnsupported) return '';
    if (waitingOnAnAlert) return '';
    return [
      for (final m in Measurements.of(design))
        if (m.asked && !said.contains(m.key)) m.key,
    ].join(',');
  }

  /// The id of the question that asks what one opening is.
  static String openingKindQuestion(String openingId) => 'kind-$openingId';

  /// True while the drawing has changes the geometry has not caught up with.
  /// It is the design's own (`Design.sketchUnread`), so it is undone, saved
  /// and reopened with the design, and a design's card and its price know
  /// it as well as this screen does.
  bool get needsReading => design.sketchUnread;

  /// Whether the user's own ink is shown over the geometry.
  final bool showSketch;

  /// Where the model is being looked at from — a way of looking at the
  /// design and no part of it: nothing here is ever written into the
  /// design, saved with it or undone with it.
  final Camera camera;

  /// What [camera] was last framed for — the design's own size and the
  /// view's — so the model is fitted to the view whenever either changes,
  /// and not over a view the user has set. Null until it first is.
  final String? framedFor;

  /// How far the openings are swung in the model view, 0 to 1.
  final double openFraction;

  /// The colour the pen draws in.
  final int penColour;

  /// What the technical drawing is showing. A way of looking at the design,
  /// never a change to it.
  final CadLayers layers;

  /// How the model is shown — technical, shaded, material or realistic.
  /// Only a way of looking at it: the same geometry in every mode, and
  /// never written into the design.
  final ViewMode viewMode;
  final bool groundPlane;

  /// Strokes the user has said are lines to build rather than opening marks.
  /// Their answer is kept, so the same mark is never asked about twice.
  final Set<String> notSymbols;

  /// Strokes a reading has already said it put right
  /// ([Interpretation.noticeablyCorrected]), so reading the same sheet
  /// again does not say it again.
  final Set<String> correctedStrokes;

  /// How many times a reading has put a standard design visibly right that
  /// it had not before: a new count is what brings up the quiet note
  /// *Geometry normalized for standard design.* (`NormalizedNote`). Never a
  /// question, and nothing waits on it.
  final int normalizedNotice;

  /// Who this state is as *work*: new whenever anything but a way of looking
  /// at the model changes, and the same object while only the camera, its
  /// framing, how far the leaves are swung, the view mode or the floor
  /// do.
  ///
  /// Turning the model is a stream of states, one a pointer move, and
  /// playing the swing is one a frame. Everything but the model view reads
  /// none of those, so it watches this (`WidgetRef.watchWork`) and is not
  /// rebuilt for them — the bars, the panels, the parts and the drawings
  /// stay as they are while the model turns.
  final Object work;

  WorkspaceState({
    required this.design,
    this.tool = Tool.pen,
    this.view = WorkspaceView.draw,
    this.selectedId,
    this.questions = const [],
    this.showSketch = true,
    this.camera = Camera.presentation,
    this.framedFor,
    this.openFraction = 0,
    this.penColour = 0xFF013E37,
    this.layers = const CadLayers(),
    this.viewMode = ViewMode.realistic,
    this.groundPlane = true,
    this.notSymbols = const {},
    this.settledQuestions = const {},
    this.correctedStrokes = const {},
    this.normalizedNotice = 0,
    Object? work,
  }) : work = work ?? _Work();

  /// [design] said to have strokes not read yet, or not, where [unread]
  /// says — and as it is where it says nothing.
  static Design _unread(Design design, bool? unread) =>
      unread == null || unread == design.sketchUnread
      ? design
      : design.copyWith(sketchUnread: unread);

  DesignElement? get selected =>
      selectedId == null ? null : design.elementById(selectedId!);

  WorkspaceState copyWith({
    Design? design,
    Tool? tool,
    WorkspaceView? view,
    String? selectedId,
    bool clearSelection = false,
    List<DesignQuestion>? questions,
    bool? needsReading,
    bool? showSketch,
    Camera? camera,
    String? framedFor,
    double? openFraction,
    int? penColour,
    CadLayers? layers,
    ViewMode? viewMode,
    bool? groundPlane,
    Set<String>? notSymbols,
    Set<String>? settledQuestions,
    Set<String>? correctedStrokes,
    int? normalizedNotice,
  }) => WorkspaceState(
    // Only the ways of looking keep the work as it was. Anything else given
    // here — and anything added here later — is a change to the work.
    work: clearSelection ||
            (design ??
                    tool ??
                    view ??
                    selectedId ??
                    questions ??
                    needsReading ??
                    showSketch ??
                    penColour ??
                    layers ??
                    notSymbols ??
                    settledQuestions ??
                    correctedStrokes ??
                    normalizedNotice) !=
                null
        ? _Work()
        : work,
    design: _unread(design ?? this.design, needsReading),
    tool: tool ?? this.tool,
    view: view ?? this.view,
    selectedId: clearSelection ? null : (selectedId ?? this.selectedId),
    questions: questions ?? this.questions,
    showSketch: showSketch ?? this.showSketch,
    camera: camera ?? this.camera,
    framedFor: framedFor ?? this.framedFor,
    openFraction: openFraction ?? this.openFraction,
    penColour: penColour ?? this.penColour,
    layers: layers ?? this.layers,
    viewMode: viewMode ?? this.viewMode,
    groundPlane: groundPlane ?? this.groundPlane,
    notSymbols: notSymbols ?? this.notSymbols,
    settledQuestions: settledQuestions ?? this.settledQuestions,
    correctedStrokes: correctedStrokes ?? this.correctedStrokes,
    normalizedNotice: normalizedNotice ?? this.normalizedNotice,
  );
}

/// One piece of work: compared by identity, so a new one is never equal to
/// the last.
class _Work {}

/// The workspace's state as a widget that shows the work sees it.
extension WatchingTheWork on WidgetRef {
  /// The workspace's state, rebuilding this widget whenever the work
  /// changes and never for a way of looking at the model — the camera, its
  /// framing, the leaves' swing, the view mode or the floor.
  ///
  /// For every widget that reads none of those, which is every widget but
  /// the model view: watching the whole state, they were built again for
  /// every pointer move while the model was turned and every frame while a
  /// swing played.
  WorkspaceState watchWork() =>
      watch(workspaceProvider.select((s) => _WorkOf(s))).state;
}

/// The state, equal to another exactly when it is the same work.
class _WorkOf {
  final WorkspaceState state;
  const _WorkOf(this.state);

  @override
  bool operator ==(Object other) =>
      other is _WorkOf && identical(other.state.work, state.work);

  @override
  int get hashCode => identityHashCode(state.work);
}

/// The workspace: the design, what is being done to it, and the way back.
class WorkspaceController extends Notifier<WorkspaceState> {
  final _undo = <Design>[];
  final _redo = <Design>[];

  /// Set while a drag is in progress, so a hundred little moves become one
  /// step on the way back rather than a hundred.
  Object? _gesture;

  int _ids = 0;

  @override
  WorkspaceState build() => WorkspaceState(
    design: Design.empty(id: _newId('design'), kind: DesignKind.window),
  );

  String _newId(String prefix) =>
      '$prefix-${DateTime.now().microsecondsSinceEpoch}-${_ids++}';

  /// **A design of a category this version does not know is shown, never
  /// changed.** Its category may change what its geometry means — a shape
  /// this version cannot read, rules it does not have — so reading its
  /// sheet, editing a part, giving a size or answering a question could
  /// rewrite it by the wrong category's rules; and keeping it would write
  /// it in this version's words, losing what only a later version
  /// understands. So this is the one place every change to the workspace
  /// passes, and while the design open is unsupported, a new version of
  /// that same design is refused here: it stays exactly as it was loaded.
  /// Everything that is only a way of looking — the view, the camera, what
  /// is picked, a highlight — goes on as for any design, and opening
  /// another design or beginning one is not a change to this one.
  ///
  /// **A design is changed only by somebody who may edit designs.** The
  /// same gate refuses a new version of the design in hand from anybody
  /// known not to hold `designs.edit` — drawing, reading, a size, a part,
  /// a material — so the work stays exactly as opened and only looking
  /// goes on. The design's pricing alone is the exception: its extras and
  /// its discount are checked where they are made (`DesignPricing`, by
  /// `extras.*` and `discounts.apply`) and come through [setPricing].
  /// Whatever is kept is asked of the store as well (`DesignStore.save`).
  @override
  set state(WorkspaceState value) {
    final was = super.state.design;
    final changes =
        value.design.id == was.id && !identical(value.design, was);
    final refused =
        changes &&
        (was.isUnsupported || (!_pricingOnly && !_mayEdit(was)));
    super.state = refused ? value.copyWith(design: was) : value;
  }

  /// Set while [setPricing] writes, so the gate knows the change is to the
  /// design's pricing alone.
  bool _pricingOnly = false;

  bool _mayEdit(Design design) {
    if (_proposing(design)) return true;
    final actor = ref.actorKnown();
    return actor == null || actor.can(Capability.designsEdit);
  }

  /// Whether [design] is a worker's proposal in the making: changed here,
  /// in the workspace, and never kept on the device or the backend until
  /// it is submitted and the owner approves it.
  bool _proposing(Design design) {
    final p = ref.read(proposalProvider);
    return p != null && p.active && p.designId == design.id;
  }

  /// Whether the person at the device may change the design in hand, as
  /// far as is known now.
  bool get mayEdit => _mayEdit(state.design);

  bool get canUndo => _undo.isNotEmpty;
  bool get canRedo => _redo.isNotEmpty;

  /// Begins a new design of [kind] straight away, for code that already
  /// knows everything about it — a test, or a design put together
  /// elsewhere. The screens never call it: they go through [begin], which
  /// will not start a design nobody has named. Here a name not given is
  /// left empty, never made up.
  @visibleForTesting
  void startDesign(
    DesignKind kind, {
    String? name,
    String? customer,
    String? customerId,
  }) {
    _undo.clear();
    _redo.clear();
    state = WorkspaceState(
      design: Design.empty(
        id: _newId('design'),
        kind: kind,
        name: name ?? '',
        customer: customer,
        customerId: customerId,
        measured: const {},
        construction: kind.asksConstruction ? Construction.pending : null,
      ),
    );
  }

  /// Begins the design a completed [setup] describes — the only way a new
  /// design comes into being from the screens. Nothing is filled in that
  /// the setup does not say: see `NewDesignSetup.begin`.
  void begin(NewDesignSetup setup) {
    if (ref.actorKnown() case final actor?) {
      actor.require(Capability.designsCreate);
    }
    _undo.clear();
    _redo.clear();
    state = WorkspaceState(design: setup.begin(id: _newId('design')));
  }

  void openDesign(Design design) {
    _undo.clear();
    _redo.clear();
    state = WorkspaceState(
      design: design,
      view: WorkspaceView.draw,
      // Every stroke a kept design was built from was read when it was
      // made, and anything that reading straightened is already the design
      // the user kept. Reading the same sheet again after opening it says
      // nothing; only a stroke drawn since is news (`NormalizedNote`).
      correctedStrokes: design.frame == null
          ? const {}
          : {for (final stroke in design.sketch.strokes) stroke.id},
    );
  }

  // ---------------------------------------------------------------- history

  void _remember({Object? coalesce}) {
    // Compared by value, not by identity: the keys are built by
    // interpolation, so two calls within one drag produce equal strings that
    // are not the same object, and comparing by identity would record every
    // step of the drag separately.
    if (coalesce != null && coalesce == _gesture) return;
    // Nothing of an unsupported design changes, so there is nothing to undo.
    if (state.design.isUnsupported) return;
    _gesture = coalesce;
    _undo.add(state.design);
    if (_undo.length > 120) _undo.removeAt(0);
    _redo.clear();
  }

  /// Call when a drag finishes, so the next one is a separate step.
  void endGesture() => _gesture = null;

  void undo() {
    if (_undo.isEmpty) return;
    _gesture = null;
    _redo.add(state.design);
    state = state.copyWith(design: _undo.removeLast(), clearSelection: true);
  }

  void redo() {
    if (_redo.isEmpty) return;
    _gesture = null;
    _undo.add(state.design);
    state = state.copyWith(design: _redo.removeLast(), clearSelection: true);
  }

  // ------------------------------------------------------------------ tools

  void useTool(Tool tool) =>
      state = state.copyWith(tool: tool, clearSelection: tool != Tool.select);

  void showView(WorkspaceView view) => state = state.copyWith(view: view);

  void toggleSketch() => state = state.copyWith(showSketch: !state.showSketch);

  void setPenColour(int colour) => state = state.copyWith(penColour: colour);

  void setLayers(CadLayers layers) => state = state.copyWith(layers: layers);

  /// Swings the view round the model.
  void orbit(double byYaw, double byPitch) =>
      state = state.copyWith(camera: state.camera.orbited(byYaw, byPitch));

  /// Slides the view across the model, in millimetres of model.
  void panCamera(double acrossMm, double downMm) =>
      state = state.copyWith(camera: state.camera.pannedBy(acrossMm, downMm));

  void zoomCamera(double factor) =>
      state = state.copyWith(camera: state.camera.zoomedBy(factor));

  /// Looks at the model from one of the named views, keeping the zoom and
  /// the pan so it reads as walking round it rather than starting again.
  void lookFrom(Camera view, {double? zoom}) => state = state.copyWith(
    camera: state.camera.lookingFrom(view).copyWith(zoom: zoom),
  );

  /// Frames the whole model from where it is being looked at now.
  void zoomToFit(double zoom) => state = state.copyWith(
    camera: state.camera.copyWith(zoom: zoom, target: Vec3.zero),
  );

  void setProjection(Projection projection) => state = state.copyWith(
    camera: state.camera.copyWith(projection: projection),
  );

  /// Back to the whole model, centred.
  void zoomExtents() => state = state.copyWith(camera: state.camera.reset());

  /// Looks through [camera], framed for [what] — the design's size and the
  /// view's — as the model view works it out. Only the view changes.
  void frame(Camera camera, {required String what}) =>
      state = state.copyWith(camera: camera, framedFor: what);

  /// Zooms by [factor] towards a point of the view, in millimetres of model
  /// right of and below its middle, so what is under the pointer stays
  /// under it.
  void zoomCameraToward(
    double factor, {
    required double acrossMm,
    required double downMm,
  }) => state = state.copyWith(
    camera: state.camera.zoomedToward(
      factor,
      acrossMm: acrossMm,
      downMm: downMm,
    ),
  );

  void setViewMode(ViewMode mode) => state = state.copyWith(viewMode: mode);

  void setGroundPlane(bool on) => state = state.copyWith(groundPlane: on);

  void setOpenFraction(double value) =>
      state = state.copyWith(openFraction: value.clamp(0.0, 1.0));

  // ----------------------------------------------------------------- ink

  /// Lays down a stroke exactly as it was made.
  void addStroke(List<StrokeSample> samples, {required Tool tool}) {
    if (samples.length < 2) return;
    _remember();
    _gesture = null;
    final stroke = Stroke(
      id: _newId('stroke'),
      samples: samples,
      tool: _toolKind(tool),
      colour: state.penColour,
    );
    state = state.copyWith(
      design: state.design.copyWith(sketch: state.design.sketch.add(stroke)),
      // A line drawn leaves the sheet to be read; a note or a figure,
      // which is added as itself, leaves it as it was.
      needsReading: tool.structural || state.needsReading,
    );

    // Annotation is not structure: it is added as itself, straight away.
    switch (tool) {
      case Tool.dimension:
        _addDimension(stroke);
      case Tool.arrow:
        _addArrow(stroke);
      default:
        break;
    }
  }

  StrokeTool _toolKind(Tool tool) => switch (tool) {
    Tool.line => StrokeTool.line,
    Tool.rectangle => StrokeTool.rectangle,
    Tool.polyline => StrokeTool.polyline,
    Tool.dimension => StrokeTool.dimension,
    Tool.arrow => StrokeTool.arrow,
    _ => StrokeTool.pen,
  };

  void _addDimension(Stroke stroke) {
    state = state.copyWith(
      design: state.design.copyWith(
        dimensions: [
          ...state.design.dimensions,
          DimensionElement(
            id: _newId('dim'),
            a: stroke.start,
            b: stroke.end,
            offsetMm: 0,
            fromStrokeId: stroke.id,
          ),
        ],
      ),
    );
  }

  void _addArrow(Stroke stroke) {
    state = state.copyWith(
      design: state.design.copyWith(
        arrows: [
          ...state.design.arrows,
          ArrowElement(
            id: _newId('arrow'),
            from: stroke.start,
            to: stroke.end,
            colour: state.penColour,
            fromStrokeId: stroke.id,
          ),
        ],
      ),
    );
  }

  /// A figure measuring two points the user dragged between.
  ///
  /// A dimension describes the design rather than building it, so it has no
  /// parent and is carried by nothing — the same as one drawn on the sheet.
  void addDimension(Vec2 a, Vec2 b) {
    if (a.distanceTo(b) < Tol.minLineMm) return;
    _remember();
    state = state.copyWith(
      design: state.design.copyWith(
        dimensions: [
          ...state.design.dimensions,
          DimensionElement(id: _newId('dimension'), a: a, b: b),
        ],
      ),
    );
  }

  /// An arrow, from its tail to its point.
  void addArrow(Vec2 from, Vec2 to) {
    if (from.distanceTo(to) < Tol.minLineMm) return;
    _remember();
    state = state.copyWith(
      design: state.design.copyWith(
        arrows: [
          ...state.design.arrows,
          ArrowElement(
            id: _newId('arrow'),
            from: from,
            to: to,
            colour: state.penColour,
          ),
        ],
      ),
    );
  }

  void addNote(String text, Vec2 at) {
    if (text.trim().isEmpty) return;
    _remember();
    final size = (state.design.heightMm * 0.045).clamp(40.0, 200.0);
    state = state.copyWith(
      design: state.design.copyWith(
        texts: [
          ...state.design.texts,
          TextElement(
            id: _newId('note'),
            text: text.trim(),
            at: at,
            sizeMm: size,
            colour: state.penColour,
          ),
        ],
      ),
    );
  }

  /// Rubs out one of the user's own marks, and anything read from it.
  void eraseStroke(String strokeId) {
    _remember();
    var design = state.design.copyWith(
      sketch: state.design.sketch.erase(strokeId),
      dividers: [
        for (final d in state.design.dividers)
          if (d.fromStrokeId != strokeId) d,
      ],
      dimensions: [
        for (final d in state.design.dimensions)
          if (d.fromStrokeId != strokeId) d,
      ],
      arrows: [
        for (final a in state.design.arrows)
          if (a.fromStrokeId != strokeId) a,
      ],
    );
    if (design.frame?.fromStrokeId == strokeId) {
      design = design.copyWith(clearFrame: true, sections: const []);
    }
    design = SectionBuilder.rebuild(design);
    state = state.copyWith(design: design, needsReading: true);
  }

  // ----------------------------------------------------------- the reading

  /// Reads the drawing as geometry.
  ///
  /// This is where cleaning happens and where it stops. Anything the reading
  /// is unsure about comes back as a question for the user.
  void readDrawing() {
    // A design of a category this version does not know is never read by
    // a known category's rules: it stays as it was saved.
    if (state.design.isUnsupported) return;
    _remember();
    final result = SketchInterpreter.interpret(
      state.design,
      notSymbols: state.notSymbols,
    );
    // What the reading visibly put right in a standard design, and had not
    // already said it had: said once, quietly, and never asked about.
    final corrected = result.noticeablyCorrected;
    final fresh = corrected.difference(state.correctedStrokes);
    state = state.copyWith(
      correctedStrokes: {...state.correctedStrokes, ...corrected},
      normalizedNotice: fresh.isEmpty ? null : state.normalizedNotice + 1,
      // The sizes the user gave outlast the reading, as everything else
      // they said does.
      design: Measurements.keepAfterReading(state.design, result.design),
      questions: [
        for (final question in result.questions)
          if (!state.settledQuestions.contains(question.id)) question,
      ],
      needsReading: false,
      view: result.design.frame == null
          ? WorkspaceView.draw
          : WorkspaceView.plan,
    );
  }

  void answer(String questionId, String optionKey) {
    final question = state.allQuestions.firstWhere(
      (q) => q.id == questionId,
      orElse: () => const DesignQuestion(id: '', prompt: '', options: []),
    );
    if (question.id.isEmpty) return;

    if (questionId.startsWith('kind-')) {
      // Only a leaf kind can be the answer, and an unrecognised key is no
      // answer at all rather than a guess written onto the opening.
      final said = DesignKind.leafKinds
          .where((k) => k.name == optionKey)
          .firstOrNull;
      if (said != null) {
        setOpeningKind(questionId.substring('kind-'.length), said);
      }
    } else if (questionId == SketchInterpreter.outlineGapQuestion) {
      // Kept open or closed, the answer is the design's, so every later
      // reading of the same sheet builds it the same way; and the sheet is
      // read again now, because that side is what the whole frame waited on.
      // "I will change it" changes nothing: the drawing is theirs to finish.
      final said = switch (optionKey) {
        'leave-open' => OutlineGap.leaveOpen,
        'close-it' => OutlineGap.closeIt,
        _ => null,
      };
      if (said != null) {
        state = state.copyWith(
          design: state.design.copyWith(outlineGap: said),
        );
        readDrawing();
      }
    } else if (questionId.startsWith('symbol-')) {
      _answerSymbol(questionId.substring('symbol-'.length), optionKey);
    } else if (questionId.startsWith('opening-')) {
      final sectionId = questionId.substring('opening-'.length);
      if (optionKey != 'keep-line') {
        final mechanism = OpeningMechanism.values.firstWhere(
          (m) => m.name == optionKey,
          orElse: () => OpeningMechanism.fixed,
        );
        _remember();
        state = state.copyWith(
          design: DesignEdits.setOpening(
            state.design,
            sectionId,
            openingId: _newId('opening'),
            mechanism: mechanism,
          ),
        );
      }
    }

    state = state.copyWith(
      questions: [
        for (final q in state.questions)
          if (q.id != questionId) q,
      ],
      settledQuestions: {...state.settledQuestions, questionId},
    );
  }

  /// Which section the user says a `<` or `>` belongs to.
  ///
  /// The mark is theirs and so is the answer: the section they name opens,
  /// and no other. Saying it is not a mark puts the strokes back as lines,
  /// exactly where they were drawn, and the answer is remembered so the
  /// question is not asked again.
  void _answerSymbol(String strokeId, String optionKey) {
    if (optionKey == 'not-a-symbol') {
      _remember();
      final notSymbols = {...state.notSymbols, strokeId};
      final result = SketchInterpreter.interpret(
        state.design,
        notSymbols: notSymbols,
      );
      state = state.copyWith(
        design: Measurements.keepAfterReading(state.design, result.design),
        notSymbols: notSymbols,
        questions: result.questions,
        // The sheet has just been read as a whole.
        needsReading: false,
      );
      return;
    }

    final stroke = state.design.sketch.byId(strokeId);
    final symbol = stroke == null ? null : OpeningSymbolReader.read(stroke);
    if (symbol == null) return;
    if (state.design.sectionById(optionKey) == null) return;

    _remember();
    state = state.copyWith(
      design: DesignEdits.setOpening(
        state.design,
        optionKey,
        openingId: _newId('opening'),
        mechanism: symbol.mechanism,
        markAt: symbol.centre,
        markGlyph: symbol.glyph,
        fromStrokeId: strokeId,
      ),
    );
  }

  /// A diagonal the user says was an opening symbol, not a bar.
  ///
  /// The line comes out and the panel it was drawn across becomes one leaf.
  /// This is the one place a line the user drew is removed by an answer, and
  /// it only happens because they said the line was never meant to be built.
  /// Turns a line the user drew into the opening it was standing for.
  ///
  /// A diagonal across a pane is how an opening is marked on an elevation,
  /// but the same line is also a glazing bar somebody wants built. The
  /// reading builds it as a bar, because that is what a line is, and this is
  /// the one-tap way to say it meant the other thing. It is an edit, offered
  /// on the bar's own panel, rather than a question asked at reading time:
  /// the drawing is turned into geometry either way, and the user changes
  /// what they want changed.
  void openSectionOfBar(String dividerId, OpeningMechanism mechanism) {
    if (mechanism == OpeningMechanism.fixed) return;

    DividerElement? divider;
    for (final candidate in state.design.dividers) {
      if (candidate.id == dividerId) divider = candidate;
    }
    if (divider == null) return;

    _remember();
    final at = divider.segment.midpoint;
    var design = DesignEdits.delete(state.design, dividerId);
    final section = SectionBuilder.sectionAt(design, at);
    if (section != null) {
      design = DesignEdits.setOpening(
        design,
        section.id,
        openingId: _newId('opening'),
        mechanism: mechanism,
      );
    }
    state = state.copyWith(design: design, clearSelection: true);
  }

  /// What one opening is — a door or a window — at the user's word.
  ///
  /// The answer goes on that opening and nowhere else: every other opening
  /// in the design is untouched, and the design's own kind is not changed,
  /// because one design may hold both. The ironmongery is worked out again
  /// from the opening, so a leaf that becomes a door gets its lever where a
  /// door's lever goes and a leaf that becomes a window gets its fastener
  /// where a window's goes.
  void setOpeningKind(String openingId, DesignKind kind) {
    // A leaf is a door or a window. `both` describes an assembly, so it can
    // never be written onto one opening.
    if (!DesignKind.leafKinds.contains(kind)) return;
    final opening = state.design.openingById(openingId);
    if (opening == null || opening.kind == kind) return;

    _remember();
    state = state.copyWith(
      design: OpeningHardware.settle(
        state.design.copyWith(
          openings: [
            for (final o in state.design.openings)
              if (o.id == openingId) o.copyWith(kind: kind) else o,
          ],
        ),
      ),
      questions: [
        for (final q in state.questions)
          if (q.id != WorkspaceState.openingKindQuestion(openingId)) q,
      ],
    );
  }

  /// What form a leaf's handle takes — a lever, a knob, a pull.
  ///
  /// The opening's, like everything else about the leaf, so the piece is
  /// worked out again from it and no other opening is touched.
  void setHandleKind(String openingId, HardwareKind handleKind) {
    final opening = state.design.openingById(openingId);
    if (opening == null || opening.handleKind == handleKind) return;

    _remember();
    state = state.copyWith(
      design: OpeningHardware.settle(
        state.design.copyWith(
          openings: [
            for (final o in state.design.openings)
              if (o.id == openingId) o.copyWith(handleKind: handleKind) else o,
          ],
        ),
      ),
    );
  }

  /// Fits or takes off a sliding leaf's pleated screen, or says whether it
  /// is opened by a sensor. Both are the opening's, and nothing else moves.
  void setOpeningFittings(
    String openingId, {
    bool? pleatedScreen,
    bool? automatic,
  }) {
    final opening = state.design.openingById(openingId);
    if (opening == null) return;
    if ((pleatedScreen ?? opening.pleatedScreen) == opening.pleatedScreen &&
        (automatic ?? opening.automatic) == opening.automatic) {
      return;
    }

    _remember();
    state = state.copyWith(
      design: OpeningHardware.settle(
        state.design.copyWith(
          openings: [
            for (final o in state.design.openings)
              if (o.id == openingId)
                o.copyWith(pleatedScreen: pleatedScreen, automatic: automatic)
              else
                o,
          ],
        ),
      ),
    );
  }

  // --------------------------------------------------- glass and panel

  /// What the user says the whole design is built of, as it starts.
  ///
  /// Panel or glass fills every part there is — usually none yet, because
  /// the question comes before the drawing — and every part a later line
  /// makes, in the [finish] they chose. Both fills nothing: which parts are
  /// which is asked once the drawing has parts, and only the user answers
  /// it. No line is drawn, moved or taken away in any case.
  void sayConstruction(Construction construction, {Finish? finish}) {
    if (construction == Construction.pending) return;
    _remember();
    final design = state.design;
    state = state.copyWith(
      design: construction == Construction.both || finish == null
          ? design.copyWith(construction: Construction.both)
          : Infill.fillWhole(design, construction, finish),
    );
  }

  /// **Not now**, on the question of what the design is built of. It is put
  /// away for good; the **Material** tool says the same, part by part.
  void putConstructionAway() {
    _remember();
    state = state.copyWith(
      design: state.design.copyWith(clearConstruction: true),
      settledQuestions: {
        ...state.settledQuestions,
        WorkspaceState.constructionQuestionId,
      },
    );
  }

  /// Which parts are glass and which panel, as the user said, part by part.
  /// Nothing but what fills each part changes.
  void assignParts(Map<String, Finish> finishes) {
    _remember();
    state = state.copyWith(
      design: Infill.fill(state.design, finishes).copyWith(partsAsked: true),
    );
  }

  /// The parts question put away: the parts stay as they are, and the
  /// **Material** tool is where they are said later.
  void partsLater() => state = state.copyWith(
    design: state.design.copyWith(partsAsked: true),
  );

  /// **Draw divider**, where a design said to be both has only one part:
  /// back to the drawing with a straight line in hand. Nothing is divided
  /// for the user. Once they have drawn and read it, the parts are asked.
  void drawDivider() => state = state.copyWith(
    view: WorkspaceView.draw,
    tool: Tool.line,
    clearSelection: true,
    settledQuestions: {
      ...state.settledQuestions,
      WorkspaceState.onePartQuestionId,
    },
  );

  void dismissQuestion(String questionId) => state = state.copyWith(
    questions: [
      for (final q in state.questions)
        if (q.id != questionId) q,
    ],
    settledQuestions: {...state.settledQuestions, questionId},
  );

  // -------------------------------------------------------------- editing

  void select(String? elementId) => state = elementId == null
      ? state.copyWith(clearSelection: true)
      : state.copyWith(selectedId: elementId);

  void selectAt(Vec2 point, {required double slopMm}) {
    final hit = DesignEdits.hitTest(state.design, point, slopMm: slopMm);
    select(hit?.id);
  }

  /// [after] — the design an edit on the technical drawing made from the
  /// one in hand — with the ink it was read from moved the same way, so the
  /// next **Read** builds the edit rather than the drawing as it was before
  /// it (`InkFollows`). Every edit that moves the frame, a bar, a drawn
  /// figure or an arrow comes through here; a size typed in the form moves
  /// its ink by `Measurements.stretch`, by the same rule.
  Design _inked(Design after) => InkFollows.edit(state.design, after);

  void dragSelected(Vec2 by) {
    final id = state.selectedId;
    if (id == null) return;
    _remember(coalesce: 'drag-$id');
    state = state.copyWith(
      design: _inked(DesignEdits.dragElement(state.design, id, by)),
    );
  }

  /// Moves a bar so that its middle lands on [to].
  void moveDividerTo(String dividerId, Vec2 to) {
    for (final divider in state.design.dividers) {
      if (divider.id != dividerId) continue;
      _remember(coalesce: 'grip-$dividerId');
      state = state.copyWith(
        design: _inked(
          DesignEdits.moveDivider(
            state.design,
            dividerId,
            to - divider.segment.midpoint,
          ),
        ),
      );
      return;
    }
  }

  void moveDividerEnd(
    String dividerId, {
    required bool startEnd,
    required Vec2 to,
  }) {
    _remember(coalesce: 'grip-end-$dividerId-$startEnd');
    state = state.copyWith(
      design: _inked(
        DesignEdits.moveDividerEnd(
          state.design,
          dividerId,
          startEnd: startEnd,
          to: to,
        ),
      ),
    );
  }

  /// Moves one side of the frame, leaving everything inside it where it is.
  void moveFrameEdge(FrameEdge edge, double toMm) {
    _remember(coalesce: 'frame-edge-$edge');
    state = state.copyWith(
      design: _inked(DesignEdits.moveFrameEdge(state.design, edge, toMm)),
    );
  }

  /// Moves one side of the frame square to itself, by a distance.
  void moveFrameMember(int index, double byMm) {
    _remember(coalesce: 'frame-member-$index');
    state = state.copyWith(
      design: _inked(DesignEdits.moveFrameMember(state.design, index, byMm)),
    );
  }

  /// Moves a bar square to itself, so its centre line lands on [to].
  void moveDividerAcross(String dividerId, Vec2 to) {
    _remember(coalesce: 'boundary-$dividerId');
    state = state.copyWith(
      design: _inked(DesignEdits.moveDividerAcross(state.design, dividerId, to)),
    );
  }

  /// Drags any element by a distance, without needing it selected first.
  void dragElement(String elementId, Vec2 by) {
    _remember(coalesce: 'drag-$elementId');
    state = state.copyWith(
      design: _inked(DesignEdits.dragElement(state.design, elementId, by)),
    );
  }

  void moveDimensionEnd(
    String dimensionId, {
    required Vec2 to,
    required bool startEnd,
  }) {
    _remember(coalesce: 'dim-end-$dimensionId-$startEnd');
    state = state.copyWith(
      design: _inked(
        DesignEdits.moveDimensionEnd(
          state.design,
          dimensionId,
          to,
          startEnd: startEnd,
        ),
      ),
    );
  }

  void setDimensionOffset(String dimensionId, Vec2 to) {
    _remember(coalesce: 'dim-offset-$dimensionId');
    state = state.copyWith(
      design: DesignEdits.setDimensionOffset(state.design, dimensionId, to),
    );
  }

  void moveArrowEnd(
    String arrowId, {
    required Vec2 to,
    required bool startEnd,
  }) {
    for (final arrow in state.design.arrows) {
      if (arrow.id != arrowId) continue;
      _remember(coalesce: 'arrow-end-$arrowId-$startEnd');
      state = state.copyWith(
        design: _inked(
          state.design.withElement(
            startEnd ? arrow.copyWith(from: to) : arrow.copyWith(to: to),
          ),
        ),
      );
      return;
    }
  }

  void deleteSelected() {
    final id = state.selectedId;
    if (id == null) return;
    _remember();
    state = state.copyWith(
      design: DesignEdits.delete(state.design, id),
      clearSelection: true,
    );
  }

  void setFinish(String elementId, Finish finish) {
    final element = state.design.elementById(elementId);
    if (element == null) return;
    _remember(coalesce: 'finish-$elementId');
    final updated = switch (element) {
      FrameElement() => element.copyWith(finish: finish),
      DividerElement() => element.copyWith(finish: finish),
      SectionElement() => element.copyWith(finish: finish),
      HardwareElement() => element.copyWith(finish: finish),
      _ => null,
    };
    if (updated == null) return;
    final design = state.design.withElement(updated);
    // The frame's finish is the design's profile: setting it is choosing it
    // (`ProfileSelection`). A finish set here is not a catalog colour
    // chosen, so the colour is priced by its value, as painted.
    state = state.copyWith(
      design: element is FrameElement
          ? design.copyWith(profileChosen: true, clearProfileColour: true)
          : design,
    );
  }

  /// Chooses the design's profile — its material and colour — for its
  /// price and for every view, by `ProfileSelection.choose`.
  /// [colourId] is the catalog colour it was chosen as, where it was.
  void chooseProfile({
    required MaterialKind material,
    required int colour,
    String? colourId,
  }) {
    if (state.design.frame == null) return;
    _remember();
    state = state.copyWith(
      design: ProfileSelection.choose(
        state.design,
        material: material,
        colour: colour,
        colourId: colourId,
      ),
    );
  }

  /// Puts the sizes the user gave into the design — millimetres, by
  /// `Measure.key` — and says which could not be made true, and why.
  ///
  /// Every size typed anywhere comes through here or through [_setSize],
  /// so a size moves the ink with the line it measures and outlasts the
  /// next reading of the sheet, and the overall width and height are two
  /// separate figures: giving one never changes the other.
  Map<String, String> measure(Map<String, double> values) =>
      measured(values).problems;

  /// [measure], with the nearest size that fits for each one that does not.
  MeasureOutcome measured(Map<String, double> values) {
    if (values.isEmpty) return MeasureOutcome(state.design, const {});
    final outcome = Measurements.apply(state.design, values, ref.words);
    _remember();
    state = state.copyWith(design: outcome.design);
    return outcome;
  }

  /// What the user marked on a photograph of the place, put into the design
  /// as one step to undo.
  ///
  /// [place] drawn on an empty sheet, as the lines and the mark they would
  /// draw there, and read as any drawing is; then the sizes they gave, as
  /// any size is given. Where they marked what is inside it — its lines, the
  /// part that opens, what fills each part — the design is drawn as that
  /// (`SitePlan.into`). A design with a drawing is only given the sizes,
  /// unless the user said to draw it again: [redraw]. What could not be made
  /// true is said, or null.
  String? usePlace(
    SitePlace? place, {
    double? widthMm,
    double? heightMm,
    bool redraw = false,
  }) {
    if (!mayEdit) return null;
    final before = _undo.length;
    if (place != null &&
        (redraw || place.plan != null && SiteToDesign.canDraw(state.design))) {
      _remember();
      final design = SitePlan.into(
        state.design,
        SitePlan.of(place, state.design),
      );
      state = state.copyWith(
        design: design,
        questions: const [],
        needsReading: false,
        clearSelection: true,
        // Straightened on the photograph, where the user saw it happen.
        correctedStrokes: {
          ...state.correctedStrokes,
          for (final stroke in design.sketch.strokes) stroke.id,
        },
        view: WorkspaceView.plan,
      );
    } else if (place != null && SiteToDesign.canDraw(state.design)) {
      final strokes = SiteToDesign.strokes(
        place,
        widthMm: widthMm,
        heightMm: heightMm,
      );
      for (final (i, points) in strokes.indexed) {
        addStroke([
          for (final p in points) StrokeSample(p),
        ], tool: i == 0 ? Tool.rectangle : Tool.pen);
      }
      readDrawing();
    }
    final problems = state.design.frame == null
        ? const <String, String>{}
        : measure({
            Measurements.widthKey: ?widthMm,
            Measurements.heightKey: ?heightMm,
          });
    if (_undo.length > before + 1) {
      _undo.removeRange(before + 1, _undo.length);
    }
    return problems.values.firstOrNull;
  }

  void _setSize(String sectionId, MeasureAxis axis, double valueMm) {
    final outcome = Measurements.setSize(
      state.design,
      sectionId,
      axis,
      valueMm,
      ref.words,
    );
    if (identical(outcome.design, state.design)) return;
    _remember();
    state = state.copyWith(design: outcome.design);
  }

  void setSectionWidth(String sectionId, double widthMm) =>
      _setSize(sectionId, MeasureAxis.across, widthMm);

  void setSectionHeight(String sectionId, double heightMm) =>
      _setSize(sectionId, MeasureAxis.down, heightMm);

  void resizeFrame({double? widthMm, double? heightMm}) => measure({
        Measurements.widthKey: ?widthMm,
        Measurements.heightKey: ?heightMm,
      });

  void setProfile(double profileMm) {
    if (state.design.frame == null || profileMm <= 0) return;
    measure({Measurements.profileKey: profileMm});
  }

  /// Makes a bar a given length, about its own middle.
  void setDividerLength(String dividerId, double lengthMm) {
    final design = DesignEdits.setDividerLength(
      state.design,
      dividerId,
      lengthMm,
    );
    if (identical(design, state.design)) return;
    _remember(coalesce: 'length-$dividerId');
    state = state.copyWith(design: _inked(design));
  }

  /// Turns a bar to a given heading, about its own middle.
  void setDividerAngle(String dividerId, double degrees) {
    final design = DesignEdits.setDividerAngle(
      state.design,
      dividerId,
      degrees,
    );
    if (identical(design, state.design)) return;
    _remember(coalesce: 'angle-$dividerId');
    state = state.copyWith(design: _inked(design));
  }

  void setBarWidth(String dividerId, double widthMm) {
    for (final divider in state.design.dividers) {
      if (divider.id != dividerId) continue;
      _remember(coalesce: 'bar-$dividerId');
      state = state.copyWith(
        design: SectionBuilder.rebuild(
          state.design.withElement(divider.copyWith(widthMm: widthMm)),
        ),
      );
      return;
    }
  }

  void setDepth(double depthMm) {
    if (depthMm <= 0) return;
    _remember(coalesce: 'depth');
    state = state.copyWith(design: state.design.copyWith(depthMm: depthMm));
  }

  /// Sets by hand what a section does.
  ///
  /// Where the section was opened by a `<` or `>`, turning it back to fixed
  /// is the user overruling their own mark. The mark is remembered as not
  /// being one, or reading the drawing again would put the opening straight
  /// back and their decision would not stick.
  void setOpening(
    String sectionId,
    OpeningMechanism mechanism, {
    OpeningDirection direction = OpeningDirection.inward,
  }) {
    _remember();
    final existing = state.design.openingOf(sectionId);
    final markStroke = existing?.fromStrokeId;

    var next = state.copyWith(
      design: DesignEdits.setOpening(
        state.design,
        sectionId,
        openingId: _newId('opening'),
        mechanism: mechanism,
        direction: direction,
        markAt: mechanism == OpeningMechanism.fixed ? null : existing?.markAt,
        markGlyph: mechanism == OpeningMechanism.fixed
            ? null
            : existing?.markGlyph,
        fromStrokeId: mechanism == OpeningMechanism.fixed ? null : markStroke,
      ),
    );
    if (mechanism == OpeningMechanism.fixed && markStroke != null) {
      next = next.copyWith(notSymbols: {...state.notSymbols, markStroke});
    }
    state = next;
  }

  /// Puts a bar inside a section, or back among the main divisions.
  void setDividerParent(String dividerId, String? sectionId) {
    _remember();
    state = state.copyWith(
      design: DesignEdits.setDividerParent(state.design, dividerId, sectionId),
    );
  }

  /// Changes what a selected opening does.
  void setOpeningMechanism(String openingId, OpeningMechanism mechanism) {
    _remember();
    state = state.copyWith(
      design: DesignEdits.setOpeningMechanism(
        state.design,
        openingId,
        mechanism,
      ),
      clearSelection: mechanism == OpeningMechanism.fixed,
    );
  }

  void setOpeningSwing(String openingId, OpeningDirection direction) {
    _remember();
    state = state.copyWith(
      design: DesignEdits.setOpeningSwing(state.design, openingId, direction),
    );
  }

  /// Draws a line inside a section, as that section's own.
  ///
  /// This is what the line tools inside an opening do. The bar belongs to
  /// the opening from the moment it is made, so drawing in an opening
  /// divides the opening rather than ending it, and the new bar is selected
  /// so it can be moved or given a size straight away.
  void addLineInside(String sectionId, Vec2 at, {required bool horizontal}) {
    final id = _newId('divider');
    _remember();
    final design = DesignEdits.addLineInside(
      state.design,
      sectionId,
      id: id,
      at: at,
      horizontal: horizontal,
    );
    if (identical(design, state.design)) return;
    state = state.copyWith(design: design, selectedId: id);
  }

  /// Draws a shape inside a section, as that section's own.
  ///
  /// A straight line at an angle, a rectangle or a polyline, all the same
  /// operation: the bars that enclose what the user drew, every one of them
  /// the section's from the moment it exists. Nothing is asked afterwards —
  /// the opening they are drawing in is what says where the geometry goes.
  void addShapeInside(
    String sectionId,
    List<Vec2> corners, {
    bool closed = false,
  }) {
    if (corners.length < 2) return;
    final prefix = _newId('shape');
    _remember();
    final design = DesignEdits.addShapeInside(
      state.design,
      sectionId,
      idPrefix: prefix,
      corners: corners,
      closed: closed,
    );
    if (identical(design, state.design)) return;
    final made = [
      for (final bar in design.dividers)
        if (bar.id.startsWith('\$prefix-')) bar.id,
    ];
    state = state.copyWith(
      design: design,
      selectedId: made.isEmpty ? state.selectedId : made.first,
    );
  }

  /// Moves a bar inside an opening to a place measured from the opening's
  /// own corner, rather than from the sheet's.
  void moveDividerWithin(String dividerId, double alongMm) {
    _remember(coalesce: 'within-$dividerId');
    state = state.copyWith(
      design: _inked(
        DesignEdits.moveDividerWithin(state.design, dividerId, alongMm),
      ),
    );
  }

  /// Changes an opening's ironmongery: how many hinges, where they sit, and
  /// where the handle is. Only what is named changes.
  void setOpeningHardware(
    String openingId, {
    int? hingeCount,
    double? hingeFromStartMm,
    double? hingeFromEndMm,
    double? handleAlongMm,
  }) {
    _remember();
    state = state.copyWith(
      design: DesignEdits.setOpeningHardware(
        state.design,
        openingId,
        hingeCount: hingeCount,
        hingeFromStartMm: hingeFromStartMm,
        hingeFromEndMm: hingeFromEndMm,
        handleAlongMm: handleAlongMm,
      ),
    );
  }

  /// Puts the opening on a different section.
  void moveOpeningToSection(String openingId, String sectionId) {
    _remember();
    state = state.copyWith(
      design: DesignEdits.moveOpeningToSection(
        state.design,
        openingId,
        sectionId,
      ),
    );
  }

  void addHardware(HardwareKind kind, Vec2 at) {
    _remember();
    state = state.copyWith(
      design: state.design.copyWith(
        hardware: [
          ...state.design.hardware,
          HardwareElement(id: _newId('hw'), kind: kind, at: at),
        ],
      ),
    );
  }

  void setDimensionValue(String dimensionId, double valueMm) {
    for (final dimension in state.design.dimensions) {
      if (dimension.id != dimensionId) continue;
      _remember();
      state = state.copyWith(
        // The figure scales the design, and where it measures the whole
        // frame it is that size given.
        design: Measurements.withStatedOverall(
          DesignScale.toDimension(state.design, dimension, valueMm),
        ),
      );
      return;
    }
  }

  /// Puts the whole design into real millimetres from one overall width.
  /// The overall width, and only the width. It used to scale the whole
  /// design in proportion, so typing the height afterwards changed the
  /// width the user had just typed — two answers that could never both be
  /// true.
  void setRealWidth(double widthMm) {
    if (widthMm <= 0) return;
    measure({Measurements.widthKey: widthMm});
  }

  /// The overall height, and only the height.
  void setRealHeight(double heightMm) {
    if (heightMm <= 0) return;
    measure({Measurements.heightKey: heightMm});
  }

  /// The design in hand called [name], trimmed — its metadata and nothing
  /// else. An empty name is not a name, and is refused.
  void rename(String name) {
    final called = name.trim();
    if (called.isEmpty || called == state.design.name) return;
    state = state.copyWith(design: state.design.copyWith(name: called));
  }

  /// The design's pricing choices — installation, a discount — set to
  /// [choices]. Nothing else about the design changes; its price follows.
  void setPricing(PricingChoices choices) {
    if (choices == state.design.pricing) return;
    _remember();
    _pricingOnly = true;
    try {
      state = state.copyWith(design: state.design.copyWith(pricing: choices));
    } finally {
      _pricingOnly = false;
    }
  }

  /// Keeps the design, sketch and all.
  ///
  /// A design kept for the first time is given its customer by the store;
  /// the design being edited takes that on as it is, without an entry in
  /// the history and without counting as an edit, so the next keep names
  /// the same customer rather than asking again.
  Future<void> save() async {
    // Kept exactly as it was saved, and so never written again here.
    if (state.design.isUnsupported) return;
    // A worker's proposal is sent as a request, never kept as the design.
    if (ref.read(proposalProvider) != null) return;
    final kept = await ref
        .read(designStoreProvider)
        .save(state.design, by: await ref.actorNow());
    final now = state.design;
    if (now.id == kept.id && now.customerId == null) {
      state = state.copyWith(
        design: now.copyWith(
          customerId: kept.customerId,
          updatedAt: now.updatedAt,
        ),
      );
    }
    ref.read(designsRevisionProvider.notifier).changed();
  }

  /// Keeps the design without being asked, so the list of designs has it as
  /// it was last edited, at the top. Where there is nowhere to keep it, the
  /// design goes on being edited exactly as before: keeping is never a
  /// reason for the work in front of the user to stop.
  Future<void> keep() async {
    try {
      await save();
    } on Object {
      return;
    }
  }

  /// Whether the design in hand holds a change not kept yet. The workspace
  /// screen says so, which keeps it a moment after the user stops.
  bool unkept = false;

  /// Keeps the design now where it holds a change not kept — before what
  /// another device changed is brought down, so the two are put together
  /// rather than one landing on the other.
  Future<void> keepIfUnkept() async {
    if (unkept) await keep();
  }

  /// The design in hand as it is now kept, where it is one of [replaced] —
  /// changed on another device and brought down from the backend. How it is
  /// being looked at stays; what could be undone was done to the design as it
  /// was, and goes with it.
  Future<void> renew(Set<String> replaced) async {
    final id = state.design.id;
    if (!replaced.contains(id) || unkept) return;
    final Design? now;
    try {
      now = await ref.read(designStoreProvider).load(id);
    } on Object {
      return;
    }
    if (now == null || state.design.id != id || unkept) return;
    _undo.clear();
    _redo.clear();
    state = state.copyWith(design: now, clearSelection: true);
  }

  /// Set while [complete] is under way, so a second press is not a second
  /// completion.
  bool _completing = false;
  bool get completing => _completing;

  /// **Complete!**: the design checked, completed and saved — or why not.
  ///
  /// 1. A drawing with lines not yet read is read first, so what is
  ///    completed is the drawing on the screen and never an older reading.
  /// 2. It is checked by the one answer every card and price button reads
  ///    (`PriceReadiness`): anything still to say is said, and it is not
  ///    completed.
  /// 3. It is marked completed (`DesignCompletion.complete`) and saved
  ///    through the store, which asks who is at the device. Only a save that
  ///    succeeded is a completion: where it fails the design in hand goes
  ///    back to what it was, nothing is said to have been saved, and the
  ///    work goes on being there to save.
  ///
  /// It makes no quotation and records no payment, and while it runs a
  /// second press is turned away rather than completing twice.
  Future<Completion> complete() async {
    if (_completing) return const Completion(CompletionResult.busy);
    _completing = true;
    try {
      if (state.design.isUnsupported) {
        return Completion(
          CompletionResult.failed,
          message: ref.l10n.completeUnsupported,
        );
      }
      if (ref.read(proposalProvider) != null) {
        return Completion(
          CompletionResult.failed,
          message: ref.l10n.completeNoPermission,
        );
      }
      if (state.needsReading) readDrawing();
      final before = state.design;
      final ready = PriceReadiness.of(before);
      if (!ready.isPriceCalculable) {
        return Completion(
          CompletionResult.incomplete,
          message: ref.l10n.completeIncomplete,
          missing: [for (final r in ready.missing) r.messageIn(ref.words)],
        );
      }
      final by = await ref.actorNow();
      if (!by.can(Capability.designsEdit)) {
        return Completion(
          CompletionResult.failed,
          message: ref.l10n.completeNoPermission,
        );
      }
      final done = DesignCompletion.complete(before);
      state = state.copyWith(design: done);
      try {
        await save();
      } on Object catch (e) {
        // Nothing was kept: the design in hand is what it was, and the
        // completion is not claimed. What went wrong is for the log; the
        // user is told plainly, in their own language.
        if (identical(state.design, done)) {
          state = state.copyWith(design: before);
        }
        debugPrint('ProFrame: completing ${before.id} failed: $e');
        return Completion(
          CompletionResult.failed,
          message: e is AccessDenied
              ? e.messageIn(ref.words)
              : ref.l10n.completeSaveFailed,
        );
      }
      return Completion(CompletionResult.completed, design: state.design);
    } finally {
      _completing = false;
    }
  }
}

/// How **Complete!** went.
enum CompletionResult {
  /// Completed and saved.
  completed,

  /// Something is still to be done; nothing was saved by it.
  incomplete,

  /// It could not be completed or saved; the work is as it was.
  failed,

  /// A completion was already under way.
  busy,
}

/// What came of pressing **Complete!**, and what to say about it.
class Completion {
  final CompletionResult result;
  final String? message;

  /// What is still to be done, each said.
  final List<String> missing;

  /// The design as completed and saved.
  final Design? design;

  const Completion(
    this.result, {
    this.message,
    this.missing = const [],
    this.design,
  });
}

/// The workshop's customers, and the one store of them every screen reads.
///
/// It reads as whoever is at the device (`actorNow`), so seeing customers
/// needs `customers.view` in the store itself, not only on the screen.
final customerStoreProvider = Provider<CustomerStore>(
  (ref) => CustomerStore(readsAs: ref.actorNow),
);

/// The kept designs, each belonging to one of [customerStoreProvider]'s
/// customers.
///
/// It reads as whoever is at the device, so seeing designs needs
/// `designs.view` in the store itself.
final designStoreProvider = Provider<DesignStore>(
  (ref) => DesignStore(
    customers: ref.read(customerStoreProvider),
    readsAs: ref.actorNow,
  ),
);

/// Counts every change to the kept customers — one made, one changed — so
/// the list of them knows to read its page again. A change to the designs
/// is listened to as well, because keeping a design can bring a customer
/// with it and changes how many designs a customer has.
final customersRevisionProvider = NotifierProvider<DesignsRevision, int>(
  DesignsRevision.new,
);

/// The name customer [id] is kept under now, or null where there is none —
/// read again whenever a customer is made or changed.
final customerNameProvider = FutureProvider.autoDispose
    .family<String?, String>((ref, id) async {
      ref.watch(customersRevisionProvider);
      return (await ref.read(customerStoreProvider).load(id))?.name;
    });

/// Counts every change to the kept designs, so the list of them knows to
/// read its page again. The list itself is never held here: it is paged
/// out of the store as it is looked at.
final designsRevisionProvider = NotifierProvider<DesignsRevision, int>(
  DesignsRevision.new,
);

class DesignsRevision extends Notifier<int> {
  @override
  int build() => 0;

  /// A design has been kept or changed.
  void changed() => state++;
}

final workspaceProvider = NotifierProvider<WorkspaceController, WorkspaceState>(
  WorkspaceController.new,
);
