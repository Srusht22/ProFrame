import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../brand/brand_logo.dart';
import '../theme/app_theme.dart';

/// What the workshop is called — exactly as written, in Sorani Kurdish,
/// right to left. It is set in text, never drawn as a picture, so it is
/// shaped by the typeface like any other text and stays the workshop's own
/// words.
const brandName = 'کارگەی وەستا سۆران شارباژێڕی';

/// The name as it is set on the launch: three lines, one above another,
/// read top to bottom as the name is read — the workshop, the master's
/// name, and where he is from.
///
/// **Only broken where the name already breaks.** Each line is whole words
/// in their own order, so joined with the spaces between them the lines are
/// [brandName] exactly; nothing is split inside a word, reordered or left
/// out.
const brandLines = ['کارگەی', 'وەستا سۆران', 'شارباژێڕی'];

/// The master's name is written in this: a Ruqaa hand, the everyday
/// calligraphy of the region, set the way a craftsman signs his work.
const brandDisplayFamily = 'Aref Ruqaa';

/// The lines either side of it are set in this: a clean modern sans, so the
/// signature is the one flourish in the mark. Both typefaces are bundled
/// with the app, with every letter of Sorani Kurdish the name uses.
const brandFontFamily = 'Vazirmatn';

/// The master's name, a word at a time, in the order it is read: each word
/// of [brandLines]' middle line comes in on its own.
final brandMainWords = brandLines[1].split(' ');

/// The workshop's mark, played once as the app opens, and then the home
/// screen.
///
/// The mark (`BrandLogoPainter`) is the workshop's trade in one drawing: a
/// calliper measuring a door and a window, with a drill bit for its rod. It
/// is put together a part at a time, each part shows how it works — the jaw
/// runs out along the beam and closes, the door opens on its hinge, the
/// window tilts and shuts, the bit turns — and then the name comes in under
/// it, composed in three lines,
/// a word at a time. Then all of it lifts away, a line at a time, and the
/// home screen comes up out of the empty field. It is all painted from
/// shapes and set in text, like everything else in the app.
///
/// **Once.** It is the first screen and replaces itself with the home
/// screen when it is done, so nothing navigates back to it and a rebuild
/// does not start it again. A device that has asked for less motion gets
/// the finished mark and the name faded in gently, and then the home
/// screen.
class LaunchScreen extends StatefulWidget {
  /// The screen to go on to.
  final WidgetBuilder next;

  const LaunchScreen({
    super.key,
    required this.next,
    this.length = duration,
    this.markBuilt = false,
    this.takeOver,
  });

  /// True where the mark has just been put together already — in a browser,
  /// by the page shown while the application loads. It then opens finished,
  /// and goes on from there rather than being built a second time.
  final bool markBuilt;

  /// Where the mark is [markBuilt], what takes it over from that page. The
  /// launch goes on once it is done, so nothing of it plays unseen.
  final Future<void> Function()? takeOver;

  /// Where the launch starts from when the mark is [markBuilt].
  static const builtFrom = 0.33;

  /// How long it plays for.
  final Duration length;

  /// How long the whole launch takes. Every part of it is a share of this,
  /// so changing it here changes the pace of all of it together.
  static const duration = Duration(milliseconds: 6000);

  /// The same, played quicker, once the application has been opened on this
  /// device before: the workshop's mark, and then straight to work.
  static const again = Duration(milliseconds: 2600);

  /// How long the gentle version takes, for a device asking for less
  /// motion.
  static const reducedDuration = Duration(milliseconds: 1400);

  /// How long the hand-over to the home screen takes.
  static const handOver = Duration(milliseconds: 450);

  @override
  State<LaunchScreen> createState() => _LaunchScreenState();
}

/// The parts of the launch, each as a share of [LaunchScreen.duration].
abstract final class LaunchTiming {
  /// The background, calm, coming up.
  static const background = Interval(0, 0.11, curve: Curves.easeOut);

  /// The mark put together, a part at a time: see `LogoTiming`.
  static const mark = Interval(0.05, 0.42);

  /// Where the page the browser showed has put it together already: the
  /// mark going from where it stood there to its own place, over the name.
  static const takenOver = Interval(0.34, 0.45, curve: Curves.easeInOutCubic);

  /// Each piece showing how it works.
  static const working = Interval(0.36, 0.6);

