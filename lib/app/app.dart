import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'brand/page_mark.dart';
import 'l10n/kurdish_framework.dart';
import 'l10n/l10n.dart';
import 'screens/accounts/account_gate.dart';
import 'screens/keeping_strip.dart';
import 'screens/launch_screen.dart';
import 'state/appearance.dart';
import 'state/kept_online.dart';
import 'state/language.dart';
import 'theme/app_theme.dart';

/// How long the workshop's mark plays: all of it the first time the
/// application is opened on a device, and quicker after that.
final launchLengthProvider = Provider<Duration>((_) => LaunchScreen.duration);

/// Whether the page the browser shows while the application loads has already
/// put the mark together (`web/index.html`), so the launch does not again.
final launchMarkBuiltProvider = Provider<bool>((_) => PageMark.isThere);

/// The application.
class ProFrameApp extends ConsumerWidget {
  const ProFrameApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => MaterialApp(
    onGenerateTitle: (context) => context.l10n.appTitle,
    debugShowCheckedModeBanner: false,
    theme: AppTheme.build(),
    darkTheme: AppTheme.dark(),
    themeMode: ref.watch(appearanceProvider),
    // The language is the one chosen in Settings — English until then —
    // never worked out from the device, so the application opens in the
    // language its user left it in. Its direction comes with it: Kurdish
    // runs right to left (`KurdishWidgetsLocalizations`).
    locale: ref.watch(languageProvider).locale,
    supportedLocales: AppLocalizations.supportedLocales,
    localizationsDelegates: const [
      AppLocalizations.delegate,
      ...KurdishFramework.delegates,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    // Over every page: whether the user's work is kept, and keeping it.
    builder: (_, page) =>
        OnlineKeeper(child: KeepingStrip(child: page ?? const SizedBox())),
    // The workshop's mark plays once as the app opens, and then hands
    // over to the customers: a customer, then their designs — or, with
    // accounts, to whoever is signed in (`AccountGate`).
    home: LaunchScreen(
      length: ref.read(launchLengthProvider),
      markBuilt: ref.read(launchMarkBuiltProvider),
      takeOver: PageMark.takeOver,
      next: (_) => const AccountGate(),
    ),
  );
}
