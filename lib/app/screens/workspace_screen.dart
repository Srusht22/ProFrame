import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/dimensions/measurements.dart';
import '../../domain/model/design.dart';
import '../../domain/model/elements.dart';
import '../../domain/pricing/pricing_access.dart';
import '../../domain/text/names.dart';
import '../canvas/cad_view.dart';
import '../canvas/drawing_surface.dart';
import '../inspector/component_tree.dart';
import '../inspector/construction_alert.dart';
import '../inspector/edit_menu.dart';
import '../inspector/geometry_check_panel.dart';
import '../inspector/inspector_panel.dart';
import '../inspector/material_form.dart';
import '../inspector/measure_form.dart';
import '../inspector/opening_kind_alert.dart';
import '../inspector/outline_gap_alert.dart';
import '../inspector/price_panel.dart';
import '../inspector/proposal_bar.dart';
import '../inspector/questions_panel.dart';
import '../inspector/unsupported_category_note.dart';
import '../inspector/view_only_note.dart';
import '../l10n/l10n.dart';
import '../l10n/name_text.dart';
import '../site/site_photo_screen.dart';
import '../state/access.dart';
import '../state/cloud.dart';
import '../state/everything_shown.dart';
import '../state/tools.dart';
import '../state/workspace.dart';
import '../theme/app_theme.dart';
import '../viewer/model_view.dart';
import 'app_menu.dart';
import 'complete_bar.dart';
import 'customer_designs_menu.dart';
import 'design_actions.dart';
import 'normalized_note.dart';
import 'tool_bar.dart';
import 'workspace_bars.dart';

/// How much room the workspace has, and so how it is laid out.
///
/// The drawing always gets the room. What moves is everything around it:
///
/// The tools are the navigation bar along the bottom and the views the one
/// across the top, on every screen. What changes with the room is where
/// what is picked goes:
///
/// | | What is picked, and the parts |
/// | --- | --- |
/// | [phone] | a drawer, from icons beside the views |
/// | [tablet] | a drawer, from the same buttons |
/// | [desktop] | panels beside the drawing |
enum WorkspaceLayout {
  phone,
  tablet,
  desktop;

  /// The layout for a workspace [width] wide.
  static WorkspaceLayout of(double width) => width < 600
      ? phone
      : width < 900
      ? tablet
      : desktop;
}

/// Where the work happens: the views across the top, the tools along the
/// bottom, the drawing between them, and what is selected on the right —
/// or, where the screen is narrower, in a drawer.
///
/// The canvas gets the room. Everything else is as narrow as it can be and
/// still be usable with a finger.
class WorkspaceScreen extends ConsumerStatefulWidget {
  const WorkspaceScreen({super.key});

  /// How long the design has to stand still before it is kept without
  /// being asked: long enough that a drag is kept once, not a hundred times.
  /// Leaving the design keeps it at once, whatever is still waiting.
  static const keepAfter = Duration(milliseconds: 1200);

  @override
  ConsumerState<WorkspaceScreen> createState() => _WorkspaceScreenState();
}

class _WorkspaceScreenState extends ConsumerState<WorkspaceScreen> {
  final _scaffold = GlobalKey<ScaffoldState>();
  Set<String> _highlighted = const {};
  bool _showTree = false;

  late final WorkspaceController _controller;
  Timer? _keeping;

  /// Kept on the controller, which others ask before the design is changed
  /// under it (`WorkspaceController.keepIfUnkept`).
  bool get _unkept => _controller.unkept;
  set _unkept(bool value) => _controller.unkept = value;

  /// Every size the form has already been opened for, so it comes back
  /// only for a size that is new — a line drawn and read — and never
  /// because one of the old ones was just given somewhere else, such as a
  /// figure typed on the drawing. And whether it is open now.
  final _askedAbout = <String>{};
  bool _asking = false;

