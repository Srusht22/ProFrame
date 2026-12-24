import 'dart:math' as math;

import 'package:flutter/animation.dart';

import '../../domain/geometry/polygon.dart';
import '../../domain/geometry/vec2.dart';
import '../../domain/model/design.dart';
import '../../domain/model/design_geometry.dart';
import '../../domain/solid/mesh.dart';
import '../../domain/solid/mesh_builder.dart';

/// A design being put together, a part at a time, and then opened.
///
/// The parts are the design's own, from the solid the 3D view builds: each
/// side of the frame, each bar, each side of a sash, each pane, each hinge
/// and handle. Nothing is built for the show; a part is only somewhere else
/// before its turn comes, and it travels the way it would be fitted — the
/// frame's sides in from their own sides until the corners meet, a bar along
/// its own length, glass and panels in from the front, the ironmongery last
/// — slowing over the last few centimetres so each is seen to connect.
///
/// [at] is a function of the moment alone, so the same moment is always the
/// same picture and the end is the design exactly as the solid builds it.
class Assembly {
  final Design design;

  /// Built, and shut.
  final Mesh shut;

  /// How far its leaves stand open once it is finished.
  final double openTo;

  final List<_Piece> _pieces;

  Assembly._(this.design, this.shut, this.openTo, this._pieces);

  /// The pen drawing the design, on the sheet the frame then stands on.
  static const drawing = Interval(0, 0.2, curve: Curves.easeInOut);

  /// The parts coming together.
  static const joining = Interval(0.14, 0.74);

  /// The leaves opening.
  static const opening = Interval(0.76, 1, curve: Curves.easeInOutCubic);

  /// How many parts it is put together from.
  int get pieces => _pieces.length;

  factory Assembly.of(Design design, {double openTo = 0.62}) {
    final mesh = MeshBuilder.build(design);
    final geometry = DesignGeometry.of(design);
    final far = mesh.span * 0.85;

    final order = <String, List<Facet>>{};
    for (final facet in mesh.facets) {
      order.putIfAbsent(_keyOf(design, geometry, facet), () => []).add(facet);
    }
    final pieces = [
      for (final MapEntry(:key, :value) in order.entries)
        _Piece(
          value,
          rank: _rankOf(value.first),
          from: _fromOf(design, geometry, key, value, far),
        ),
    ]..sort((a, b) => a.rank.compareTo(b.rank));

    // Each sets off a little after the one before and they overlap, so
    // something is always arriving; the first ranks, being fewer and bigger,
    // are not hurried by the ironmongery's count.
    final n = pieces.length;
    for (final (i, piece) in pieces.indexed) {
      final start = n <= 1 ? 0.0 : (i / (n - 1)) * (1 - _Piece.takes);
      piece.start = start;
    }
    return Assembly._(design, mesh, openTo, pieces);
  }

  /// The model at [t], 0 to 1, of the whole.
  Mesh at(double t) {
    final open = opening.transform(t);
    if (open > 0) {
      return open >= 1 && openTo == 0
          ? shut
          : MeshBuilder.build(design, openFraction: open * openTo);
    }
    final joined = joining.transform(t);
    if (joined >= 1) return shut;
    return Mesh([for (final piece in _pieces) ...piece.at(joined)]);
  }

  /// How much of the pen's drawing is there at [t], and how strongly: it
  /// fades as the frame closes over it.
  (double drawn, double strength) pen(double t) {
    final fade = const Interval(0.34, 0.52).transform(t);
    return (drawing.transform(t), 1 - fade);
  }

  static int _rankOf(Facet f) => switch (f.role) {
    FacetRole.frame => 0,
    FacetRole.bar => 1,
    FacetRole.sash => 2,
    FacetRole.panel => 3,
    FacetRole.glazing => 3,
    FacetRole.bead => 4,
    FacetRole.hardware => 5,
  };

  static Polygon? _ringOf(Design design, DesignGeometry geometry, Facet f) {
    if (f.role == FacetRole.frame) return design.frame?.outline;
    if (f.role != FacetRole.sash) return null;
    final section = design.sectionById(
      design.sectionHolding(f.elementId) ?? f.elementId,
    );
    return section == null ? null : geometry.leafOuter(section);
  }

  /// Which side of [ring] a facet is part of: the edge nearest its middle.
  static int _sideOf(Polygon ring, Facet f) {
    var x = 0.0, y = 0.0;
    for (final c in f.corners) {
      x += c.x / f.corners.length;
      y += c.y / f.corners.length;
    }
    final at = Vec2(x, y);
    var best = 0;
    var least = double.infinity;
    final edges = ring.edges;
    for (var i = 0; i < edges.length; i++) {
      final d = edges[i].distanceTo(at);
      if (d < least) {
        least = d;
        best = i;
      }
    }
    return best;
  }

  static String _keyOf(Design design, DesignGeometry geometry, Facet f) {
    final ring = _ringOf(design, geometry, f);
    // A sealed unit's glass, the seal round it and a panel are one thing to
    // carry; a bead is fitted after them.
    final what = switch (f.role) {
      FacetRole.panel => FacetRole.glazing.name,
      final role => role.name,
    };
    return ring == null
        ? '$what ${f.elementId}'
        : '$what ${f.elementId} ${_sideOf(ring, f)}';
  }

  static Vec3 _fromOf(
    Design design,
    DesignGeometry geometry,
    String key,
    List<Facet> facets,
    double far,
  ) {
    final f = facets.first;
    final ring = _ringOf(design, geometry, f);
    if (ring != null) {
      // Out from its own side.
      final edge = ring.edges[_sideOf(ring, f)];
      final n = edge.unit.perpendicular;
      final out = ring.contains(edge.midpoint + n * 2) ? n * -1 : n;
      final reach = f.role == FacetRole.frame ? far : far * 0.55;
      return Vec3(
        out.x * reach,
        out.y * reach,
        f.role == FacetRole.frame ? 0 : far * 0.3,
      );
    }
    switch (f.role) {
      case FacetRole.bar:
        final bar = design.dividerById(f.elementId);
        if (bar == null) return Vec3(0, -far, 0);
        final u = bar.segment.unit;
        // An upright down from above, anything else in along itself.
        if (u.y.abs() > u.x.abs()) return Vec3(0, -far, 0);
        return Vec3(far * (u.x < 0 ? -1 : 1), 0, 0);
      case FacetRole.panel:
      case FacetRole.glazing:
      case FacetRole.bead:
        return Vec3(0, -far * 0.12, far * 0.6);
      case FacetRole.hardware:
        return Vec3(0, 0, far * 0.45);
      case FacetRole.frame:
      case FacetRole.sash:
        return Vec3(0, 0, far);
    }
  }
}

/// One part, and where it comes from.
class _Piece {
  final List<Facet> facets;
  final int rank;
  final Vec3 from;

  /// When it sets off, of the whole joining.
  double start = 0;

  _Piece(this.facets, {required this.rank, required this.from});

  /// How much of the joining one part's journey takes.
  static const takes = 0.3;

  /// Quick from a distance, then slower and slower as it comes home.
  static double _home(double t) => 1 - math.pow(1 - t, 4).toDouble();

  Iterable<Facet> at(double joined) {
    final t = ((joined - start) / takes).clamp(0.0, 1.0);
    if (t <= 0) return const [];
    if (t >= 1) return facets;
    final off = from * (1 - _home(t));
    return facets.map((f) => f.moved(off));
  }
}