  /// The name coming in under the mark: the first word dropping in between
  /// two fine rules that draw out from it, the master's name rising a word
  /// at a time from the right, the way it is read, and the last line
  /// settling under a flourish that draws out from the middle.
  static const rules = Interval(0.53, 0.65, curve: Curves.easeOutCubic);
  static const firstLine = Interval(0.53, 0.615, curve: Curves.easeOutCubic);
  static const mainWords = [
    Interval(0.555, 0.66, curve: Curves.easeOutBack),
    Interval(0.59, 0.695, curve: Curves.easeOutBack),
  ];
  static const flourish = Interval(0.615, 0.72, curve: Curves.easeInOutCubic);
  static const lastLine = Interval(0.635, 0.72, curve: Curves.easeOutCubic);

  /// One pass of light across the master's name, right to left, once it is
  /// all there.
  static const shimmer = Interval(0.67, 0.8, curve: Curves.easeInOut);

  /// Leaving: the name lifts away a line at a time, top first, blurring as
  /// it goes, and the mark recedes behind it — so the home screen comes up
  /// out of an empty field rather than cutting across the name. Nothing
  /// leaves until the name has stood whole for a while, long enough to be
  /// read.
  static const leaveMark = Interval(0.9, 1, curve: Curves.easeInCubic);
  static const leaveLines = [
    Interval(0.9, 0.965, curve: Curves.easeInCubic),
    Interval(0.915, 0.985, curve: Curves.easeInCubic),
    Interval(0.93, 1, curve: Curves.easeInCubic),
  ];
}

class _LaunchScreenState extends State<LaunchScreen>
    with SingleTickerProviderStateMixin {
  // Preserved: this screen makes its own gentle version for a device asking
  // for less motion, and it has to last long enough for the name to be
  // read. Left to the controller, that request squeezes it to a flicker.
  late final AnimationController _clock = AnimationController(
    vsync: this,
    animationBehavior: AnimationBehavior.preserve,
  );
  bool _started = false;
  bool _left = false;

  double get _start =>
      widget.markBuilt && !_gentle ? LaunchScreen.builtFrom : 0;

  bool get _gentle => MediaQuery.of(context).disableAnimations;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    _clock.duration = _gentle ? LaunchScreen.reducedDuration : widget.length;
    _clock.value = _start;
    _play();
  }

  Future<void> _play() async {
    if (widget.markBuilt) await widget.takeOver?.call();
    // Tapped past while it waited, or gone.
    if (!mounted || _left) return;
    await _clock.forward().orCancel.then((_) => _goOn(), onError: (_) {});
  }

  void _goOn() {
    if (!mounted || _left) return;
    _left = true;
    Navigator.of(context).pushReplacement(
      PageRouteBuilder<void>(
        transitionDuration: _gentle ? Duration.zero : LaunchScreen.handOver,
        pageBuilder: (context, _, _) => widget.next(context),
        transitionsBuilder: (context, animation, _, child) => FadeTransition(
          opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut),
          child: child,
        ),
      ),
    );
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    backgroundColor: AppTheme.ink,
    // A tap goes straight on.
    body: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _goOn,
      child: AnimatedBuilder(
        animation: _clock,
        builder: (context, _) {
          final t = _clock.value.clamp(0.0, 1.0);
          // The gentle version is the finished mark faded in and, at the
          // end, faded out again: nothing moves, only the light comes and
          // goes.
          final gentle = _gentle;
          final gentleIn = (t / 0.35).clamp(0.0, 1.0);
          final gentleOut = ((t - 0.75) / 0.25).clamp(0.0, 1.0);
          double at(Interval part) => part.transform(t);
          double into(Interval part) => gentle ? gentleIn : at(part);
          double away(Interval part) => gentle ? gentleOut : at(part);
          final background = gentle ? 1.0 : at(LaunchTiming.background);
          final working = gentle ? 1.0 : at(LaunchTiming.working);
          final markAway = away(LaunchTiming.leaveMark);

          return LayoutBuilder(
            builder: (context, box) {
              final shortest = math.min(box.maxWidth, box.maxHeight);
              // Sized from the screen, so it sits well clear of the edges on
              // a narrow phone and does not sprawl on a wide one.
              final mark = math.min(shortest * 0.52, 270.0);
              final name = _BrandName(
                size: (mark * 0.177).clamp(24.0, 46.0),
                moving: !gentle,
                rules: into(LaunchTiming.rules),
                first: into(LaunchTiming.firstLine),
                words: [for (final w in LaunchTiming.mainWords) into(w)],
                flourish: into(LaunchTiming.flourish),
                last: into(LaunchTiming.lastLine),
                shimmer: gentle ? 0 : at(LaunchTiming.shimmer),
                leaving: [for (final l in LaunchTiming.leaveLines) away(l)],
              );

              return DecoratedBox(
                decoration: BoxDecoration(
                  gradient: RadialGradient(
                    radius: 1.1,
                    colors: [
                      Color.lerp(AppTheme.ink, _lift, background)!,
                      Color.lerp(AppTheme.ink, AppTheme.primary, background)!,
                    ],
                  ),
                ),
                child: SafeArea(
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          // The mark recedes as it goes: smaller, fainter,
                          // softening, and drawing back a little way up.
                          _Passing(
                            shown: gentle ? gentleIn : 1,
                            away: markAway,
                            lift: gentle ? 0 : mark * 0.06,
                            blur: gentle ? 0 : 6,
                            shrink: gentle ? 0 : 0.1,
                            child: SizedBox.square(
                              dimension: mark,
                              child: _FromThePage(
                                still: gentle || !widget.markBuilt
                                    ? 0
                                    : 1 - at(LaunchTiming.takenOver),
                                screen: MediaQuery.sizeOf(context),
                                child: CustomPaint(
                                  painter: BrandLogoPainter(
                                    build: gentle || widget.markBuilt
                                        ? 1
                                        : at(LaunchTiming.mark),
                                    working: working,
                                  ),
                                ),
                              ),
                            ),
                          ),
                          SizedBox(height: mark * 0.04),
                          FittedBox(fit: BoxFit.scaleDown, child: name),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          );
        },
      ),
    ),
  );

  /// The centre of the background, a shade lighter than the brand's green
  /// so the mark sits in a little light rather than on a flat field.
  static final _lift = Color.lerp(AppTheme.primary, AppTheme.accent, 0.08)!;
}

