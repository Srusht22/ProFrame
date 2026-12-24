import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../l10n/l10n.dart';
import '../state/cloud.dart';
import '../state/welcome.dart';
import '../theme/app_theme.dart';
import '../welcome/assembly.dart';
import '../welcome/welcome_designs.dart';
import '../welcome/welcome_stage.dart';
import 'accounts/auth_screens.dart';
import 'language_button.dart';

/// The first thing somebody new sees: the application's name, and a door, a
/// window, a sliding set, the two together and a window under a stair, each
/// drawn by a pen, put together a part at a time and opened — then **Sign
/// in**, **Sign up** and, for now, **Test the app**.
///
/// The pages turn by themselves once, first to last, and then stay still;
/// a swipe or a tap on a dot turns them by hand and stops that. A device
/// asking for less motion gets each design finished and standing still.
///
/// **Test the app is not a way round signing in.** It is there only in a
/// build with no accounts to sign in to, where the application already
/// works on its own on this device; a build with accounts has no such
/// button, and what anybody may see or do there is the backend's answer.
class WelcomeScreen extends ConsumerStatefulWidget {
  /// What **Test the app** does; passing the welcome where not given.
  final VoidCallback? onTest;

  const WelcomeScreen({super.key, this.onTest});

  static const signInKey = ValueKey('welcome-sign-in');
  static const signUpKey = ValueKey('welcome-sign-up');
  static const testKey = ValueKey('welcome-test');
  static const stageKey = ValueKey('welcome-stage');
  static Key dotKey(int page) => ValueKey('welcome-dot-$page');

  /// One design, drawn, built and opened.
  static const showing = Duration(milliseconds: 5600);

  /// How long it then stands before the next page.
  static const resting = Duration(milliseconds: 1500);

  static const pages = 5;

  @override
  ConsumerState<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends ConsumerState<WelcomeScreen>
    with SingleTickerProviderStateMixin {
  static const _ground = Color(0xFF0E0E0F);
  static const _orange = Color(0xFFFF8A24);

  late final AnimationController _clock = AnimationController(
    vsync: this,
    duration: WelcomeScreen.showing + WelcomeScreen.resting,
    animationBehavior: AnimationBehavior.preserve,
  )..addStatusListener(_onStatus);

  /// The part of the clock the design is shown over; the rest is standing.
  late final Animation<double> _showing = CurvedAnimation(
    parent: _clock,
    curve: Interval(
      0,
      WelcomeScreen.showing.inMilliseconds /
          (WelcomeScreen.showing + WelcomeScreen.resting).inMilliseconds,
    ),
  );

  int _page = 0;
  bool _byItself = true;
  bool _begun = false;

  /// Each design is read and built when its page is first shown.
  final Map<int, Assembly> _made = {};
  Assembly _assembly(int page) => _made[page] ??= Assembly.of(switch (page) {
    0 => WelcomeDesigns.door,
    1 => WelcomeDesigns.window,
    2 => WelcomeDesigns.sliding,
    3 => WelcomeDesigns.both,
    _ => WelcomeDesigns.angled,
  }, openTo: page == 2 ? 1 : 0.6);

  bool get _still => MediaQuery.disableAnimationsOf(context);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_begun) return;
    _begun = true;
    _play();
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  void _play() {
    if (_still) {
      _byItself = false;
      _clock.value = 1;
    } else {
      _clock.forward(from: 0);
    }
  }

  void _onStatus(AnimationStatus status) {
    if (status != AnimationStatus.completed || !_byItself || !mounted) return;
    if (_page + 1 < WelcomeScreen.pages) _turnTo(_page + 1);
  }

  void _turnTo(int page, {bool byHand = false}) {
    if (byHand) _byItself = false;
    if (page < 0 || page >= WelcomeScreen.pages) return;
    if (page == _page && !byHand) return;
    setState(() => _page = page);
    _play();
  }

  void _swiped(DragEndDetails details) {
    final speed = details.primaryVelocity ?? 0;
    if (speed.abs() < 80) return;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    // On is towards the end of the line, whichever way it is read.
    _turnTo(_page + ((speed < 0) != rtl ? 1 : -1), byHand: true);
  }