  @override
  void initState() {
    super.initState();
    _controller = ref.read(workspaceProvider.notifier);
    // A design opened with sizes still to give is asked for them, as one
    // just read is.
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _sizesOutstanding(ref.read(workspaceProvider).sizesToAsk),
    );
  }

  /// Asks for the sizes once a reading has made something to measure and
  /// nothing else is waiting on the user.
  void _sizesOutstanding(String keys) {
    if (keys.isEmpty || _asking || _leaving || !mounted) return;
    final outstanding = keys.split(',');
    if (outstanding.every(_askedAbout.contains)) return;
    _askedAbout.addAll(outstanding);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted || _asking || _leaving) return;
      _asking = true;
      await MeasureForm.show(context);
      _asking = false;
    });
  }

  /// The design has changed: keep it once it has stood still for
  /// [WorkspaceScreen.keepAfter], so the list of designs has it as last edited, at the top.
  void _changed() {
    if (_leaving) return;
    _unkept = true;
    _keeping?.cancel();
    _keeping = Timer(WorkspaceScreen.keepAfter, _keep);
  }

  Future<void> _keep() async {
    _keeping?.cancel();
    _keeping = null;
    if (!_unkept) return;
    _unkept = false;
    await _controller.keep();
  }

  @override
  void dispose() {
    // Leaving the design keeps whatever has not been kept yet, so going back
    // to the list of designs finds it as it was left.
    unawaited(_keep());
    super.dispose();
  }

  /// Set once this design is being left for another: what is in hand from
  /// then on is the other's, and neither keeping it nor asking for its sizes
  /// is this screen's to do.
  bool _leaving = false;

  /// The customer's other designs, and where the user goes from there. The
  /// design in hand is kept before it is left, exactly as leaving it any
  /// other way keeps it.
  Future<void> _showDesigns(Design design) async {
    final owner = design.customerId;
    if (owner == null) return;
    final chosen = await CustomerDesignsMenu.show(
      context,
      customerId: owner,
      openId: design.id,
      customer: design.customer,
    );
    if (chosen == null || !mounted) return;
    switch (chosen) {
      case OpenDesignChoice(design: final next):
        if (next.id == design.id) return;
        await _keep();
        if (!mounted) return;
        await openKeptDesign(
          context,
          ref,
          next,
          leaving: () => _leaving = true,
        );
      case GoChoice(place: MenuPlace.customer):
        goToCustomer(context, owner);
      case GoChoice(place: MenuPlace.everyone):
        goToCustomer(context, null);
      case GoChoice(place: MenuPlace.newDesign):
        beginAnotherFor(context, design);
      case GoChoice(place: MenuPlace.priceRules):
        await AppMenu.go(context, AppPlace.priceRules);
      case GoChoice(place: MenuPlace.factoryPrices):
        await AppMenu.go(context, AppPlace.factoryPrices);
    }
  }

  /// Glass or panel, with the part picked first.
  void _showMaterial(BuildContext context, WorkspaceState state) =>
      MaterialForm.show(
        context,
        focusId: MaterialForm.partFor(state.design, state.selectedId),
      );

  /// Opens the drawer on what is picked, or on the list of parts.
  void _openDrawer({required bool parts}) {
    setState(() => _showTree = parts);
    _scaffold.currentState?.openEndDrawer();
  }

  @override
  Widget build(BuildContext context) {
    // Only an edit to the design counts: picking a part, changing the view
    // or opening a leaf in the model changes nothing that is kept.
    ref.listen(workspaceProvider.select((s) => s.design), (before, after) {
      if (!identical(before, after)) _changed();
    });
    ref.listen(
      workspaceProvider.select((s) => s.sizesToAsk),
      (_, keys) => _sizesOutstanding(keys),
    );
    final state = ref.watchWork();
    final controller = ref.read(workspaceProvider.notifier);
    // Decided by the room the screen is actually given, not by the device:
    // a phone-sized browser window on a laptop is laid out as a phone.
    return LayoutBuilder(
      builder: (context, room) => _build(context, state, controller, room),
    );
  }

  Widget _build(
    BuildContext context,
    WorkspaceState state,
    WorkspaceController controller,
    BoxConstraints room,
  ) {
    final width = room.maxWidth;
    final layout = WorkspaceLayout.of(width);
    final phone = layout == WorkspaceLayout.phone;
    // Simple unless the user asked for everything: see `EverythingShown`.
    final everything = ref.watch(everythingShownProvider);
    // A worker with an assigned design open: looking at it, or proposing a
    // change — never pricing, saving or completing it.
    final proposing = ref.watch(proposalProvider) != null;

    final wide = layout == WorkspaceLayout.desktop;
    // What works on the design: what it is made to measure and of, and then
    // taking a step back and the rest.
    final working = <Widget>[
      if (state.design.frame != null)
        BarArrival(
          order: 1,
          child: Badge(
            // A dot while sizes are still to give.
            isLabelVisible: !Measurements.complete(state.design),
            smallSize: 8,
            backgroundColor: AppTheme.accent,
            // Inward, over the ruler, in either direction: `Badge` does
            // not turn its offset round for a right-to-left screen, and
            // the dot read as the next icon's.
            offset: Offset(
              Directionality.of(context) == TextDirection.rtl ? 9 : -9,
              9,
            ),
            child: BarIcon(
              tooltip: context.l10n.wsSizes,
              icon: Icons.straighten,
              onPressed: () => MeasureForm.show(context),
            ),
          ),
        ),
      // Glass or panel, for any part, and the panel of what is picked:
      // one **Edit** button, whose sheet says each in words — two icons
      // side by side were more than a person could tell apart. In every
      // kind of design, and never under More: it is how a window or a
      // sliding set is given its glass and its panels. Beside a panel
      // that is always shown there is nothing to choose between, and it
      // is the Material tool itself.
      if (layout == WorkspaceLayout.desktop && state.design.frame != null)
        BarArrival(
          order: 1,
          child: BarIcon(
            tooltip: context.l10n.wsMaterial,
            icon: Icons.format_paint_outlined,
            onPressed: () => _showMaterial(context, state),
          ),
        )
      else if (layout != WorkspaceLayout.desktop)
        BarArrival(
          order: 1,
          child: BarIcon(
            key: EditMenu.buttonKey,
            tooltip: context.l10n.wsEdit,
            icon: Icons.edit_outlined,
            onPressed: () => EditMenu.show(
              context,
              picked: state.selected == null
                  ? null
                  : _pickedName(context, state),
              onMaterial: state.design.frame == null
                  ? null
                  : () => _showMaterial(context, state),
              onDetails: () => _openDrawer(parts: false),
            ),
          ),
        ),
      // The place the design is for: photographed, marked and measured, and
      // the design seen standing in it. On this device, so it is not a
      // worker's, who is shown a design from the factory's.
      if (!proposing && ref.offers(Capability.designsView))
        BarArrival(
          order: 1,
          child: BarIcon(
            key: SitePhotoScreen.buttonKey,
            tooltip: context.l10n.phTitle,
            icon: Icons.photo_camera_outlined,
            onPressed: () => SitePhotoScreen.open(context),
          ),
        ),
    ];
    final stepping = <Widget>[
      BarArrival(
        order: 1,
        child: BarIcon(
          tooltip: context.l10n.wsUndo,
          icon: Icons.undo,
          onPressed: controller.canUndo ? controller.undo : null,
        ),
      ),
      if (everything)
        BarArrival(
          order: 2,
          child: BarIcon(
            tooltip: context.l10n.wsRedo,
            icon: Icons.redo,
            onPressed: controller.canRedo ? controller.redo : null,
          ),
        ),
      if (everything)
        BarArrival(
          order: 4,
          child: BarIcon(
            tooltip: state.showSketch
                ? context.l10n.wsHideDrawing
                : context.l10n.wsShowDrawing,
            icon: state.showSketch ? Icons.gesture : Icons.gesture_outlined,
            dim: !state.showSketch,
            onPressed: controller.toggleSketch,
          ),
        ),
      // On a phone these two are here, so the views under this line
      // have its whole width; wider, they are beside the views.
      if (everything && phone && state.design.frame != null)
        BarArrival(
          order: 4,
          child: BarIcon(
            tooltip: context.l10n.wsReadAgain,
            icon: Icons.auto_fix_high_outlined,
            onPressed: controller.readDrawing,
          ),
        ),
      if (everything && phone)
        BarArrival(
          order: 4,
          child: BarIcon(
            tooltip: context.l10n.wsParts,
            icon: Icons.list_alt_outlined,
            onPressed: () => _openDrawer(parts: true),
          ),
        ),
    ];

    return Scaffold(
      key: _scaffold,
      // Two lines, one above the other. **The top one is the way about**:
      // the customer's other designs, back, whose design this is, its price
      // and Save. Under it are the tools that work on the design, its
      // measurements first: in one line on a phone the name had no room left
      // at all. A laptop has the room, and keeps its height for the drawing.
      // How they arrive and move is `BarMotion`'s, in one place.
      appBar: AppBar(
        automaticallyImplyLeading: false,
        titleSpacing: phone ? 6 : 12,
        title: Row(
          children: [
            // A design of a customer's, and somebody who may see their
            // designs: the others are one tap away. A worker has only what
            // was given them, on their own page.
            if (!proposing &&
                state.design.customerId != null &&
                ref.offers(Capability.designsView)) ...[
              BarArrival(
                order: 0,
                child: CustomerDesignsButton(
                  onPressed: () => _showDesigns(state.design),
                ),
              ),
              SizedBox(width: phone ? 0 : 6),
            ] else if (!proposing && AppMenu.isFor(ref)) ...[
              // Nobody's design, or somebody who may not see the others:
              // the application's own menu, in the same place.
              BarArrival(
                order: 0,
                child: AppMenuButton(
                  mayLeave: () async {
                    await _keep();
                    return true;
                  },
                ),
              ),
              SizedBox(width: phone ? 0 : 6),
            ],
            if (ModalRoute.of(context)?.canPop ?? false)
              const BarArrival(order: 0, child: BackButton()),
            SizedBox(width: phone ? 2 : 6),
            Expanded(
              child: BarArrival(
                order: 0,
                from: const Offset(-14, 0),
                child: _DesignTitle(design: state.design),
              ),
            ),
          ],
        ),
        actions: [
          if (wide) ...[...working, ...stepping],
          // The price, beside Save: there in every design, and enabled only
          // while the design can be priced.
          if (!proposing)
            BarArrival(
              order: 3,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: WorkspacePriceButton(
                  compact: phone,
                  colour: AppTheme.accent,
                ),
              ),
            ),
          if (!proposing)
            BarArrival(
              order: 3,
              child: SaveIcon(
                onSave: () async {
                  await controller.save();
                  if (!context.mounted) return;
                  ScaffoldMessenger.of(
                    context,
                  ).showSnackBar(SnackBar(content: Text(context.l10n.wsSaved)));
                },
              ),
            ),
          SizedBox(width: phone ? 4 : 10),
        ],
        bottom: wide ? null : _ToolsLine(start: working, end: stepping),
      ),
      // The workspace, and over it the one question that is raised as an
      // alert: what a new leaf is. It is a layer of this screen rather than
      // a pushed route, so the design underneath goes on being the design —
      // it is blurred, not replaced, and nothing about it is waiting.
      body: Stack(
        children: [
          SafeArea(
            top: false,
            child: Column(
              children: [
                _ViewBar(
                  state: state,
                  controller: controller,
                  layout: layout,
                  everything: everything,
                  onMore: ref.read(everythingShownProvider.notifier).toggle,
                  treeOpen: _showTree,
                  onTree: () => layout == WorkspaceLayout.desktop
                      ? setState(() => _showTree = !_showTree)
                      : _openDrawer(parts: true),
                ),
                const Divider(height: 1),
                Expanded(
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          children: [
                            Expanded(
                              child: Stack(
                                children: [
                                  Positioned.fill(child: _mainView(state)),
                                  // A reading that put a standard design
                                  // right says so, quietly, over the work.
                                  const Positioned.fill(
                                    child: NormalizedNote(),
                                  ),
                                ],
                              ),
                            ),
                            if (state.needsReading &&
                                state.view == WorkspaceView.draw)
                              _ReadBar(
                                onRead: controller.readDrawing,
                                narrow: phone,
                              ),
                            // A design of a category this version does
                            // not know: shown as saved, and said so.
                            const UnsupportedCategoryNote(),
                            // Somebody who may look and not change it — or a
                            // worker, who may propose a change to it.
                            if (proposing)
                              ProposalBar(narrow: phone)
                            else
                              const ViewOnlyNote(),
                            // What is wrong with an angled design's
                            // geometry: said, never mended.
                            GeometryCheckPanel(
                              onHighlight: (ids) =>
                                  setState(() => _highlighted = ids),
                            ),
                            QuestionsPanel(
                              onHighlight: (ids) =>
                                  setState(() => _highlighted = ids),
                            ),
                            // Where the panel beside the drawing is not
                            // shown, what is picked still says so, and one
                            // tap opens it.
                            if (layout != WorkspaceLayout.desktop &&
                                state.selected != null)
                              _PickedBar(
                                state: state,
                                onMaterial:
                                    MaterialForm.partFor(
                                          state.design,
                                          state.selectedId,
                                        ) ==
                                        null
                                    ? null
                                    : () => MaterialForm.show(
                                        context,
                                        focusId: MaterialForm.partFor(
                                          state.design,
                                          state.selectedId,
                                        ),
                                      ),
                                onEdit: () => _openDrawer(parts: false),
                                onClear: () => controller.select(null),
                              ),
                            // Whether the design is a draft or completed,
                            // and **Complete!** — where the work is.
                            if (!proposing) CompleteBar(narrow: phone),
                          ],
                        ),
                      ),
                      if (layout == WorkspaceLayout.desktop) ...[
                        const VerticalDivider(width: 1),
                        SizedBox(
                          width: _showTree ? 560 : 320,
                          child: Row(
                            children: [
                              if (_showTree) ...[
                                const SizedBox(
                                  width: 239,
                                  child: ComponentTree(),
                                ),
                                const VerticalDivider(width: 1),
                              ],
                              const Expanded(child: InspectorPanel()),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                // The tools, as the navigation bar along the bottom, on
                // every screen: where a thumb reaches them on a phone, and
                // leaving the drawing the whole width everywhere.
                const ToolBar(),
              ],
            ),
          ),
          const OpeningKindAlert(),
          const OutlineGapAlert(),
          const ConstructionAlert(),
          const PartsAlert(),
        ],
      ),
      endDrawer: layout == WorkspaceLayout.desktop
          ? null
          : Drawer(
              // Never wider than most of the screen, so the drawing it is
              // about still shows beside it.
              width: (width * 0.88).clamp(0.0, 360.0),
              child: SafeArea(
                child: _showTree
                    ? const ComponentTree()
                    : const InspectorPanel(),
              ),
            ),
    );
  }

  Widget _mainView(WorkspaceState state) => switch (state.view) {
    WorkspaceView.draw => DrawingSurface(highlighted: _highlighted),
    WorkspaceView.plan => CadView(highlighted: _highlighted),
    WorkspaceView.model => const ModelView(),
  };
}

/// The design at the top of the workspace: its own name, and under it who
/// it is for, as they are called now.
class _DesignTitle extends ConsumerWidget {
  final Design design;

  const _DesignTitle({required this.design});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = design.customerId;
    final customer =
        (id == null ? null : ref.watch(customerNameProvider(id)).value) ??
        design.customer ??
        '';
    final name = design.shownNameIn(context.words);
    return AnimatedSwitcher(
      duration: BarMotion.of(context, BarMotion.change),
      layoutBuilder: (child, leaving) => Stack(
        alignment: AlignmentDirectional.centerStart,
        children: [...leaving, ?child],
      ),
      child: Column(
        key: ValueKey(name),
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // As it was typed, in its own direction.
          NameText(name, whole: true),
          if (customer.trim().isNotEmpty)
            NameText(
              customer,
              style: TextStyle(
                fontSize: 12.5,
                height: 1.3,
                fontWeight: FontWeight.w500,
                letterSpacing: 0,
                color: AppTheme.accent.withValues(alpha: 0.78),
              ),
            ),
        ],
      ),
    );
  }
}

