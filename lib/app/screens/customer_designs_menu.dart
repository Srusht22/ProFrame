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
import 'app_menu.dart';
import 'customers_screen.dart' show initialsOf;
import 'designs_screen.dart';
import 'side_menu.dart';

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

enum MenuPlace { customer, everyone, newDesign, priceRules, factoryPrices }

/// The burger that opens the customer's other designs, first on the bar at
/// the very top of a design.
class CustomerDesignsButton extends StatelessWidget {
  final VoidCallback onPressed;

  const CustomerDesignsButton({super.key, required this.onPressed});

  @override
  Widget build(BuildContext context) => BurgerButton(
    tapKey: CustomerDesignsMenu.buttonKey,
    label: context.l10n.dmTitle,
    onPressed: onPressed,
  );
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
  }) => SideMenu.show(
    context,
    CustomerDesignsMenu(
      customerId: customerId,
      openId: openId,
      customer: customer,
    ),
  );

  @override
  ConsumerState<CustomerDesignsMenu> createState() =>
      _CustomerDesignsMenuState();
}

class _CustomerDesignsMenuState extends ConsumerState<CustomerDesignsMenu> {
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
    return SideMenu(
      foot: _searching ? _searchBar(context) : _foot(context),
      child: _list(context, name),
    );
  }

  Widget _list(BuildContext context, String name) {
    final l = context.l10n;
    return ListView(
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
                      style: const TextStyle(
                        fontSize: 13.5,
                        color: SideMenu.quiet,
                      ),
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
        _place(
          AppMenu.placeKey(AppPlace.priceRules),
          AppPlace.priceRules.icon,
          l.pcTitle,
          MenuPlace.priceRules,
        ),
        _place(
          AppMenu.placeKey(AppPlace.factoryPrices),
          AppPlace.factoryPrices.icon,
          l.fpTitle,
          MenuPlace.factoryPrices,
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
              style: const TextStyle(fontSize: 14, color: SideMenu.quiet),
            ),
          ),
      ],
    );
  }

  Widget _place(Key key, IconData icon, String label, MenuPlace place) =>
      SideMenuRow(
        key: key,
        icon: icon,
        label: label,
        onTap: () => _choose(GoChoice(place)),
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
          const Icon(Icons.search, color: SideMenu.quiet, size: 22),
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
                hintStyle: const TextStyle(color: SideMenu.quiet),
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
    const quiet = SideMenu.quiet;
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
