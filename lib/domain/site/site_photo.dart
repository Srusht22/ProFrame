import '../geometry/vec2.dart';

/// A photograph the user took of the place a design is for, and what they
/// marked on it.
///
/// **It is a picture of the place, and never of a door.** The design is
/// still only what the user drew: a photograph stands beside it, to
/// remember what is round the place and to write its sizes on, and nothing
/// is ever read out of the picture itself. What reaches the design is what
/// the user marked and typed — and only when they say so (`SiteToDesign`).
///
/// Every place on it is in the picture's own pixels, from its top left
/// corner, so nothing moves when it is shown at another size.
class SitePhoto {
  final String id;

  /// The design it is a photograph for.
  final String designId;
  final DateTime takenAt;

  /// The picture's own size, in pixels.
  final double width;
  final double height;

  /// Where the door or window goes, where the user has marked it.
  final SitePlace? place;

  /// Anything else they measured.
  final List<SiteLine> lines;
  final List<SiteNote> notes;

  const SitePhoto({
    required this.id,
    required this.designId,
    required this.takenAt,
    required this.width,
    required this.height,
    this.place,
    this.lines = const [],
    this.notes = const [],
  });

  SitePhoto copyWith({
    SitePlace? place,
    bool clearPlace = false,
    List<SiteLine>? lines,
    List<SiteNote>? notes,
  }) => SitePhoto(
    id: id,
    designId: designId,
    takenAt: takenAt,
    width: width,
    height: height,
    place: clearPlace ? null : place ?? this.place,
    lines: lines ?? this.lines,
    notes: notes ?? this.notes,
  );

  /// This photograph without the mark called [id].
  SitePhoto without(String id) => copyWith(
    clearPlace: id == SitePlace.id,
    lines: [
      for (final l in lines)
        if (l.id != id) l,
    ],
    notes: [
      for (final n in notes)
        if (n.id != id) n,
    ],
  );

  /// Every size the user gave across the place, in millimetres, each once
  /// and in the order they were marked; and every one down it.
  List<double> get widths => _given(level: true);
  List<double> get heights => _given(level: false);

  List<double> _given({required bool level}) {
    final found = <double>[];
    void add(double? mm) {
      if (mm != null && !found.any((f) => (f - mm).abs() < 0.5)) found.add(mm);
    }

    if (place case final at?) {
      for (final side in SiteSide.values) {
        if (side.isLevel == level) add(at.sizes[side]);
      }
    }
    for (final line in lines) {
      if (line.isLevel == level) add(line.valueMm);
    }
    return found;
  }

  Map<String, Object?> toJson() => {
    'id': id,
    'designId': designId,
    'takenAt': takenAt.toIso8601String(),
    'width': width,
    'height': height,
    if (place != null) 'place': place!.toJson(),
    'lines': [for (final l in lines) l.toJson()],
    'notes': [for (final n in notes) n.toJson()],
  };

  /// What [json] says, or null where it is not a photograph's record.
  static SitePhoto? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['id'], design = json['designId'];
    final width = _number(json['width']), height = _number(json['height']);
    if (id is! String || design is! String) return null;
    if (width == null || height == null || width <= 0 || height <= 0) {
      return null;
    }
    return SitePhoto(
      id: id,
      designId: design,
      takenAt: DateTime.tryParse('${json['takenAt']}') ?? DateTime(2000),
      width: width,
      height: height,
      place: SitePlace.fromJson(json['place']),
      lines: _each(json['lines'], SiteLine.fromJson),
      notes: _each(json['notes'], SiteNote.fromJson),
    );
  }

  static List<T> _each<T>(Object? list, T? Function(Object?) read) => [
    if (list is List)
      for (final entry in list) ?read(entry),
  ];
}

/// A side of the marked place, in the order its corners go round.
enum SiteSide {
  top(isLevel: true),
  right(isLevel: false),
  bottom(isLevel: true),
  left(isLevel: false);

  const SiteSide({required this.isLevel});

  /// Whether what it measures is a width.
  final bool isLevel;
}

/// The mark that says which way the door or window opens: the one the user
/// would draw on the sheet.
enum SiteOpening {
  left('<'),
  right('>'),
  up('^'),
  down('v');

  const SiteOpening(this.glyph);
  final String glyph;
}

/// Where the door or window goes in the picture: its four corners, as they
/// are seen — a photograph is taken at an angle, so they are seldom a
/// rectangle — the size of each side where it was given, and which way it
/// opens where that was said.
class SitePlace {
  /// There is one on a photograph.
  static const id = 'place';

  /// Top left, top right, bottom right, bottom left.
  final List<Vec2> corners;
  final Map<SiteSide, double> sizes;

  /// The mark the user would draw: which way it opens, or null.
  final SiteOpening? opens;

  const SitePlace({required this.corners, this.sizes = const {}, this.opens});