/// The mark taken over from the page the browser showed while the application
/// loaded: at first exactly where it stood there — in the middle of the
/// screen, at that page's size — and then on its way to its own place, so it
/// is one mark that moves and never two.
///
/// Where its own place is depends on the name set under it, which is only
/// known once it has been laid out, so this is worked out as it is painted.
class _FromThePage extends SingleChildRenderObjectWidget {
  /// How much of the way it still has to go: 1 on the page, 0 in its place.
  final double still;
  final Size screen;

  const _FromThePage({
    required this.still,
    required this.screen,
    required super.child,
  });

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderFromThePage(still, screen);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderFromThePage renderObject,
  ) => renderObject
    ..still = still
    ..screen = screen
    ..markNeedsPaint();
}

class _RenderFromThePage extends RenderProxyBox {
  double still;
  Size screen;

  _RenderFromThePage(this.still, this.screen);

  @override
  void paint(PaintingContext context, Offset offset) {
    if (still <= 0) return super.paint(context, offset);
    // The mark on the page: `#opening .mark` in web/index.html.
    final there = math.min(screen.shortestSide * 0.56, 260.0);
    const drawn = BrandLogoPainter.bounds;
    final scale = 1 + (there * drawn.width / 200 / size.width - 1) * still;
    final from =
        screen.center(Offset.zero) +
        (drawn.center - const Offset(100, 100)) * (there / 200) -
        localToGlobal(size.center(Offset.zero));
    final middle = size.center(Offset.zero);
    context.pushTransform(
      needsCompositing,
      offset,
      Matrix4.identity()
        ..translateByDouble(
          middle.dx + from.dx * still,
          middle.dy + from.dy * still,
          0,
          1,
        )
        ..scaleByDouble(scale, scale, 1, 1)
        ..translateByDouble(-middle.dx, -middle.dy, 0, 1),
      super.paint,
    );
  }
}

/// A part of the launch coming and going: [shown] of the way in, and [away]
/// of the way out. Going, it fades, lifts by [lift], softens to a [blur]
/// and shrinks by [shrink] of its size.
class _Passing extends StatelessWidget {
  final double shown;
  final double away;
  final double lift;
  final double blur;
  final double shrink;
  final Widget child;

  const _Passing({
    required this.shown,
    required this.away,
    required this.child,
    this.lift = 0,
    this.blur = 0,
    this.shrink = 0,
  });

  @override
  Widget build(BuildContext context) {
    final sigma = blur * away;
    var body = child;
    if (sigma > 0.05) {
      body = ImageFiltered(
        imageFilter: ImageFilter.blur(sigmaX: sigma, sigmaY: sigma),
        child: body,
      );
    }
    return Opacity(
      opacity: (shown * (1 - away)).clamp(0.0, 1.0),
      child: Transform.translate(
        offset: Offset(0, -lift * away),
        child: Transform.scale(scale: 1 - shrink * away, child: body),
      ),
    );
  }
}

