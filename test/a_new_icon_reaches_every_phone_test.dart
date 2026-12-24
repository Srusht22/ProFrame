import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

// Flutter cuts the icon font down to the icons a version uses and always
// calls it by one name, and phones keep fonts for a day and more. The three
// lines of the button to a customer's other designs were new in a version,
// and the user's phone, with the last version's font, had nothing to draw:
// *nothing like that is appear?* So the build names the font after what is
// in it (`tool/stamp_icon_font.sh`).

void main() {
  /// A web build with [font] as its icons, stamped: the font's address.
  String stamped(List<int> font) {
    final web = Directory.systemTemp.createTempSync('proframe-web');
    addTearDown(() => web.deleteSync(recursive: true));
    final fonts = Directory('${web.path}/assets/fonts')
      ..createSync(recursive: true);
    File('${fonts.path}/MaterialIcons-Regular.otf').writeAsBytesSync(font);
    final manifest = File('${web.path}/assets/FontManifest.json')
      ..writeAsStringSync(
        '[{"family":"MaterialIcons","fonts":[{"asset":'
        '"fonts/MaterialIcons-Regular.otf"}]},{"family":"Noto Sans",'
        '"fonts":[{"asset":"assets/fonts/NotoSans-Regular.ttf"}]}]',
      );
    final run = Process.runSync('bash', ['tool/stamp_icon_font.sh', web.path]);
    expect(run.exitCode, 0, reason: '${run.stderr}');
    final read = jsonDecode(manifest.readAsStringSync()) as List;
    String of(int i) =>
        (((read[i] as Map)['fonts'] as List).first as Map)['asset'] as String;
    // The font is where the manifest says, whole, and the others untouched.
    expect(File('${web.path}/assets/${of(0)}').readAsBytesSync(), font);
    expect(of(1), 'assets/fonts/NotoSans-Regular.ttf');
    return of(0);
  }

  test('a font with other icons in it has another address, and the same '
      'font the same one', () {
    final before = stamped([1, 2, 3]);
    final after = stamped([1, 2, 3, 4]);
    expect(before, isNot('fonts/MaterialIcons-Regular.otf'));
    expect(after, isNot(before));
    expect(stamped([1, 2, 3]), before);
  });

  test('the site is built that way', () {
    final build = File('vercel-build.sh').readAsStringSync();
    expect(
      build.indexOf('tool/stamp_icon_font.sh build/web'),
      greaterThan(build.indexOf('flutter build web')),
    );
  });
}
