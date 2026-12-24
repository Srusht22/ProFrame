import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/pricing/pricing_access.dart';
import '../../domain/text/names.dart';
import '../../infrastructure/design_store.dart';
import '../l10n/l10n.dart';
import '../l10n/name_text.dart';
import '../state/access.dart';
import '../state/workspace.dart';
import '../theme/app_theme.dart';
import 'customers_screen.dart' show initialsOf;
import 'designs_screen.dart';
import 'workspace_bars.dart';

/// What was chosen on [CustomerDesignsMenu].
sealed class MenuChoice {
  const MenuChoice();
}

/// One of the customer's designs, to be opened.
class OpenDesignChoice extends MenuChoice {
  final DesignSummary design;
  const OpenDesignChoice(this.design);
}

/// Somewhere to go, or a design to begin.
class GoChoice extends MenuChoice {
  final MenuPlace place;
  const GoChoice(this.place);
}

enum MenuPlace { customer, everyone, newDesign }

/// The icon that opens the customer's other designs, first on the bar at the
/// very top of a design, on a ground of its own so it reads as a button.
///
/// Its three lines are drawn here rather than taken from the icon font: a
/// phone keeps that font from the version before, and an icon new to it is
/// not there to be seen, which is how the user came to look for this button
/// and find nothing.
class CustomerDesignsButton extends StatelessWidget {
  final VoidCallback onPressed;

  const CustomerDesignsButton({super.key, required this.onPressed});

