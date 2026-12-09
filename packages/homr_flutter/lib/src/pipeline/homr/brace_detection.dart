import 'dart:math' as math;
import 'dart:typed_data';

import 'bounding_boxes.dart';
import 'staff_detection.dart';

/// Port of homr 0.6.2's brace_dot_detection.py and MultiStaff grand-staff
/// merge: staves joined on the page (by a brace, a bracket, or bar lines that
/// run through both) are read together.
///
/// homr links two neighbouring staves when a tall, thin mark in the symbol
/// mask touches both of them. It checks three kinds of contact (at bar
/// lines, at clefs, at the lines); this port has only the last, the only one
/// that needs no symbols assigned to staves, and the one that linked every
/// system of a two-violin page ("I Love the Mountains", 2026-12-08: the
/// lines test fired 6 times per system, the other two never).
///
/// Linked staves are then paired blindly, 0&1, 2&3, …, with an odd one out
/// kept single at the top (homr 0.6.2 `MultiStaff.create_grandstaffs`).
/// Later homr scores each brace against each pair instead; for the two-staff
/// systems the transformer can read, both give the same pairs.

/// One unit the transformer reads: a single staff, or two staves merged into
/// one 10-line [staff] (homr's grandstaff), whose notes it tags upper/lower.
class StaffGroup {
  /// The printed staves, top first: one, or two for a grand staff.
  final List<Staff> staves;

  /// What the transformer reads: [staves] itself, or their merge.
  final Staff staff;

  StaffGroup._(this.staves, this.staff);

  factory StaffGroup.single(Staff s) => StaffGroup._([s], s);

  factory StaffGroup.pair(Staff upper, Staff lower) =>
      StaffGroup._([upper, lower], mergeStaves(upper, lower));

  bool get isGrandStaff => staves.length == 2;
}

/// homr Staff.merge: the grid points both staves have at the same (rounded)
/// x, each with the two staves' lines together (10 sorted y values) and the
/// mean of their angles.
Staff mergeStaves(Staff a, Staff b) {
  final gridB = {for (final p in b.grid) p.x.round(): p};
  final merged = <StaffPoint>[];
  final seen = <int>{};
  final gridA = [...a.grid]..sort((p, q) => p.x.compareTo(q.x));
  for (final p in gridA) {
    final x = p.x.round();
    final q = gridB[x];
    if (q == null || !seen.add(x)) continue;
    merged.add(StaffPoint(p.x, [...p.y, ...q.y]..sort(), (p.angle + q.angle) / 2));
  }
  return Staff(merged);
}

/// homr Staff.get_at: the grid point nearest [x], if within
/// staff_position_tolerance (50 px).
StaffPoint? _staffAt(Staff s, double x) {
  StaffPoint? best;
  var bestD = double.infinity;
  for (final p in s.grid) {
    final d = (p.x - x).abs();
    if (d < bestD) {
      bestD = d;
      best = p;
    }
  }
  return bestD > 50 ? null : best;
}

double _yDistanceTo(Staff s, double x, double y) {
  final p = _staffAt(s, x);
  if (p == null) return 1e10;
  return p.y.map((v) => (v - y).abs()).reduce(math.min);
}

// ---------------------------------------------------------------------------
// prepare_brace_dot_image
// ---------------------------------------------------------------------------

/// cv2.getStructuringElement(MORPH_ELLIPSE, (5, 35)), as each row's
/// half-width (OpenCV's own kernel: rows of 1, 3 and 5 ones).
const List<int> _ellipse5x35HalfWidths = [
  0, 1, 1, 1, 1, 1, //
  2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, 2, //
  1, 1, 1, 1, 1, 0,
];