/// A part of the name arriving: [into] of the way in — rising from [rise]
/// below and coming into focus from a [blur] — and then [away] of the way
/// out through [_Passing]. [into] may overshoot 1 a little, which is the
/// settle at the end of its rise.
class _Arriving extends StatelessWidget {
  final double into;
  final double away;
  final double rise;
  final double blur;
  final bool moving;
  final Widget child;

  const _Arriving({
    required this.into,
    required this.away,
    required this.rise,
    required this.moving,
    required this.child,
    this.blur = 5,
  });

  @override
  Widget build(BuildContext context) {
    final coming = (1 - into.clamp(0.0, 1.0)).toDouble();
    var body = child;
    if (moving && coming > 0.01) {
      body = ImageFiltered(
        imageFilter: ImageFilter.blur(
          sigmaX: blur * coming,
          sigmaY: blur * coming,
        ),
        child: body,
      );
    }
    return _Passing(
      shown: into.clamp(0.0, 1.0),
      away: away,
      lift: moving ? rise * 1.2 : 0,
      blur: moving ? 7 : 0,
      child: Transform.translate(
        offset: Offset(0, moving ? rise * (1 - into) : 0),
        child: body,
      ),
    );
  }
}

/// The workshop's name as a composed mark rather than a line of text.
///
/// ```
///        ── کارگەی ──          small, rose, between two fine rules
///        وەستا سۆران           large, in a Ruqaa hand: the signature
///           ──◆──              a flourish drawing out from the middle
///         شارباژێڕی            light, beneath it
/// ```
///
/// The master's name is the one calligraphic thing in it, and the lines
/// either side are set plainly so that it reads as a signature. Every line
/// is set right to left and shaped by its typeface; nothing is
/// letter-spaced, because spacing the letters of a joined script pulls them
/// apart, and nothing is split inside a word.
class _BrandName extends StatelessWidget {
  /// How big the master's name is; the other lines are set from it.
  final double size;

  /// False for a device asking for less motion: the parts fade, and do not
  /// move or blur.
  final bool moving;

  /// How far each part has come in, 0 to 1.
  final double rules;
  final double first;
  final List<double> words;
  final double flourish;
  final double last;

  /// Where the one pass of light across the master's name has got to.
  final double shimmer;

  /// How far each line has gone, top first.
  final List<double> leaving;

  const _BrandName({
    required this.size,
    required this.moving,
    required this.rules,
    required this.first,
    required this.words,
    required this.flourish,
    required this.last,
    required this.shimmer,
    required this.leaving,
  });

  /// The rose gold of the mark, for the fine things round the name.
  static final _rose = Color.lerp(
    BrandLogoPainter.rose[1],
    BrandLogoPainter.rose[2],
    0.5,
  )!;

  TextStyle _plain(double fontSize, FontWeight weight, Color colour) =>
      TextStyle(
        fontFamily: brandFontFamily,
        fontSize: fontSize,
        fontWeight: weight,
        height: 1.4,
        color: colour,
      );

  /// The master's name, lit by one band of light passing across it from the
  /// right. Before and after, it is its own colour.
  Widget _lit(Widget text) {
    if (!moving || shimmer <= 0 || shimmer >= 1) return text;
    final at = 1.25 - shimmer * 1.5;
    return ShaderMask(
      blendMode: BlendMode.srcIn,
      shaderCallback: (bounds) => LinearGradient(
        colors: [
          AppTheme.accent,
          AppTheme.accent,
          Colors.white,
          AppTheme.accent,
          AppTheme.accent,
        ],
        stops: [
          0,
          (at - 0.18).clamp(0.0, 1.0),
          at.clamp(0.0, 1.0),
          (at + 0.18).clamp(0.0, 1.0),
          1,
        ],
      ).createShader(bounds),
      child: text,
    );
  }