  /// The place between two opposite corners.
  factory SitePlace.between(Vec2 a, Vec2 b) {
    final left = a.x < b.x ? a.x : b.x, right = a.x < b.x ? b.x : a.x;
    final top = a.y < b.y ? a.y : b.y, bottom = a.y < b.y ? b.y : a.y;
    return SitePlace(
      corners: [
        Vec2(left, top),
        Vec2(right, top),
        Vec2(right, bottom),
        Vec2(left, bottom),
      ],
    );
  }

  /// The two ends of [side], in the picture.
  (Vec2, Vec2) ends(SiteSide side) =>
      (corners[side.index], corners[(side.index + 1) % 4]);

  /// How long the sides that way are in the picture, on average.
  double seen({required bool level}) {
    final both = SiteSide.values.where((s) => s.isLevel == level);
    return both
            .map((s) => ends(s).$1.distanceTo(ends(s).$2))
            .reduce((a, b) => a + b) /
        2;
  }

  Vec2 get middle => corners.reduce((a, b) => a + b) * 0.25;

  /// Whether the corners go round a shape with something in it and no side
  /// crossing another: what a design can be shown in.
  bool get isConvex {
    var turned = 0;
    for (var i = 0; i < 4; i++) {
      final a = corners[i], b = corners[(i + 1) % 4], c = corners[(i + 2) % 4];
      final cross = (b.x - a.x) * (c.y - b.y) - (b.y - a.y) * (c.x - b.x);
      if (cross.abs() < 1) return false;
      turned += cross > 0 ? 1 : -1;
    }
    return turned.abs() == 4;
  }

  SitePlace copyWith({
    List<Vec2>? corners,
    Map<SiteSide, double>? sizes,
    SiteOpening? opens,
    bool clearOpens = false,
  }) => SitePlace(
    corners: corners ?? this.corners,
    sizes: sizes ?? this.sizes,
    opens: clearOpens ? null : opens ?? this.opens,
  );

  /// This place with [side] [mm] long, or not measured where [mm] is null.
  SitePlace sized(SiteSide side, double? mm) => copyWith(
    sizes: {
      for (final entry in sizes.entries)
        if (entry.key != side) entry.key: entry.value,
      side: ?mm,
    },
  );

  Map<String, Object?> toJson() => {
    'corners': [
      for (final c in corners) [c.x, c.y],
    ],
    'sizes': {for (final e in sizes.entries) e.key.name: e.value},
    if (opens != null) 'opens': opens!.name,
  };

  static SitePlace? fromJson(Object? json) {
    if (json is! Map) return null;
    final corners = SitePhoto._each(json['corners'], _point);
    if (corners.length != 4) return null;
    final sizes = json['sizes'];
    return SitePlace(
      corners: corners,
      sizes: {
        if (sizes is Map)
          for (final side in SiteSide.values) side: ?_size(sizes[side.name]),
      },
      opens: SiteOpening.values
          .where((g) => g.name == json['opens'])
          .firstOrNull,
    );
  }
}

/// A line the user drew on the picture to measure something, and its size
/// once they gave it.
class SiteLine {
  final String id;
  final Vec2 a;
  final Vec2 b;
  final double? valueMm;

  const SiteLine({
    required this.id,
    required this.a,
    required this.b,
    this.valueMm,
  });

  /// Whether it runs more across the picture than down it, so what it
  /// measures is a width.
  bool get isLevel => (b.x - a.x).abs() >= (b.y - a.y).abs();

  SiteLine copyWith({
    Vec2? a,
    Vec2? b,
    double? valueMm,
    bool clearValue = false,
  }) => SiteLine(
    id: id,
    a: a ?? this.a,
    b: b ?? this.b,
    valueMm: clearValue ? null : valueMm ?? this.valueMm,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'a': [a.x, a.y],
    'b': [b.x, b.y],
    if (valueMm != null) 'mm': valueMm,
  };

  static SiteLine? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['id'], a = _point(json['a']), b = _point(json['b']);
    if (id is! String || a == null || b == null) return null;
    return SiteLine(id: id, a: a, b: b, valueMm: _size(json['mm']));
  }
}

/// Something written on the picture: a socket, a pipe, a step.
class SiteNote {
  final String id;
  final Vec2 at;
  final String text;

  const SiteNote({required this.id, required this.at, required this.text});

  SiteNote copyWith({Vec2? at, String? text}) =>
      SiteNote(id: id, at: at ?? this.at, text: text ?? this.text);

  Map<String, Object?> toJson() => {
    'id': id,
    'at': [at.x, at.y],
    'text': text,
  };

  static SiteNote? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['id'], at = _point(json['at']), text = json['text'];
    if (id is! String || at == null || text is! String) return null;
    return SiteNote(id: id, at: at, text: text);
  }
}

double? _number(Object? value) =>
    value is num && value.isFinite ? value.toDouble() : null;

/// A size kept, where it is one.
double? _size(Object? value) {
  final mm = _number(value);
  return mm != null && mm > 0 ? mm : null;
}

Vec2? _point(Object? value) {
  if (value is! List || value.length != 2) return null;
  final x = _number(value[0]), y = _number(value[1]);
  return x == null || y == null ? null : Vec2(x, y);
}
