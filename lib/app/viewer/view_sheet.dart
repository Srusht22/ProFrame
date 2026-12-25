import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/dimensions/measurements.dart';
import '../../domain/dimensions/units.dart';
import '../../domain/model/design.dart';
import '../../domain/solid/camera.dart';
import '../../domain/text/names.dart';
import '../canvas/view_controls.dart';
import '../l10n/l10n.dart';
import '../l10n/latin_digits.dart';
import '../state/everything_shown.dart';
import '../state/workspace.dart';
import '../theme/app_theme.dart';
import 'angles_button.dart';
import 'view_mode.dart';
import 'view_mode_switch.dart';

/// The key of the choice of [p], wherever it is offered.
Key projectionKeyOf(Projection p) => ValueKey('camera-${p.name}');

/// Everything about how the model is looked at, on a phone: one sheet,
/// opened by one button beside the model, so that **nothing at all stands
/// over the design** on a screen with no room to spare.
///
/// The user's words, over a phone with five bars ringed: *I cannot see the
/// design because of those things.* What those bars held is all here, in
/// words. Choosing one puts the sheet away, so what was chosen is seen at
/// once.
class ViewSheet extends ConsumerWidget {
  /// The model framed from where [Camera] looks.
  final ValueChanged<Camera> onLook;
  final ValueChanged<Angle> onAngle;

  const ViewSheet({super.key, required this.onLook, required this.onAngle});

  static const buttonKey = ValueKey('view-sheet-button');
  static const groundKey = ValueKey('view-ground');

  static Future<void> open(
    BuildContext context, {
    required ValueChanged<Camera> onLook,
    required ValueChanged<Angle> onAngle,
  }) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: context.palette.surface,
    // Light, so the model is still seen behind it.
    barrierColor: Colors.black.withValues(alpha: 0.18),
    builder: (_) => ViewSheet(onLook: onLook, onAngle: onAngle),
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l = context.l10n;
    final state = ref.watch(workspaceProvider);
    final controller = ref.read(workspaceProvider.notifier);
    final everything = ref.watch(everythingShownProvider);
    final design = state.design;
    final camera = state.camera;
    final screen = MediaQuery.sizeOf(context);

    void choose(VoidCallback what) {
      Navigator.of(context).pop();
      what();
    }

