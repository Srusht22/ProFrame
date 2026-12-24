import 'dart:js_interop';

import 'package:flutter/widgets.dart';

@JS('takeMarkAway')
external JSFunction? get _takeMarkAway;

bool get isThere => _takeMarkAway != null;

Future<void> takeOver() async {
  await WidgetsBinding.instance.waitUntilFirstFrameRasterized.timeout(
    const Duration(seconds: 6),
    onTimeout: () {},
  );
  _takeMarkAway?.callAsFunction();
}