  @override
  Widget build(BuildContext context) {
    final rule = size * 1.4;
    final display = TextStyle(
      fontFamily: brandDisplayFamily,
      fontSize: size * 1.25,
      fontWeight: FontWeight.w700,
      height: 1.5,
      color: AppTheme.accent,
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // The first word, dropping in between two fine rules that draw out
        // from it.
        _Passing(
          shown: 1,
          away: leaving[0],
          lift: moving ? size * 0.5 : 0,
          blur: moving ? 7 : 0,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            textDirection: TextDirection.rtl,
            children: [
              _Rule(length: rule, shown: rules, towardsRight: true),
              SizedBox(width: size * 0.4),
              _Arriving(
                into: first,
                away: 0,
                rise: -size * 0.4,
                moving: moving,
                child: Text(
                  brandLines[0],
                  textDirection: TextDirection.rtl,
                  style: _plain(size * 0.5, FontWeight.w600, _rose),
                ),
              ),
              SizedBox(width: size * 0.4),
              _Rule(length: rule, shown: rules, towardsRight: false),
            ],
          ),
        ),
        // The master's name, a word at a time from the right, each rising
        // into focus and settling; then one pass of light across it.
        _Passing(
          shown: 1,
          away: leaving[1],
          lift: moving ? size * 0.5 : 0,
          blur: moving ? 8 : 0,
          child: _lit(
            Row(
              mainAxisSize: MainAxisSize.min,
              textDirection: TextDirection.rtl,
              children: [
                for (final (i, word) in brandMainWords.indexed) ...[
                  if (i > 0) SizedBox(width: size * 0.32),
                  _Arriving(
                    into: words[math.min(i, words.length - 1)],
                    away: 0,
                    rise: size * 0.55,
                    blur: 6,
                    moving: moving,
                    child: Text(
                      word,
                      textDirection: TextDirection.rtl,
                      style: display,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        // A flourish under it, drawing out from the middle, and where he
        // is from, settling in beneath.
        _Passing(
          shown: 1,
          away: leaving[2],
          lift: moving ? size * 0.5 : 0,
          blur: moving ? 7 : 0,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _Flourish(width: size * 3.2, shown: flourish),
              SizedBox(height: size * 0.12),
              _Arriving(
                into: last,
                away: 0,
                rise: size * 0.3,
                moving: moving,
                child: Text(
                  brandLines[2],
                  textDirection: TextDirection.rtl,
                  style: _plain(
                    size * 0.62,
                    FontWeight.w300,
                    AppTheme.accent.withValues(alpha: 0.88),
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

/// A fine rose rule beside the first word, drawing out away from it and
/// fading at its far end.
class _Rule extends StatelessWidget {
  final double length;
  final double shown;
  final bool towardsRight;

  const _Rule({
    required this.length,
    required this.shown,
    required this.towardsRight,
  });

  @override
  Widget build(BuildContext context) => SizedBox(
    width: length,
    height: 2,
    child: Align(
      alignment: towardsRight ? Alignment.centerLeft : Alignment.centerRight,
      child: FractionallySizedBox(
        widthFactor: shown.clamp(0.0, 1.0),
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: towardsRight
                  ? Alignment.centerLeft
                  : Alignment.centerRight,
              end: towardsRight ? Alignment.centerRight : Alignment.centerLeft,
              colors: [_BrandName._rose, _BrandName._rose.withValues(alpha: 0)],
            ),
          ),
          child: const SizedBox(height: 1.4),
        ),
      ),
    ),
  );
}

/// The flourish under the master's name: a small rose diamond, and a fine
/// line drawing out either side of it, fading at its ends.
class _Flourish extends StatelessWidget {
  final double width;
  final double shown;

  const _Flourish({required this.width, required this.shown});

  @override
  Widget build(BuildContext context) => SizedBox(
    width: width,
    height: 8,
    child: CustomPaint(painter: _FlourishPainter(shown.clamp(0.0, 1.0))),
  );
}

class _FlourishPainter extends CustomPainter {
  final double shown;
  const _FlourishPainter(this.shown);

  @override
  void paint(Canvas canvas, Size size) {
    if (shown <= 0) return;
    final middle = size.center(Offset.zero);
    final reach = size.width / 2 * shown;
    final rose = _BrandName._rose;
    final line = Paint()
      ..shader = RadialGradient(colors: [rose, rose.withValues(alpha: 0)])
          .createShader(Rect.fromCircle(center: middle, radius: size.width / 2))
      ..strokeWidth = 1.2;
    canvas.drawLine(
      middle.translate(-reach, 0),
      middle.translate(reach, 0),
      line,
    );
    final d = size.height / 2 * Curves.easeOutBack.transform(shown);
    canvas.drawPath(
      Path()
        ..moveTo(middle.dx, middle.dy - d)
        ..lineTo(middle.dx + d, middle.dy)
        ..lineTo(middle.dx, middle.dy + d)
        ..lineTo(middle.dx - d, middle.dy)
        ..close(),
      Paint()..color = rose,
    );
  }

  @override
  bool shouldRepaint(_FlourishPainter old) => old.shown != shown;
}
