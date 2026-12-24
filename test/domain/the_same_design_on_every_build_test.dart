import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:proframe/domain/model/steady_json.dart';

/// What a browser running the JavaScript build kept has to mean the same to
/// the WebAssembly one: a completed design still completed, a calculated
/// price still current.
void main() {
  test('a whole number is written one way, however it is held', () {
    expect(steadyJson({'w': 100.0, 'h': 72.5}), '{"w":100,"h":72.5}');
    expect(steadyJson({'w': 100, 'h': 72.5}), '{"w":100,"h":72.5}');
    expect(
      steadyJson([
        1.0,
        [
          {'a': -3.0},
        ],
      ]),
      '[1,[{"a":-3}]]',
    );
  });

  test('nothing else is changed by it', () {
    final value = {
      's': '100.0',
      'n': null,
      'b': true,
      'small': 1e-7,
      'far': 1e21,
      'list': <Object?>[],
    };
    expect(steadyJson(value), jsonEncode(value));
    expect(steadyJson(-0.0), jsonEncode(-0.0));
  });
}