/// homr prepare_brace_dot_image: the symbol mask minus the (strengthened)
/// staff mask, eroded with a 1×5 vertical element (drops anything under 5 px
/// tall, such as what is left of horizontal lines) and dilated with a 5×35
/// ellipse. Inputs are 0/non-zero; output is 0/1.
Uint8List prepareBraceDotImage(
    Uint8List symbols, Uint8List staff, int width, int height) {
  final sub = Uint8List(width * height);
  for (var i = 0; i < sub.length; i++) {
    if (symbols[i] != 0 && staff[i] == 0) sub[i] = 1;
  }
  return dilateByRowHalfWidths(
      _erodeVertical(sub, width, height, 2), width, height, _ellipse5x35HalfWidths);
}

/// cv2.erode with a 1×(2r+1) vertical element. As in OpenCV, pixels beyond
/// the image count as set, so the border does not erode.
Uint8List _erodeVertical(Uint8List m, int width, int height, int r) {
  final out = Uint8List(width * height);
  for (var x = 0; x < width; x++) {
    // Length of the run of set pixels ending at each y, top-down, and the
    // run starting at each y, bottom-up.
    final down = Int32List(height), up = Int32List(height);
    var run = 0;
    for (var y = 0; y < height; y++) {
      run = m[y * width + x] != 0 ? run + 1 : 0;
      down[y] = run;
    }
    run = 0;
    for (var y = height - 1; y >= 0; y--) {
      run = m[y * width + x] != 0 ? run + 1 : 0;
      up[y] = run;
    }
    for (var y = 0; y < height; y++) {
      if (m[y * width + x] == 0) continue;
      final needUp = math.min(r, y) + 1; // rows y-r..y inside the image
      final needDown = math.min(r, height - 1 - y) + 1;
      if (down[y] >= needUp && up[y] >= needDown) out[y * width + x] = 1;
    }
  }
  return out;
}

/// Binary dilation with a symmetric, convex kernel given as each row's
/// half-width ([halfWidths], centre row in the middle). Exact, and linear
/// per distinct width: a pixel is set if, for some width w, the horizontal
/// w-dilation is set within the run of rows whose half-width is ≥ w.
Uint8List dilateByRowHalfWidths(
    Uint8List m, int width, int height, List<int> halfWidths) {
  final out = Uint8List(width * height);
  final cy = halfWidths.length ~/ 2;
  final widths = halfWidths.toSet().toList()..sort();
  for (final w in widths) {
    // Rows (as offsets from the centre) with half-width ≥ w: contiguous for
    // a convex kernel.
    final rows = [
      for (var i = 0; i < halfWidths.length; i++)
        if (halfWidths[i] >= w) i - cy
    ];
    final dyMin = rows.first, dyMax = rows.last;
    // Horizontal dilation by w.
    final h = Uint8List(width * height);
    for (var y = 0; y < height; y++) {
      final row = y * width;
      var last = -1 << 30; // x of the last set pixel
      for (var x = 0; x < width; x++) {
        if (m[row + x] != 0) last = x;
        if (x - last <= w) h[row + x] = 1;
      }
      last = 1 << 30;
      for (var x = width - 1; x >= 0; x--) {
        if (m[row + x] != 0) last = x;
        if (last - x <= w) h[row + x] = 1;
      }
    }
    // Vertical: out[y] |= any h[y - dy] for dy in [dyMin, dyMax], i.e. a
    // set source row within y-dyMax..y-dyMin.
    // Sliding count of set rows in [y - dyMax, y - dyMin], per column.
    for (var x = 0; x < width; x++) {
      var count = 0;
      final lo = -dyMax, hi = -dyMin; // source row offsets from y
      for (var y = lo; y <= hi; y++) {
        if (y >= 0 && y < height && h[y * width + x] != 0) count++;
      }
      for (var y = 0; y < height; y++) {
        if (count > 0) out[y * width + x] = 1;
        final leaving = y + lo, entering = y + hi + 1;
        if (leaving >= 0 && leaving < height && h[leaving * width + x] != 0) count--;
        if (entering >= 0 && entering < height && h[entering * width + x] != 0) count++;
      }
    }
  }
  return out;
}

// ---------------------------------------------------------------------------
// find_braces_brackets_and_grand_staff_lines
// ---------------------------------------------------------------------------

