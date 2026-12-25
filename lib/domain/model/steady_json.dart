import 'dart:convert';

/// [value] as JSON text that is the same however the application was built.
///
/// A whole number held as a double is written `100` by a build compiled to
/// JavaScript and `100.0` by every other, so text compared or fingerprinted
/// would say a design had changed when only the build had. Here it is always
/// `100`, which is also how everything kept so far was written.
String steadyJson(Object? value) => jsonEncode(_steady(value));

Object? _steady(Object? value) => switch (value) {
  final double d
      when d.isFinite &&
          d == d.truncateToDouble() &&
          d.abs() < 9007199254740992 &&
          !(d == 0 && d.isNegative) =>
    d.toInt(),
  final Map<Object?, Object?> map => {
    for (final MapEntry(:key, :value) in map.entries) '$key': _steady(value),
  },
  final List<Object?> list => [for (final v in list) _steady(v)],
  _ => value,
};
