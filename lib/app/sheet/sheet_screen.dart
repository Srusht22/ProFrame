import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/dimensions/measurements.dart';
import '../../domain/model/design.dart';
import '../../domain/pricing/default_factory_pricing.dart';
import '../../domain/pricing/price_list.dart';
import '../../domain/pricing/profile_selection.dart';
import '../../domain/solid/mesh_builder.dart';
import '../../domain/text/names.dart';
import '../canvas/cad_style.dart';
import '../canvas/view_controls.dart';
import '../l10n/l10n.dart';
import '../screens/app_menu.dart';
import '../screens/launch_screen.dart';
import '../state/pricing.dart';
import '../state/workspace.dart';
import '../theme/app_theme.dart';
import 'save_picture.dart';
import 'sheet_painter.dart';

/// The design set out on a sheet of paper, to look at, move in close to and
/// take away as a picture. Looking at it changes nothing.
class SheetScreen extends ConsumerStatefulWidget {
  final Design design;

  const SheetScreen({super.key, required this.design});

  static const saveKey = ValueKey('sheet-save');
  static const paperKey = ValueKey('sheet-paper');

  static Route<void> route(Design design) =>
      MaterialPageRoute<void>(builder: (_) => SheetScreen(design: design));

  /// Whether [png] is a picture of [size]: what its own header says.
  static bool isWhole(ByteData png, Size size) =>
      png.lengthInBytes > 24 &&
      png.getUint32(16) == size.width.round() &&
      png.getUint32(20) == size.height.round();

  /// What the sheet says of [design]: read from it, and from nothing else
  /// but who it is for and what the factory calls its colour.
  static SheetLettering letteringOf(
    BuildContext context,
    Design design, {
    required String? customer,
    required PriceList list,
  }) {
    final l = context.l10n;
    final words = context.words;
    final profile = ProfileSelection.of(design);
    final frame = design.frame!;
    final sized = Measurements.size(
      frame.outline.width,
      frame.outline.height,
      knowsWidth: Measurements.knowsOverall(design, MeasureAxis.across),
      knowsHeight: Measurements.knowsOverall(design, MeasureAxis.down),
    );
    final on = design.updatedAt;
    TextStyle written(String family, double size, Color colour) => TextStyle(
      fontFamily: family,
      fontSize: size,
      height: 1.3,
      color: colour,
    );
    return SheetLettering(
      elevation: l.shElevation,
      plan: l.shPlan,
      side: l.shSide,
      seenFrom: design.seenFrom == Face.inside
          ? l.shFromInside
          : l.shFromOutside,
      scale: l.shScale,
      notToScale: l.shNoScale,
      facts: [
        (label: l.shCustomer, value: customer ?? design.customer ?? '—'),
        (label: l.shDesign, value: design.shownName),
        (label: l.shType, value: design.kind.labelIn(words)),
        (label: l.shSize, value: sized),
        (label: l.labelMaterial, value: profile.materialNameIn(words)),
        (label: l.labelColour, value: profile.colourNameIn(words, list)),
        (
          label: l.shDate,
          value: '${on.day} ${shortMonth(l, on.month)} ${on.year}',
        ),
      ],
      maker: [
        (brandLines[0], written(brandFontFamily, 15, Cad.paper.heavy)),
        (
          brandLines[1],
          written(brandDisplayFamily, 40, const Color(0xFF013E37)),
        ),
        (brandLines[2], written(brandFontFamily, 17, Cad.paper.heavy)),
      ],
    );
  }

  @override
  ConsumerState<SheetScreen> createState() => _SheetScreenState();
}

class _SheetScreenState extends ConsumerState<SheetScreen> {
  final _view = TransformationController();
  bool _saving = false;

  /// The solid the sections are cut from, built once: the leaves shut.
  late final _mesh = MeshBuilder.build(widget.design);

  @override
  void dispose() {
    _view.dispose();
    super.dispose();
  }