/// homr _filter_for_tall_elements: at least 2 units tall and under 3 wide by
/// the first staff's unit, then at least 4 units tall by the nearest staff's.
List<HRotBox> _filterTall(List<HRotBox> marks, List<Staff> staves) {
  final rough = staves.first.averageUnitSize;
  final result = <HRotBox>[];
  for (final m in marks) {
    if (!(m.h > 2 * rough && m.w < 3 * rough)) continue;
    var closest = staves.first;
    var best = double.infinity;
    for (final s in staves) {
      final d = _yDistanceTo(s, m.cx, m.cy);
      if (d < best) {
        best = d;
        closest = s;
      }
    }
    if (m.h > 4 * closest.averageUnitSize) result.add(m);
  }
  return result;
}

bool _insideConvex(List<List<double>> poly, double px, double py) {
  bool? positive;
  for (var i = 0; i < poly.length; i++) {
    final a = poly[i], b = poly[(i + 1) % poly.length];
    final cross = (b[0] - a[0]) * (py - a[1]) - (b[1] - a[1]) * (px - a[0]);
    if (cross.abs() < 1e-9) continue;
    positive ??= cross > 0;
    if ((cross > 0) != positive) return false;
  }
  return true;
}

/// homr: [mark], thickened, overlaps a staff column — the zero-width box
/// from its top line to its bottom line. A point inside a zero-width box is
/// one on it, so (as cv2.pointPolygonTest) only the column's ends inside the
/// mark count, or one of the mark's corners on the column.
bool _touchesColumn(HRotBox mark, StaffPoint p) {
  final x = p.x.truncateToDouble();
  final y0 = p.y.first.truncateToDouble(), y1 = p.y.last.truncateToDouble();
  final poly = mark.polygon;
  if (_insideConvex(poly, x, y0) || _insideConvex(poly, x, y1)) return true;
  for (final c in poly) {
    if ((c[0] - x).abs() < 1e-9 && c[1] >= y0 && c[1] <= y1) return true;
  }
  return false;
}

/// homr _get_connections_between_staffs_at_lines: marks that, thickened by
/// 2 units of [a], touch both staves' columns at the mark's x.
int _connectionsAtLines(Staff a, Staff b, List<HRotBox> marks) {
  var n = 0;
  final thicken = (a.averageUnitSize * 2).round();
  for (final m in marks) {
    final pa = _staffAt(a, m.cx), pb = _staffAt(b, m.cx);
    if (pa == null || pb == null) continue;
    final thick = m.makeBoxThicker(thicken);
    if (_touchesColumn(thick, pa) && _touchesColumn(thick, pb)) n++;
  }
  return n;
}

/// homr find_braces_brackets_and_grand_staff_lines + create_grandstaffs, for
/// [staves] sorted top to bottom, with [braceDot] the boxes of
/// [prepareBraceDotImage]'s output.
List<StaffGroup> groupStaves(List<Staff> staves, List<HRotBox> braceDot) {
  if (staves.isEmpty) return [];
  final marks = _filterTall(braceDot, staves);
  // linked[i]: staff i is linked to staff i+1.
  final linked = [
    for (var i = 0; i + 1 < staves.length; i++)
      _connectionsAtLines(staves[i], staves[i + 1], marks) >= 1
  ];
  // Runs of linked staves form one MultiStaff each.
  final groups = <StaffGroup>[];
  var start = 0;
  for (var i = 0; i < staves.length; i++) {
    final endsRun = i == staves.length - 1 || !linked[i];
    if (!endsRun) continue;
    final run = staves.sublist(start, i + 1);
    var j = 0;
    if (run.length > 1 && run.length.isOdd) {
      groups.add(StaffGroup.single(run[0]));
      j = 1;
    }
    for (; j + 1 < run.length; j += 2) {
      groups.add(StaffGroup.pair(run[j], run[j + 1]));
    }
    if (j < run.length) groups.add(StaffGroup.single(run[j]));
    start = i + 1;
  }
  return groups;
}
