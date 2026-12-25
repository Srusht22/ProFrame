import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../infrastructure/room/kept_preferences.dart';
import '../l10n/l10n.dart';
import '../state/cloud.dart';
import '../state/kept_online.dart';
import '../theme/app_theme.dart';

/// What the user has to know about their work being kept, across the top of
/// every page — and nothing at all while everything is.
///
/// Work was once lost quietly: the device was full, the design was not kept,
/// and nobody was told. So whatever stops a change being kept is said here,
/// wherever the user is, for as long as it is true:
///
/// - the device did not keep it — the one thing worth stopping for;
/// - it is on the device and has not reached the backend yet;
/// - one design was changed on two devices, and both were kept.
class KeepingStrip extends ConsumerStatefulWidget {
  final Widget child;

  const KeepingStrip({super.key, required this.child});

  static const notKeptKey = ValueKey('strip-not-kept');
  static const waitingKey = ValueKey('strip-waiting');
  static const clashKey = ValueKey('strip-clash');
  static const buttonKey = ValueKey('strip-button');

  @override
  ConsumerState<KeepingStrip> createState() => _KeepingStripState();
}

class _KeepingStripState extends ConsumerState<KeepingStrip> {
  bool _busy = false;

  Future<void> _during(Future<void> Function() work) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await work();
    } on Object catch (e) {
      debugPrint('ProFrame: trying again did not work: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final sync = ref.watch(syncStateProvider);
    final clash = ref.watch(clashProvider);
    final p = context.palette;
    final _Said? said;
    if (ref.watch(saveTroubleProvider)) {
      said = _Said(
        key: KeepingStrip.notKeptKey,
        icon: Icons.warning_amber_rounded,
        text: l.kpNotKept,
        ground: Theme.of(context).colorScheme.error,
        ink: Theme.of(context).colorScheme.onError,
        button: l.kpTryAgain,
        onPressed: () => _during(SaveTrouble.instance.retry),
      );
    } else if (clash != null) {
      said = _Said(
        key: KeepingStrip.clashKey,
        icon: Icons.devices_outlined,
        text: l.kpClash(clash.name, clash.keptAs),
        ground: p.notice,
        ink: p.onNotice,
        button: l.fwOk,
        onPressed: () => ref.read(clashProvider.notifier).seen(),
      );
    } else if (sync != null && !sync.isDone && sync.problem != 'conflict') {
      said = _Said(
        key: KeepingStrip.waitingKey,
        icon: Icons.cloud_off_outlined,
        text: sync.problem == 'network'
            ? l.kpOffline(sync.waiting)
            : l.kpNotOnline(sync.waiting),
        ground: p.notice,
        ink: p.onNotice,
        button: l.kpTryAgain,
        onPressed: () =>
            _during(() async => ref.read(ownerSyncProvider)?.push()),
      );
    } else {
      said = null;
    }
    // The page keeps its place in the tree either way, so nothing on it is
    // lost when the strip comes or goes. It is laid first and the strip over
    // it, from the foot up: a page hides from a screen reader whatever was
    // painted before it, and this has to be heard.
    return Column(
      verticalDirection: VerticalDirection.up,
      children: [
        Expanded(
          child: MediaQuery.removePadding(
            context: context,
            removeTop: said != null,
            child: widget.child,
          ),
        ),
        ?said?.build(context, busy: _busy),
      ],
    );
  }
}

class _Said {
  final Key key;
  final IconData icon;
  final String text;
  final Color ground;
  final Color ink;
  final String button;
  final VoidCallback onPressed;

  const _Said({
    required this.key,
    required this.icon,
    required this.text,
    required this.ground,
    required this.ink,
    required this.button,
    required this.onPressed,
  });

  Widget build(BuildContext context, {required bool busy}) => Material(
    key: key,
    color: ground,
    child: SafeArea(
      bottom: false,
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(14, 6, 6, 6),
        child: Semantics(
          container: true,
          explicitChildNodes: true,
          liveRegion: true,
          child: Row(
            children: [
              Icon(icon, size: 20, color: ink),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  text,
                  style: TextStyle(
                    color: ink,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    height: 1.3,
                  ),
                ),
              ),
              TextButton(
                key: KeepingStrip.buttonKey,
                onPressed: busy ? null : onPressed,
                style: TextButton.styleFrom(
                  foregroundColor: ink,
                  minimumSize: const Size(48, 44),
                ),
                child: Text(button),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
