import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../infrastructure/cloud/backend.dart';
import '../../infrastructure/cloud/owner_sync.dart';
import '../../infrastructure/room/kept_preferences.dart';
import 'cloud.dart';

/// How the owner's records stand against the backend's — or null where no
/// owner is signed in to one.
final syncStateProvider = Provider<SyncState?>((ref) {
  final state = ref.watch(ownerSyncProvider)?.state;
  if (state == null) return null;
  state.addListener(ref.invalidateSelf);
  ref.onDispose(() => state.removeListener(ref.invalidateSelf));
  return state.value;
});

/// Whether the device refused to keep something it has not kept since.
final saveTroubleProvider = Provider<bool>((ref) {
  final trouble = SaveTrouble.instance..addListener(ref.invalidateSelf);
  ref.onDispose(() => trouble.removeListener(ref.invalidateSelf));
  return trouble.isThere;
});

/// Keeps the device and the backend in step for as long as an owner is
/// signed in: what could not be sent is sent again, and what another device
/// changed is brought down — when the application is come back to, and every
/// [every] while it is being looked at. It shows nothing.
class OnlineKeeper extends ConsumerStatefulWidget {
  final Widget child;

  const OnlineKeeper({super.key, required this.child});

  /// How often the backend is asked whether anything changed. The question
  /// is a few letters, and only a change asks for more.
  static const every = Duration(seconds: 20);

  @override
  ConsumerState<OnlineKeeper> createState() => _OnlineKeeperState();
}

class _OnlineKeeperState extends ConsumerState<OnlineKeeper> {
  AppLifecycleListener? _life;
  Timer? _clock;
  bool _looking = true;

  void _keep(OwnerSync? sync) {
    _clock?.cancel();
    _life?.dispose();
    _clock = null;
    _life = null;
    if (sync == null) return;
    _life = AppLifecycleListener(
      onStateChange: (state) {
        _looking = state == AppLifecycleState.resumed;
        if (_looking) unawaited(_ask(sync));
      },
    );
    _clock = Timer.periodic(OnlineKeeper.every, (_) {
      if (_looking) unawaited(_ask(sync));
    });
  }

  Future<void> _ask(OwnerSync sync) async {
    try {
      await sync.pull();
    } on BackendError catch (e) {
      debugPrint('ProFrame: the backend could not be asked: ${e.code}');
    }
  }

  @override
  void initState() {
    super.initState();
    _keep(ref.read(ownerSyncProvider));
  }

  @override
  void dispose() {
    _keep(null);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(ownerSyncProvider, (_, sync) => _keep(sync));
    return widget.child;
  }
}
