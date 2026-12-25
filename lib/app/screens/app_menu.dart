import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/pricing/pricing_access.dart';
import '../l10n/l10n.dart';
import '../state/access.dart';
import '../state/cloud.dart';
import '../state/kept_online.dart';
import '../theme/app_theme.dart';
import 'accounts/approvals_screen.dart';
import 'accounts/workers_screen.dart';
import 'appearance_button.dart';
import 'factory_defaults_screen.dart';
import 'factory_prices_screen.dart';
import 'language_button.dart';
import 'new_customer_screen.dart';
import 'new_design_screen.dart';
import 'price_rules_screen.dart';
import 'side_menu.dart';
import 'staff_screen.dart';

/// Somewhere the menu goes.
enum AppPlace {
  customers(Icons.groups_outlined),
  newDesign(Icons.add_box_outlined),
  newCustomer(Icons.person_add_alt_1_outlined),
  priceRules(Icons.calculate_outlined),
  factoryPrices(Icons.price_change_outlined),
  measurements(Icons.straighten),
  staff(Icons.badge_outlined),
  workers(Icons.engineering_outlined),
  approvals(Icons.fact_check_outlined);

  const AppPlace(this.icon);
  final IconData icon;

  String labelIn(AppLocalizations l) => switch (this) {
    customers => l.customersTitle,
    newDesign => l.newDesign,
    newCustomer => l.newCustomer,
    priceRules => l.pcTitle,
    factoryPrices => l.fpTitle,
    measurements => l.fdMeasurements,
    staff => l.acStaffPermissions,
    workers => l.clWorkers,
    approvals => l.clApprovals,
  };

  /// The page, or null for the first screen, which is always underneath.
  Widget? get page => switch (this) {
    customers => null,
    newDesign => const NewDesignScreen(),
    newCustomer => const NewCustomerScreen(),
    priceRules => const PriceRulesScreen(),
    factoryPrices => const FactoryPricesScreen(),
    measurements => const MeasurementDefaultsScreen(),
    staff => const StaffScreen(),
    workers => const WorkersScreen(),
    approvals => const ApprovalsScreen(),
  };
}

/// The application's menu: every place there is, one tap from any page.
///
/// It offers what the person at the device may do, and nothing it would
/// refuse; each page asks again for itself, and the stores and the backend
/// ask after that. Opening it and closing it change nothing.
class AppMenu extends ConsumerWidget {
  /// The page it was opened on, marked and not gone to again.
  final AppPlace? here;

  const AppMenu({super.key, this.here});

  static const buttonKey = ValueKey('app-menu-button');
  static const listKey = ValueKey('app-menu');
  static const onlineKey = ValueKey('menu-online');
  static ValueKey<String> placeKey(AppPlace place) =>
      ValueKey('menu-${place.name}');

  /// Whether the menu is for whoever is at the device: a worker's account
  /// has the pages it was given and no others, so it has none.
  static bool isFor(WidgetRef ref) {
    if (!ref.watch(cloudModeProvider)) return true;
    final account = ref.watch(sessionProvider).value;
    return account != null && account.isOwner && account.isActive;
  }

  /// Opens the menu from [context]'s page and goes where was chosen.
  /// [mayLeave] is asked first where the page would be left with something
  /// on it not kept.
  static Future<void> open(
    BuildContext context, {
    AppPlace? here,
    Future<bool> Function()? mayLeave,
  }) async {
    final chosen = await SideMenu.show<AppPlace>(context, AppMenu(here: here));
    if (chosen == null || chosen == here || !context.mounted) return;
    // A page of the menu is changed for the next one, and the first screen
    // is gone back to; a new design ends in a workspace of its own. Each
    // way this page is left.
    if (here != null ||
        chosen == AppPlace.customers ||
        chosen == AppPlace.newDesign) {
      if (mayLeave != null && !await mayLeave()) return;
      if (!context.mounted) return;
    }
    await go(context, chosen, from: here);
  }