/// The line of tools under the bar at the top: what the design is made to
/// measure and of at the start, taking a step back and the rest at the end.
/// Where a very narrow phone has not the room for all of it, it scrolls.
class _ToolsLine extends StatelessWidget implements PreferredSizeWidget {
  final List<Widget> start;
  final List<Widget> end;

  const _ToolsLine({required this.start, required this.end});

  static const height = 46.0;

  @override
  Size get preferredSize => const Size.fromHeight(height);

  @override
  Widget build(BuildContext context) => Container(
    height: height,
    decoration: BoxDecoration(
      border: Border(
        top: BorderSide(color: AppTheme.accent.withValues(alpha: 0.18)),
      ),
    ),
    child: LayoutBuilder(
      builder: (context, box) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: ConstrainedBox(
          constraints: BoxConstraints(minWidth: box.maxWidth - 12),
          child: BarIsNarrow(
            narrow: box.maxWidth < 400,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(children: start),
                Row(children: end),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

class _ViewBar extends StatelessWidget {
  final WorkspaceState state;
  final WorkspaceController controller;
  final WorkspaceLayout layout;
  final VoidCallback onTree;
  final bool treeOpen;

  /// Whether every control is shown, and the button that says so.
  final bool everything;
  final VoidCallback onMore;

  const _ViewBar({
    required this.state,
    required this.controller,
    required this.layout,
    required this.onTree,
    required this.treeOpen,
    required this.everything,
    required this.onMore,
  });

  @override
  Widget build(BuildContext context) {
    final tabs = ViewTabs(
      selected: state.view,
      compact: layout != WorkspaceLayout.desktop,
      fill: layout == WorkspaceLayout.phone,
      enabled: (view) =>
          view == WorkspaceView.draw || state.design.frame != null,
      onSelected: controller.showView,
    );
    final canRead = state.design.frame != null && everything;
    final more = MoreButton(
      shown: everything,
      compact: layout == WorkspaceLayout.phone,
      onPressed: onMore,
    );

    // On a phone the three views share the whole width with **More**, so
    // each is called by its name in full; reading again and the parts are
    // on the line of tools above.
    if (layout == WorkspaceLayout.phone) {
      return Container(
        color: context.palette.surface,
        // Nothing under the tabs, so the active view's bar sits on the
        // edge of the bar of views.
        padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
        child: Row(
          children: [
            Expanded(child: BarArrival(order: 1, child: tabs)),
            more,
          ],
        ),
      );
    }

    return Container(
      color: context.palette.surface,
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
      child: Row(
        children: [
          BarArrival(order: 1, child: tabs),
          const SizedBox(width: 8),
          more,
          const Spacer(),
          // A word where there is room for one; beside **More** on a
          // tablet there is not, and it is an icon like the two after it.
          if (canRead && layout == WorkspaceLayout.desktop)
            TextButton.icon(
              onPressed: controller.readDrawing,
              icon: const Icon(Icons.auto_fix_high_outlined, size: 18),
              label: Text(context.l10n.wsReadAgain),
            )
          else if (canRead)
            IconButton(
              tooltip: context.l10n.wsReadAgain,
              onPressed: controller.readDrawing,
              icon: const Icon(Icons.auto_fix_high_outlined, size: 20),
            ),
          if (!everything)
            const SizedBox.shrink()
          else if (layout == WorkspaceLayout.desktop)
            TextButton.icon(
              onPressed: onTree,
              icon: Icon(
                treeOpen ? Icons.list_alt : Icons.list_alt_outlined,
                size: 18,
              ),
              label: Text(context.l10n.wsParts),
            )
          else
            IconButton(
              tooltip: context.l10n.wsParts,
              onPressed: onTree,
              icon: const Icon(Icons.list_alt_outlined, size: 20),
            ),
        ],
      ),
    );
  }
}

/// What is picked, by name: an opening by its place in the design.
String _pickedName(BuildContext context, WorkspaceState state) =>
    switch (state.selected!) {
      final OpeningElement opening => state.design.nameOfIn(
        context.words,
        opening,
      ),
      final selected => elementLabelIn(context.words, selected),
    };

/// What is picked, where the panel beside the drawing is not shown: its
/// name, and one tap to open it or to let it go.
class _PickedBar extends StatelessWidget {
  final WorkspaceState state;
  final VoidCallback onEdit;
  final VoidCallback onClear;

  /// Glass or panel for what is picked, where it is a part.
  final VoidCallback? onMaterial;

  const _PickedBar({
    required this.state,
    required this.onEdit,
    required this.onClear,
    this.onMaterial,
  });

  @override
  Widget build(BuildContext context) {
    final name = _pickedName(context, state);
    return Container(
      width: double.infinity,
      color: context.palette.shell,
      padding: const EdgeInsets.fromLTRB(14, 4, 4, 4),
      child: Row(
        children: [
          Icon(
            Icons.touch_app_outlined,
            size: 18,
            color: context.palette.muted,
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleSmall,
            ),
          ),
          if (onMaterial != null)
            IconButton(
              tooltip: context.l10n.wsGlassOrPanel,
              visualDensity: VisualDensity.compact,
              onPressed: onMaterial,
              icon: const Icon(Icons.format_paint_outlined, size: 18),
            ),
          TextButton.icon(
            onPressed: onEdit,
            icon: const Icon(Icons.tune, size: 18),
            label: Text(context.l10n.wsEdit),
          ),
          IconButton(
            tooltip: context.l10n.wsLetGo,
            visualDensity: VisualDensity.compact,
            onPressed: onClear,
            icon: const Icon(Icons.close, size: 18),
          ),
        ],
      ),
    );
  }
}

/// The one call to action: turn what has been drawn into geometry.
class _ReadBar extends StatelessWidget {
  final VoidCallback onRead;
  final bool narrow;
  const _ReadBar({required this.onRead, this.narrow = false});

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    color: context.palette.notice,
    padding: EdgeInsets.fromLTRB(narrow ? 14 : 18, 10, narrow ? 10 : 18, 10),
    child: Row(
      children: [
        Expanded(
          child: Text(
            narrow ? context.l10n.wsChanged : context.l10n.wsChangesNotRead,
            style: Theme.of(context).textTheme.bodyMedium
                ?.copyWith(color: context.palette.onNotice),
          ),
        ),
        const SizedBox(width: 12),
        FilledButton(
          onPressed: onRead,
          child: Text(
            narrow ? context.l10n.wsReadIt : context.l10n.wsReadMyDrawing,
          ),
        ),
      ],
    ),
  );
}