  /// Signing in or up. With accounts, the welcome is passed and what comes
  /// next is the gate's; without, the screen is shown saying that accounts
  /// are not switched on, and the welcome stays underneath it.
  void _account({required bool signUp}) {
    final accounts = ref.read(cloudModeProvider);
    final navigator = Navigator.of(context);
    if (accounts) ref.read(welcomedProvider.notifier).pass();
    if (accounts && !signUp) return;
    navigator.push(
      MaterialPageRoute<void>(
        // In the welcome's own dark, so the way in is one place.
        builder: (_) => Theme(
          data: AppTheme.dark(),
          child: signUp ? const SignUpScreen() : const SignInScreen(),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Theme(
    data: AppTheme.dark(),
    child: Scaffold(
      backgroundColor: _ground,
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onHorizontalDragEnd: _swiped,
        child: LayoutBuilder(
          builder: (context, constraints) =>
              constraints.maxWidth >= 560 &&
                  constraints.maxWidth > constraints.maxHeight
              ? _wide(context)
              : _tall(context, constraints.biggest),
        ),
      ),
    ),
  );

  Widget _stage({double top = 0, double bottom = 0}) => WelcomeStage(
    key: WelcomeScreen.stageKey,
    assembly: _assembly(_page),
    clock: _showing,
    top: top,
    bottom: bottom,
  );

  /// A phone or an upright tablet: the design over the words.
  Widget _tall(BuildContext context, Size size) {
    // The stage takes what the words and the buttons leave.
    return Column(
      children: [
        Expanded(
          child: Stack(
            fit: StackFit.expand,
            children: [
              _stage(top: 84, bottom: 56),
              const _FadeTo(_ground, begin: Alignment.bottomCenter),
              const PositionedDirectional(
                start: 20,
                end: 8,
                top: 0,
                child: SafeArea(
                  bottom: false,
                  minimum: EdgeInsets.only(top: 14),
                  child: _Head(),
                ),
              ),
            ],
          ),
        ),
        SafeArea(
          top: false,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 14),
              child: _words(context, tight: size.height < 700),
            ),
          ),
        ),
      ],
    );
  }

  /// A laptop, or a phone on its side: the design beside the words.
  Widget _wide(BuildContext context) => Row(
    children: [
      Expanded(
        flex: 3,
        child: Stack(
          fit: StackFit.expand,
          children: [
            _stage(top: 40, bottom: 40),
            const _FadeTo(_ground, begin: AlignmentDirectional.centerEnd),
          ],
        ),
      ),
      Expanded(
        flex: 2,
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(8, 20, 40, 28),
            child: Column(
              children: [
                const _Head(),
                Expanded(
                  child: Center(
                    child: SingleChildScrollView(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 440),
                        child: _words(context),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    ],
  );

  Widget _words(BuildContext context, {bool tight = false}) {
    final l = context.l10n;
    final (title, body) = switch (_page) {
      0 => (l.wcDoorTitle, l.wcDoorBody),
      1 => (l.wcWindowTitle, l.wcWindowBody),
      2 => (l.wcSlidingTitle, l.wcSlidingBody),
      3 => (l.wcBothTitle, l.wcBothBody),
      _ => (l.wcAngledTitle, l.wcAngledBody),
    };
    final gap = tight ? 10.0 : 18.0;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 420),
          switchInCurve: const Interval(0.35, 1, curve: Curves.easeOutCubic),
          switchOutCurve: const Interval(0.65, 1, curve: Curves.easeIn),
          transitionBuilder: (child, animation) => FadeTransition(
            opacity: animation,
            child: SlideTransition(
              position: Tween(
                begin: const Offset(0, 0.12),
                end: Offset.zero,
              ).animate(animation),
              child: child,
            ),
          ),
          child: Column(
            key: ValueKey(_page),
            children: [
              Text(
                title,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: AppTheme.fontFamily,
                  fontFamilyFallback: AppTheme.fontFallback,
                  fontSize: tight ? 22 : 26,
                  height: 1.25,
                  fontWeight: FontWeight.w700,
                  color: Colors.white,
                ),
              ),
              const SizedBox(height: 8),
              // Room for two lines whatever the page, so the buttons stay
              // where they are as the pages turn.
              ConstrainedBox(
                constraints: BoxConstraints(minHeight: tight ? 40 : 46),
                child: Text(
                  context.figures(body),
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontFamily: AppTheme.fontFamily,
                    fontFamilyFallback: AppTheme.fontFallback,
                    fontSize: tight ? 13.5 : 15,
                    height: 1.45,
                    color: const Color(0xFFB4B8BE),
                  ),
                ),
              ),
            ],
          ),
        ),
        SizedBox(height: gap),
        _Dots(page: _page, onTap: (p) => _turnTo(p, byHand: true)),
        SizedBox(height: gap),
        _Button(
          key: WelcomeScreen.signInKey,
          label: l.clSignIn,
          ground: _orange,
          ink: const Color(0xFF1D1005),
          onTap: () => _account(signUp: false),
        ),
        const SizedBox(height: 10),
        _Button(
          key: WelcomeScreen.signUpKey,
          label: l.wcSignUp,
          ground: const Color(0xFF2A2C30),
          ink: Colors.white,
          onTap: () => _account(signUp: true),
        ),
        if (!ref.watch(cloudModeProvider)) ...[
          const SizedBox(height: 10),
          _Button(
            key: WelcomeScreen.testKey,
            label: l.wcTest,
            icon: Icons.science_outlined,
            ink: _orange,
            edge: _orange,
            onTap: () {
              final go = widget.onTest;
              go != null ? go() : ref.read(welcomedProvider.notifier).pass();
            },
          ),
          const SizedBox(height: 8),
          Text(
            l.wcTestHint,
            textAlign: TextAlign.center,
            style: const TextStyle(
              fontFamily: AppTheme.fontFamily,
              fontFamilyFallback: AppTheme.fontFallback,
              fontSize: 12,
              color: Color(0xFF8C9198),
            ),
          ),
        ],
      ],
    );
  }
}