    Widget group(List<Widget> choices) =>
        Wrap(spacing: 8, runSpacing: 8, children: choices);

    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: screen.height * 0.72),
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          18,
          0,
          18,
          18 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: SafeArea(
          top: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              _Heading(l.mvHow),
              group([
                for (final m in [
                  ...ViewMode.shown,
                  if (everything) ViewMode.wireframe,
                ])
                  _Choice(
                    key: ViewModeSwitch.keyOf(m),
                    icon: ViewModeSwitch.iconOf(m),
                    label: m.labelIn(l),
                    on: m == state.viewMode,
                    onTap: () => choose(() => controller.setViewMode(m)),
                  ),
              ]),
              _Heading(l.mvFrom),
              group([
                for (final a in Angle.of(design))
                  _Choice(
                    key: Angle.keyOf(a),
                    icon: a.icon,
                    label: a.labelIn(l),
                    on: a.isAt(camera),
                    onTap: () => choose(() => onAngle(a)),
                  ),
                if (everything)
                  for (final (label, view, icon) in [
                    (l.mdLeft, Camera.left, Icons.chevron_left),
                    (l.mdRight, Camera.right, Icons.chevron_right),
                    (l.mdTop, Camera.top, Icons.vertical_align_top),
                    (l.mdBottom, Camera.bottom, Icons.vertical_align_bottom),
                  ])
                    _Choice(
                      icon: icon,
                      label: label,
                      on: false,
                      onTap: () =>
                          choose(() => onLook(camera.lookingFrom(view))),
                    ),
              ]),
              const SizedBox(height: 16),
              const Divider(height: 1),
              const SizedBox(height: 14),
              group([
                for (final p in Projection.values)
                  _Choice(
                    key: projectionKeyOf(p),
                    icon: p == Projection.perspective
                        ? Icons.filter_center_focus
                        : Icons.grid_goldenratio,
                    label: p.labelIn(context.words),
                    on: p == camera.projection,
                    onTap: () => choose(() => controller.setProjection(p)),
                  ),
                if (everything)
                  _Choice(
                    key: groundKey,
                    icon: Icons.horizontal_rule,
                    label: l.mdGround,
                    on: state.groundPlane,
                    onTap: () => choose(
                      () => controller.setGroundPlane(!state.groundPlane),
                    ),
                  ),
                _Choice(
                  key: ViewControls.resetKey,
                  icon: Icons.restart_alt_rounded,
                  label: l.vcReset,
                  on: false,
                  onTap: () => choose(
                    () => onLook(
                      Camera.presentation.copyWith(
                        projection: camera.projection,
                      ),
                    ),
                  ),
                ),
              ]),
              const SizedBox(height: 14),
              Text(l.mvHint, style: Theme.of(context).textTheme.bodySmall),
              if (everything) ...[
                const SizedBox(height: 14),
                const Divider(height: 1),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 14,
                  runSpacing: 8,
                  children: [
                    SolidNumber(
                      label: l.mdDepth,
                      valueMm: design.depthMm,
                      onSet: controller.setDepth,
                    ),
                    if (design.frame case final frame?)
                      SolidNumber(
                        label: l.mdProfile,
                        valueMm: frame.profileMm,
                        known: Measurements.knowsKey(
                          design,
                          Measurements.profileKey,
                        ),
                        onSet: controller.setProfile,
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                Text(
                  l.mdBothDesign,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
                const SizedBox(height: 10),
                ModelReadout(state: state),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _Heading extends StatelessWidget {
  final String text;
  const _Heading(this.text);

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 14, bottom: 8),
    child: Text(
      text,
      style: Theme.of(context).textTheme.titleSmall
          ?.copyWith(fontWeight: FontWeight.w700),
    ),
  );
}

/// One of the choices: its mark and its name, tinted where it is chosen.
class _Choice extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool on;
  final VoidCallback onTap;

  const _Choice({
    super.key,
    required this.icon,
    required this.label,
    required this.on,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final colour = on ? palette.onBand : palette.ink;
    return Semantics(
      button: true,
      selected: on,
      child: Material(
        color: on ? palette.band : palette.primary.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    icon,
                    size: 18,
                    color: on ? palette.onBand : palette.primary,
                  ),
                  const SizedBox(width: 7),
                  Flexible(
                    child: Text(
                      label,
                      style: TextStyle(
                        fontFamily: AppTheme.fontFamily,
                        fontFamilyFallback: AppTheme.fontFallback,
                        fontSize: 13.5,
                        fontWeight: on ? FontWeight.w700 : FontWeight.w500,
                        color: colour,
                      ),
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

/// A small number field for a millimetre figure.
class SolidNumber extends StatefulWidget {
  final String label;
  final double valueMm;
  final ValueChanged<double> onSet;

  /// False for a size nobody has given: shown empty, as `?`, rather than as
  /// the sketch's guess.
  final bool known;

  const SolidNumber({
    super.key,
    required this.label,
    required this.valueMm,
    required this.onSet,
    this.known = true,
  });

  @override
  State<SolidNumber> createState() => _SolidNumberState();
}

class _SolidNumberState extends State<SolidNumber> {
  String get _shown => widget.known ? Units.format(widget.valueMm) : '';

  late final TextEditingController _field = TextEditingController(text: _shown);
  late final FocusNode _focus = FocusNode()
    ..addListener(() {
      if (!_focus.hasFocus) _commit();
    });

  @override
  void didUpdateWidget(SolidNumber old) {
    super.didUpdateWidget(old);
    if (!_focus.hasFocus &&
        ((widget.valueMm - old.valueMm).abs() > 0.05 ||
            widget.known != old.known)) {
      _field.text = _shown;
    }
  }

  @override
  void dispose() {
    _field.dispose();
    _focus.dispose();
    super.dispose();
  }

  void _commit() {
    final value = Units.parse(_field.text);
    if (value == null) {
      _field.text = _shown;
      return;
    }
    if (widget.known && (value - widget.valueMm).abs() < 0.05) return;
    widget.onSet(value);
  }

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Text(
        widget.label,
        style: TextStyle(
          fontFamily: AppTheme.fontFamily,
          fontFamilyFallback: AppTheme.fontFallback,
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
          color: context.palette.muted,
        ),
      ),
      const SizedBox(width: 7),
      SizedBox(
        width: 92,
        child: TextField(
          controller: _field,
          focusNode: _focus,
          keyboardType: const TextInputType.numberWithOptions(),
          inputFormatters: [
            const LatinDigits(),
            FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
          ],
          onSubmitted: (_) => _commit(),
          style: const TextStyle(
            fontFamily: AppTheme.fontFamily,
            fontFamilyFallback: AppTheme.fontFallback,
            fontSize: 13.5,
          ),
          decoration: const InputDecoration(
            hintText: '?',
            suffixText: Units.symbol,
            isDense: true,
            contentPadding: EdgeInsets.symmetric(horizontal: 10, vertical: 9),
          ),
        ),
      ),
    ],
  );
}

/// Where the view is, and how big the thing being looked at is.
class ModelReadout extends StatelessWidget {
  final WorkspaceState state;
  const ModelReadout({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    final design = state.design;
    final camera = state.camera;
    return DefaultTextStyle(
      style: TextStyle(
        fontFamily: AppTheme.fontFamily,
        fontFamilyFallback: AppTheme.fontFallback,
        fontSize: 11.5,
        color: context.palette.muted,
      ),
      child: Container(
        decoration: BoxDecoration(
          color: context.palette.surface.withValues(alpha: 0.86),
          borderRadius: BorderRadius.circular(8),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              context.figures(
                '${_given(design, design.widthMm, MeasureAxis.across)} × '
                '${_given(design, design.heightMm, MeasureAxis.down)} × '
                '${Units.label(design.depthMm)}',
              ),
            ),
            const SizedBox(height: 2),
            Text(
              context.l10n.mdCounts(
                design.sections.length,
                design.dividers.length,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              context.l10n.mdCamera(
                camera.yawDegrees.round(),
                camera.pitchDegrees.round(),
                camera.zoom.toStringAsFixed(2),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// [mm] as a bare figure where the user has given it, and `?` where not.
String _given(Design design, double mm, MeasureAxis axis) =>
    Measurements.knowsOverall(design, axis) ? Units.format(mm) : '?';
