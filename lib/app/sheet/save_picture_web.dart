import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'package:web/web.dart' as web;

const isPossible = true;

bool save(Uint8List picture, String name) {
  final blob = web.Blob(
    [picture.toJS].toJS,
    web.BlobPropertyBag(type: 'image/png'),
  );
  final at = web.URL.createObjectURL(blob);
  final link = web.HTMLAnchorElement()
    ..href = at
    ..download = name;
  web.document.body!.append(link);
  link
    ..click()
    ..remove();
  // Kept a while: the browser reads it after the press, not during it.
  Timer(const Duration(minutes: 1), () => web.URL.revokeObjectURL(at));
  return true;
}