  /// Goes to [place]. From a page of the menu the two change places, so
  /// going round the menu builds up nothing to go back through; from
  /// anywhere else it opens on top, and back is where the user was.
  static Future<void> go(
    BuildContext context,
    AppPlace place, {
    AppPlace? from,
  }) async {
    final navigator = Navigator.of(context);
    final page = place.page;
    if (page == null) {
      navigator.popUntil((r) => r.isFirst);
      return;
    }
    final route = MaterialPageRoute<void>(builder: (_) => page);
    if (from == null || from == AppPlace.customers) {
      await navigator.push(route);
    } else {
      await navigator.pushReplacement(route);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final cloud = ref.watch(cloudModeProvider);
    Widget row(AppPlace place) => SideMenuRow(
      key: placeKey(place),
      icon: place.icon,
      label: place.labelIn(l),
      here: place == here,
      onTap: () => Navigator.of(context).pop(place),
    );
    return SideMenu(
      foot: Row(
        children: [
          for (final button in const [
            LanguageButton(colour: Colors.white),
            AppearanceButton(colour: Colors.white),
          ])
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 10),
              child: Material(
                color: AppTheme.primary,
                shape: CircleBorder(
                  side: BorderSide(color: Colors.white.withValues(alpha: 0.18)),
                ),
                child: SizedBox.square(dimension: 52, child: button),
              ),
            ),
        ],
      ),
      child: ListView(
        key: listKey,
        padding: const EdgeInsetsDirectional.fromSTEB(16, 16, 16, 104),
        children: [
          Row(
            children: [
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  l.mnTitle,
                  style: const TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.w700,
                    color: Colors.white,
                  ),
                ),
              ),
              IconButton(
                tooltip: l.fwClose,
                onPressed: () => Navigator.of(context).pop(),
                icon: const Icon(Icons.close, color: Colors.white),
              ),
            ],
          ),
          const SizedBox(height: 10),
          row(AppPlace.customers),
          if (ref.offers(Capability.designsCreate)) row(AppPlace.newDesign),
          if (ref.offers(Capability.customersCreate)) row(AppPlace.newCustomer),
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(8, 18, 8, 6),
            child: Text(
              l.mnFactory,
              style: const TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w700,
                color: SideMenu.quiet,
              ),
            ),
          ),
          row(AppPlace.priceRules),
          row(AppPlace.factoryPrices),
          row(AppPlace.measurements),
          if (cloud) ...[
            row(AppPlace.workers),
            row(AppPlace.approvals),
          ] else if (ref.offers(Capability.usersManage) ||
              ref.offers(Capability.permissionsManage))
            row(AppPlace.staff),
          if (ref.watch(syncStateProvider) case final sync?)
            Padding(
              key: onlineKey,
              padding: const EdgeInsetsDirectional.fromSTEB(8, 18, 8, 0),
              child: Row(
                children: [
                  Icon(
                    sync.isDone
                        ? Icons.cloud_done_outlined
                        : Icons.cloud_upload_outlined,
                    size: 20,
                    color: SideMenu.quiet,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      sync.isDone ? l.kpAllOnline : l.kpWaiting(sync.waiting),
                      style: const TextStyle(
                        fontSize: 14,
                        color: SideMenu.quiet,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// The burger that opens the [AppMenu], or nothing where there is no menu
/// for whoever is at the device.
class AppMenuButton extends ConsumerWidget {
  final AppPlace? here;
  final Future<bool> Function()? mayLeave;

  const AppMenuButton({super.key, this.here, this.mayLeave});

  @override
  Widget build(BuildContext context, WidgetRef ref) => AppMenu.isFor(ref)
      ? BurgerButton(
          tapKey: AppMenu.buttonKey,
          label: context.l10n.mnTitle,
          onPressed: () =>
              AppMenu.open(context, here: here, mayLeave: mayLeave),
        )
      : const SizedBox.shrink();
}

/// The bar across the top of every page: the menu first, then the way back,
/// what the page is, and what can be done on it. One bar for the whole
/// application, so the menu is in the same place wherever the user is.
class AppNavBar extends ConsumerWidget implements PreferredSizeWidget {
  final Widget? title;
  final List<Widget> actions;
  final PreferredSizeWidget? bottom;

  /// The menu's own page this is, if it is one.
  final AppPlace? here;

  /// Asked before the menu leaves a page with something not kept.
  final Future<bool> Function()? mayLeave;

  /// Whether it has the menu at all.
  final bool menu;

  const AppNavBar({
    super.key,
    this.title,
    this.actions = const [],
    this.bottom,
    this.here,
    this.mayLeave,
    this.menu = true,
  });

  @override
  Size get preferredSize =>
      Size.fromHeight(kToolbarHeight + (bottom?.preferredSize.height ?? 0));

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final menu = this.menu && AppMenu.isFor(ref);
    final back = ModalRoute.of(context)?.canPop ?? false;
    return AppBar(
      automaticallyImplyLeading: false,
      leadingWidth:
          (menu ? BurgerButton.side + 8 : 0) +
          (back ? kMinInteractiveDimension : 0),
      leading: !menu && !back
          ? null
          : Row(
              children: [
                if (menu) ...[
                  const SizedBox(width: 8),
                  AppMenuButton(here: here, mayLeave: mayLeave),
                ],
                if (back) const BackButton(),
              ],
            ),
      titleSpacing: back ? 4 : 12,
      title: title,
      actions: actions,
      bottom: bottom,
    );
  }
}