  /// One of the three lines.
  static const lineKey = ValueKey('customer-designs-line');

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    // A button of its own to a screen reader too, not a part of the title.
    return Semantics(
      container: true,
      button: true,
      label: context.l10n.dmTitle,
      child: Tooltip(
        message: context.l10n.dmTitle,
        excludeFromSemantics: true,
        child: Material(
          color: p.onBand.withValues(alpha: 0.16),
          borderRadius: BorderRadius.circular(12),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            key: CustomerDesignsMenu.buttonKey,
            onTap: onPressed,
            child: SizedBox.square(
              dimension: 44,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (var line = 0; line < 3; line++)
                    Container(
                      key: line == 0 ? lineKey : null,
                      width: 21,
                      height: 2.5,
                      margin: const EdgeInsets.symmetric(vertical: 2),
                      decoration: BoxDecoration(
                        color: p.onBand,
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The menu a design's own burger button opens: whose design this is, and
/// every design of theirs with its picture, so the user goes from one to
/// another without going back through the customer's page.
///
/// It lies over the work with the work blurred behind it, comes in from the
/// side the button is on, and is only a way of getting about: opening it,
/// searching it and closing it change nothing. What is chosen is handed back
/// to the workspace ([show]), which keeps the design in hand before it
/// leaves it.
///
/// Only that one customer's designs are ever listed — the store is asked by
/// `customerId` — a page at a time, each drawn by [DesignPicture] from its
/// own saved geometry.
class CustomerDesignsMenu extends ConsumerStatefulWidget {
  final String customerId;

  /// The design being worked on, marked in the list.
  final String openId;

  /// The customer's name as the design has it, until the customer's own is
  /// read.
  final String? customer;

  const CustomerDesignsMenu({
    super.key,
    required this.customerId,
    required this.openId,
    this.customer,
  });

  /// How many designs are read at a time.
  static const pageSize = 30;

  static const buttonKey = ValueKey('customer-designs-button');
  static const listKey = ValueKey('customer-designs-list');
  static const customerKey = ValueKey('menu-customer-page');
  static const everyoneKey = ValueKey('menu-all-customers');
  static const newDesignKey = ValueKey('menu-new-design');
  static const searchKey = ValueKey('menu-search');
  static const searchField = ValueKey('menu-search-field');
  static ValueKey<String> rowKey(String id) => ValueKey('menu-design-$id');

  /// Opens the menu over the work and answers with what was chosen, or null
  /// where it was put away.
  static Future<MenuChoice?> show(
    BuildContext context, {
    required String customerId,
    required String openId,
    String? customer,
  }) => showGeneralDialog<MenuChoice>(
    context: context,
    barrierDismissible: true,
    barrierLabel: context.l10n.fwClose,
    barrierColor: Colors.transparent,
    transitionDuration: BarMotion.of(
      context,
      const Duration(milliseconds: 320),
    ),
    pageBuilder: (_, _, _) => CustomerDesignsMenu(
      customerId: customerId,
      openId: openId,
      customer: customer,
    ),
    transitionBuilder: (context, animation, _, child) {
      final t = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
        reverseCurve: Curves.easeInCubic,
      );
      final rtl = Directionality.of(context) == TextDirection.rtl;
      return Stack(
        children: [
          Positioned.fill(
            child: IgnorePointer(
              child: AnimatedBuilder(
                animation: t,
                builder: (context, _) => BackdropFilter(
                  filter: ImageFilter.blur(
                    sigmaX: 16 * t.value,
                    sigmaY: 16 * t.value,
                  ),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: AlignmentDirectional.centerStart,
                        end: AlignmentDirectional.centerEnd,
                        colors: [
                          ground.withValues(alpha: 0.96 * t.value),
                          ground.withValues(alpha: 0.9 * t.value),
                          ground.withValues(alpha: 0.55 * t.value),
                        ],
                        stops: const [0, 0.55, 1],
                      ),
                    ),
                    child: const SizedBox.expand(),
                  ),
                ),
              ),
            ),
          ),
          FadeTransition(
            opacity: t,
            child: SlideTransition(
              position: Tween(
                begin: Offset(rtl ? 0.18 : -0.18, 0),
                end: Offset.zero,
              ).animate(t),
              child: child,
            ),
          ),
        ],
      );
    },
  );

  /// The house green, deep enough for white words in either appearance.
  static const ground = Color(0xFF012B26);

  @override
  ConsumerState<CustomerDesignsMenu> createState() =>
      _CustomerDesignsMenuState();
}

class _CustomerDesignsMenuState extends ConsumerState<CustomerDesignsMenu> {
  static const _quiet = Color(0xFFA9C2BE);

  final _designs = <DesignSummary>[];
  final _search = TextEditingController();
  final _scroll = ScrollController();
  int _total = 0;

  /// How many designs the customer has, whatever is being searched for.
  int? _all;
  bool _loaded = false;
  bool _fetching = false;
  bool _searching = false;
  int _asked = 0;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      if (_scroll.position.extentAfter < 400) _more();
    });
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<DesignPage> _read(int offset) async {
    try {
      return await ref
          .read(designStoreProvider)
          .page(
            customerId: widget.customerId,
            query: _search.text,
            offset: offset,
            limit: CustomerDesignsMenu.pageSize,
          );
    } on Object {
      return const DesignPage([], 0);
    }
  }

  Future<void> _load() async {
    final ask = ++_asked;
    _fetching = false;
    final page = await _read(0);
    if (!mounted || ask != _asked) return;
    setState(() {
      _designs
        ..clear()
        ..addAll(page.items);
      _total = page.total;
      if (_search.text.trim().isEmpty) _all = page.total;
      _loaded = true;
    });
  }

  Future<void> _more() async {
    if (_fetching || _designs.length >= _total) return;
    _fetching = true;
    final ask = _asked;
    final page = await _read(_designs.length);
    if (!mounted || ask != _asked) return;
    setState(() {
      _designs.addAll(page.items);
      if (page.items.isEmpty) _total = _designs.length;
      _fetching = false;
    });
  }

  void _choose(MenuChoice choice) => Navigator.of(context).pop(choice);

  void _endSearch() {
    _search.clear();
    setState(() => _searching = false);
    _load();
  }

  @override
  Widget build(BuildContext context) {
    // Edited or removed while this is open: read again.
    ref.listen(designsRevisionProvider, (_, _) => _load());
    final name =
        ref.watch(customerNameProvider(widget.customerId)).value ??
        widget.customer ??
        '';
    final width = MediaQuery.sizeOf(context).width;
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: Stack(
        children: [
          // Anywhere off the menu puts it away.
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              excludeFromSemantics: true,
              onTap: () => Navigator.of(context).pop(),
            ),
          ),
          SafeArea(
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: SizedBox(
                width: width < 480 ? width : 420,
                child: Stack(
                  children: [
                    Positioned.fill(child: _list(context, name)),
                    PositionedDirectional(
                      start: 16,
                      end: 16,
                      bottom: 16,
                      child: _searching ? _searchBar(context) : _foot(context),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _list(BuildContext context, String name) {
    final l = context.l10n;
    // Its last rows fade out under the buttons at the foot.
    return ShaderMask(
      shaderCallback: (box) => LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: const [Colors.white, Colors.white, Colors.transparent],
        stops: [0, (1 - 96 / box.height).clamp(0.0, 1.0), 1],
      ).createShader(box),
      blendMode: BlendMode.dstIn,
      child: ListView(
        key: CustomerDesignsMenu.listKey,
        controller: _scroll,
        padding: const EdgeInsetsDirectional.fromSTEB(16, 16, 16, 104),
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 24,
                backgroundColor: AppTheme.accent,
                child: Text(
                  initialsOf(name),
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: AppTheme.primary,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    NameText(
                      name,
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                        color: Colors.white,
                      ),
                    ),
                    if (_all case final count?)
                      Text(
                        l.designsCount(count),
                        style: const TextStyle(fontSize: 13.5, color: _quiet),
                      ),
                  ],
                ),
              ),
              IconButton(
                tooltip: l.fwClose,
                onPressed: () => Navigator.of(context).pop(),
                icon: const Icon(Icons.close, color: Colors.white),
              ),
            ],
          ),
          const SizedBox(height: 14),
          _place(
            CustomerDesignsMenu.customerKey,
            Icons.person_outline,
            l.dmCustomerPage,
            MenuPlace.customer,
          ),
          _place(
            CustomerDesignsMenu.everyoneKey,
            Icons.groups_outlined,
            l.customersAll,
            MenuPlace.everyone,
          ),
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(4, 18, 4, 8),
            child: Text(
              l.designsTitle,
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: Colors.white,
              ),
            ),
          ),
          for (final design in _designs)
            _DesignRow(
              key: CustomerDesignsMenu.rowKey(design.id),
              design: design,
              open: design.id == widget.openId,
              onTap: () => _choose(OpenDesignChoice(design)),
            ),
          if (_loaded && _designs.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 12),
              child: Text(
                _search.text.trim().isEmpty
                    ? l.noDesignsYet
                    : l.noDesignsMatch('“${_search.text.trim()}”'),
                style: const TextStyle(fontSize: 14, color: _quiet),
              ),
            ),
        ],
      ),
    );
  }

  Widget _place(Key key, IconData icon, String label, MenuPlace place) =>
      Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(14),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          key: key,
          onTap: () => _choose(GoChoice(place)),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
            child: Row(
              children: [
                Icon(icon, size: 26, color: Colors.white),
                const SizedBox(width: 16),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.w500,
                      color: Colors.white,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      );

  /// **New Design** for this customer, and the search.
  Widget _foot(BuildContext context) => Row(
    children: [
      if (ref.offers(Capability.designsCreate))
        Expanded(
          child: Align(
            alignment: AlignmentDirectional.centerStart,
            child: FilledButton.icon(
              key: CustomerDesignsMenu.newDesignKey,
              style: FilledButton.styleFrom(
                backgroundColor: AppTheme.accent,
                foregroundColor: AppTheme.primary,
                minimumSize: const Size(0, 52),
                padding: const EdgeInsets.symmetric(horizontal: 22),
                shape: const StadiumBorder(),
                textStyle: Theme.of(context).textTheme.titleMedium,
              ),
              onPressed: () => _choose(const GoChoice(MenuPlace.newDesign)),
              icon: const Icon(Icons.add),
              label: Text(
                context.l10n.newDesign,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
        )
      else
        const Spacer(),
      const SizedBox(width: 12),
      Material(
        color: AppTheme.primary,
        shape: CircleBorder(
          side: BorderSide(color: Colors.white.withValues(alpha: 0.18)),
        ),
        child: IconButton(
          key: CustomerDesignsMenu.searchKey,
          tooltip: context.l10n.fwSearch,
          constraints: const BoxConstraints(minWidth: 52, minHeight: 52),
          onPressed: () => setState(() => _searching = true),
          icon: const Icon(Icons.search, color: Colors.white),
        ),
      ),
    ],
  );

  Widget _searchBar(BuildContext context) => Material(
    color: AppTheme.primary,
    shape: StadiumBorder(
      side: BorderSide(color: Colors.white.withValues(alpha: 0.18)),
    ),
    child: Padding(
      padding: const EdgeInsetsDirectional.only(start: 18, end: 4),
      child: Row(
        children: [
          const Icon(Icons.search, color: _quiet, size: 22),
          const SizedBox(width: 10),
          Expanded(
            child: TextField(
              key: CustomerDesignsMenu.searchField,
              controller: _search,
              autofocus: true,
              cursorColor: AppTheme.accent,
              style: const TextStyle(fontSize: 16, color: Colors.white),
              decoration: InputDecoration(
                hintText: context.l10n.searchDesignsHint,
                hintStyle: const TextStyle(color: _quiet),
                hintMaxLines: 1,
                filled: false,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                contentPadding: const EdgeInsets.symmetric(vertical: 16),
              ),
              onChanged: (_) => _load(),
            ),
          ),
          IconButton(
            tooltip: context.l10n.clearSearch,
            onPressed: _endSearch,
            icon: const Icon(Icons.close, color: Colors.white),
          ),
        ],
      ),
    ),
  );
}

/// One design of the customer's: its picture, its name, what it is and when
/// it was last worked on — and, on the one being worked on, that it is.
class _DesignRow extends StatelessWidget {
  final DesignSummary design;
  final bool open;
  final VoidCallback onTap;

  const _DesignRow({
    super.key,
    required this.design,
    required this.open,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    const quiet = _CustomerDesignsMenuState._quiet;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Semantics(
        selected: open,
        button: true,
        child: Material(
          color: Colors.white.withValues(alpha: open ? 0.14 : 0.06),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(
              color: open ? AppTheme.accent : Colors.transparent,
              width: 1.5,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Row(
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: SizedBox(
                      width: 104,
                      height: 84,
                      child: RepaintBoundary(
                        child: DesignPicture(summary: design),
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        NameText(
                          design.shownNameIn(context.words),
                          style: const TextStyle(
                            fontSize: 16.5,
                            fontWeight: FontWeight.w600,
                            color: Colors.white,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            Icon(kindIcon(design.kind), size: 15, color: quiet),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                design.kind.labelIn(context.words),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 13,
                                  color: quiet,
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (open) ...[
                          const SizedBox(height: 4),
                          Text(
                            context.l10n.dmOpenNow,
                            maxLines: 1,
                            softWrap: false,
                            overflow: TextOverflow.fade,
                            style: const TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: AppTheme.accent,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
