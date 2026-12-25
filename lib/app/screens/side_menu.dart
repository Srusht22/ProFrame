import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../theme/app_theme.dart';
import 'workspace_bars.dart' show BarMotion;

/// The three lines that open a menu, on a ground of their own so they read
/// as a button — the same one on every page's top bar.
///
/// The lines are drawn here rather than taken from the icon font: a phone
/// keeps that font from the version before, and an icon new to it is not
/// there to be seen, which is how the user came to look for this button and
/// find nothing.
class BurgerButton extends StatelessWidget {
  final VoidCallback onPressed;
  final String label;

  /// The key of what is tapped.
  final Key tapKey;

  const BurgerButton({
    super.key,
    required this.onPressed,
    required this.label,
    required this.tapKey,
  });

  static const side = 44.0;

  /// One of the three lines.
  static const lineKey = ValueKey('customer-designs-line');

  @override
  Widget build(BuildContext context) {
    final p = context.palette;
    // A button of its own to a screen reader too, not a part of the title.
    return Semantics(
      container: true,
      button: true,
      label: label,
      child: Tooltip(
        message: label,
        excludeFromSemantics: true,
        child: Material(
          color: p.onBand.withValues(alpha: 0.16),
          borderRadius: BorderRadius.circular(12),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            key: tapKey,
            onTap: onPressed,
            child: SizedBox.square(
              dimension: side,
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

/// The panel a burger opens: it lies over the page with the page blurred
/// behind it, comes in from the side its button is on, and is put away by a
/// tap anywhere off it. [foot] stands at its foot, over the end of [child].
class SideMenu extends StatelessWidget {
  final Widget child;
  final Widget? foot;

  const SideMenu({super.key, required this.child, this.foot});

  /// The house green, deep enough for white words in either appearance.
  static const ground = Color(0xFF012B26);

  /// Quieter words on [ground].
  static const quiet = Color(0xFFA9C2BE);

  /// Opens [menu] and answers with what was chosen, or null where it was
  /// put away.
  static Future<T?> show<T>(BuildContext context, Widget menu) =>
      showGeneralDialog<T>(
        context: context,
        barrierDismissible: true,
        barrierLabel: context.l10n.fwClose,
        barrierColor: Colors.transparent,
        transitionDuration: BarMotion.of(
          context,
          const Duration(milliseconds: 320),
        ),
        pageBuilder: (_, _, _) => menu,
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

  @override
  Widget build(BuildContext context) {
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
                    Positioned.fill(
                      // Its last rows fade out under what stands at the foot.
                      child: foot == null
                          ? child
                          : ShaderMask(
                              shaderCallback: (box) => LinearGradient(
                                begin: Alignment.topCenter,
                                end: Alignment.bottomCenter,
                                colors: const [
                                  Colors.white,
                                  Colors.white,
                                  Colors.transparent,
                                ],
                                stops: [
                                  0,
                                  (1 - 96 / box.height).clamp(0.0, 1.0),
                                  1,
                                ],
                              ).createShader(box),
                              blendMode: BlendMode.dstIn,
                              child: child,
                            ),
                    ),
                    if (foot case final foot?)
                      PositionedDirectional(
                        start: 16,
                        end: 16,
                        bottom: 16,
                        child: foot,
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
}

/// One place to go on a menu: its icon and what it is called.
class SideMenuRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  /// The page the user is on now.
  final bool here;

  const SideMenuRow({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.here = false,
  });

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    selected: here,
    child: Material(
      color: Colors.white.withValues(alpha: here ? 0.14 : 0),
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
          child: Row(
            children: [
              Icon(
                icon,
                size: 26,
                color: here ? AppTheme.accent : Colors.white,
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Text(
                  label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 19,
                    height: 1.2,
                    fontWeight: here ? FontWeight.w700 : FontWeight.w500,
                    color: here ? AppTheme.accent : Colors.white,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
