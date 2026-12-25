import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'app/app.dart';
import 'app/screens/launch_screen.dart';
import 'app/state/language.dart';
import 'app/state/welcome.dart';
import 'infrastructure/room/device_room.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Before anything is read: where the device keeps its records.
  await openDeviceRoom();
  // The language is read before the first frame, so the application opens
  // in it rather than in English for a moment.
  final (language, welcomed) = await (Language.read(), Welcomed.read()).wait;
  runApp(
    ProviderScope(
      overrides: [
        savedLanguageProvider.overrideWithValue(language),
        savedWelcomedProvider.overrideWithValue(welcomed),
        launchLengthProvider.overrideWithValue(
          welcomed ? LaunchScreen.again : LaunchScreen.duration,
        ),
      ],
      child: const ProFrameApp(),
    ),
  );
}