/// The application's mark and name, and the language.
class _Head extends StatelessWidget {
  const _Head();

  @override
  Widget build(BuildContext context) => Row(
    children: [
      const CustomPaint(size: Size(30, 34), painter: _Mark()),
      const SizedBox(width: 12),
      Expanded(
        child: Text(
          context.l10n.appTitle,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontFamily: AppTheme.fontFamily,
            fontFamilyFallback: AppTheme.fontFallback,
            fontSize: 28,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.4,
            color: Colors.white,
          ),
        ),
      ),
      const LanguageButton(colour: Colors.white),
    ],
  );
}

/// A frame with a leaf standing open in it: the application's mark, drawn.
class _Mark extends CustomPainter {
  const _Mark();

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(1.5, 1.5, w - 3, h - 3),
        const Radius.circular(4),
      ),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..color = Colors.white,
    );
    canvas.drawPath(
      Path()
        ..moveTo(6, 6)
        ..lineTo(w * 0.62, 10)
        ..lineTo(w * 0.62, h - 10)
        ..lineTo(6, h - 6)
        ..close(),
      Paint()..color = _WelcomeScreenState._orange,
    );
  }

  @override
  bool shouldRepaint(_Mark old) => false;
}

/// The edge of the stage running out into the page's own ground.
class _FadeTo extends StatelessWidget {
  final Color ground;
  final AlignmentGeometry begin;
  const _FadeTo(this.ground, {required this.begin});

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: begin,
          end: Alignment.center,
          colors: [ground, ground.withValues(alpha: 0)],
          stops: const [0, 0.36],
        ),
      ),
    ),
  );
}

/// Where in the pages this is; each a dot to tap, the one shown drawn long.
class _Dots extends StatelessWidget {
  final int page;
  final ValueChanged<int> onTap;
  const _Dots({required this.page, required this.onTap});

  @override
  Widget build(BuildContext context) => Row(
    mainAxisAlignment: MainAxisAlignment.center,
    children: [
      for (var i = 0; i < WelcomeScreen.pages; i++)
        Semantics(
          button: true,
          selected: i == page,
          label: '${i + 1} / ${WelcomeScreen.pages}',
          child: GestureDetector(
            key: WelcomeScreen.dotKey(i),
            behavior: HitTestBehavior.opaque,
            onTap: () => onTap(i),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 10),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 320),
                curve: Curves.easeOutCubic,
                width: i == page ? 26 : 8,
                height: 8,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(4),
                  color: i == page ? Colors.white : const Color(0xFF55595F),
                ),
              ),
            ),
          ),
        ),
    ],
  );
}

class _Button extends StatelessWidget {
  final String label;
  final Color ink;
  final Color? ground, edge;
  final IconData? icon;
  final VoidCallback onTap;

  const _Button({
    super.key,
    required this.label,
    required this.ink,
    required this.onTap,
    this.ground,
    this.edge,
    this.icon,
  });

  @override
  Widget build(BuildContext context) => Material(
    color: ground ?? Colors.transparent,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(18),
      side: edge == null
          ? BorderSide.none
          : BorderSide(color: edge!.withValues(alpha: 0.7), width: 1.4),
    ),
    clipBehavior: Clip.antiAlias,
    child: InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            if (icon != null) ...[
              Icon(icon, size: 20, color: ink),
              const SizedBox(width: 8),
            ],
            Flexible(
              child: Text(
                label,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: AppTheme.fontFamily,
                  fontFamilyFallback: AppTheme.fontFallback,
                  fontSize: 16.5,
                  fontWeight: FontWeight.w700,
                  color: ink,
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}