  void _closer(double by, Size size) {
    final now = _view.value.getMaxScaleOnAxis();
    final factor = (now * by).clamp(1.0, 10.0) / now;
    if (factor == 1) return;
    final middle = size.center(Offset.zero);
    final next = Matrix4.identity()
      ..translateByDouble(middle.dx, middle.dy, 0, 1)
      ..scaleByDouble(factor, factor, 1, 1)
      ..translateByDouble(-middle.dx, -middle.dy, 0, 1)
      ..multiply(_view.value);
    // Never past the paper's own edges.
    final scale = next.getMaxScaleOnAxis();
    final at = next.getTranslation();
    next.setTranslationRaw(
      at.x.clamp(size.width * (1 - scale), 0.0),
      at.y.clamp(size.height * (1 - scale), 0.0),
      0,
    );
    _view.value = next;
  }

  Future<void> _save(SheetPainter painter) async {
    if (_saving) return;
    setState(() => _saving = true);
    final l = context.l10n;
    final say = ScaffoldMessenger.of(context);
    var saved = false;
    try {
      // Two dots to every one of the sheet's: sharp on A3 paper.
      const size = Size(3360, 2376);
      final recorder = ui.PictureRecorder();
      painter.paint(Canvas(recorder), size);
      final picture = recorder.endRecording();
      final image = await picture.toImage(
        size.width.round(),
        size.height.round(),
      );
      // The browser draws a picture on the same surface as the screen, so a
      // frame going by at that moment — the button's own ripple — leaves it
      // the size of the screen, with only a corner of the sheet in it. A
      // picture says its size, so it is asked again until it is the whole
      // sheet, once the screen is still.
      Uint8List? png;
      for (var i = 0; i < 12 && png == null; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 250));
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        if (data != null && SheetScreen.isWhole(data, size)) {
          png = data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
        }
      }
      image.dispose();
      picture.dispose();
      final name = widget.design.shownName
          .replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1F]'), ' ')
          .trim();
      saved = png != null && SavePicture.png(png, '$name.png');
    } on Object catch (error) {
      debugPrint('The sheet was not saved: $error');
    }
    if (!mounted) return;
    setState(() => _saving = false);
    say.showSnackBar(SnackBar(content: Text(saved ? l.shSaved : l.shNotSaved)));
  }

  @override
  Widget build(BuildContext context) {
    final design = widget.design;
    final id = design.customerId;
    final painter = SheetPainter(
      design: design,
      mesh: _mesh,
      words: context.words,
      lettering: SheetScreen.letteringOf(
        context,
        design,
        customer: id == null ? null : ref.watch(customerNameProvider(id)).value,
        list: ref.watch(priceListProvider).value ?? DefaultFactoryPricing.list,
      ),
    );
    return Scaffold(
      backgroundColor: context.palette.isDark
          ? const Color(0xFF1B1F23)
          : const Color(0xFFDFE3E3),
      appBar: AppNavBar(
        title: Text(context.l10n.shTitle),
        menu: false,
        actions: [
          if (SavePicture.isPossible)
            IconButton(
              key: SheetScreen.saveKey,
              tooltip: context.l10n.shSave,
              onPressed: _saving ? null : () => _save(painter),
              icon: const Icon(Icons.download_rounded),
            ),
          const SizedBox(width: 6),
        ],
      ),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final size = constraints.biggest;
          return Stack(
            children: [
              Positioned.fill(
                child: InteractiveViewer(
                  transformationController: _view,
                  minScale: 1,
                  maxScale: 10,
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Center(
                      child: AspectRatio(
                        aspectRatio: SheetPainter.paper.aspectRatio,
                        child: DecoratedBox(
                          decoration: const BoxDecoration(
                            boxShadow: [
                              BoxShadow(
                                color: Color(0x33000000),
                                blurRadius: 22,
                                offset: Offset(0, 8),
                              ),
                            ],
                          ),
                          child: CustomPaint(
                            key: SheetScreen.paperKey,
                            painter: painter,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              PositionedDirectional(
                end: 12,
                bottom: 12,
                child: ViewControls(
                  onIn: () => _closer(1.5, size),
                  onOut: () => _closer(1 / 1.5, size),
                  onFit: () => _view.value = Matrix4.identity(),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
