import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Whether somebody has been past the welcome page on this device, read
/// before the first frame where `main` could read it. True where nobody has
/// said: only a device known to be new is shown it.
final savedWelcomedProvider = Provider<bool>((ref) => true);

/// Whether the welcome page has been passed. It is shown the first time the
/// application is opened and not again, except from the account menu.
///
/// It says nothing about who may do what: with accounts, passing it leads to
/// signing in and nowhere else (`AccountGate`).
final welcomedProvider = NotifierProvider<Welcomed, bool>(Welcomed.new);

class Welcomed extends Notifier<bool> {
  static const key = 'proframe.welcomed';

  static Future<bool> read() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getBool(key) ?? false;
    } on Object {
      return true;
    }
  }

  @override
  bool build() => ref.watch(savedWelcomedProvider);

  /// Past it, now and the next time.
  Future<void> pass() async {
    state = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(key, true);
    } on Object catch (e) {
      debugPrint('ProFrame: the welcome could not be remembered: $e');
    }
  }
}
