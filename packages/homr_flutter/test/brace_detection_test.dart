// ignore_for_file: implementation_imports
import 'package:flutter_test/flutter_test.dart';

import 'package:homr_flutter/src/pipeline/homr/bounding_boxes.dart';
import 'package:homr_flutter/src/pipeline/homr/brace_detection.dart';
import 'package:homr_flutter/src/pipeline/homr/geometry.dart';
import 'package:homr_flutter/src/pipeline/homr/staff_detection.dart';

const _unit = 15.0;

/// A straight staff whose top line is at [top], from x 150 to 1750.
Staff _staff(double top) => Staff([
      for (var x = 150.0; x <= 1750; x += 10)
        StaffPoint(x, [for (var i = 0; i < 5; i++) top + i * _unit], 0),
    ]);

/// A dilated bar line through the gap between two staves at [x], as homr's
/// brace image shows one (I Love the Mountains: ~7 px wide, ~130 tall).
HRotBox _mark(double x, double cy) =>
    HRotBox(RotRect(x, cy, 7, 130, 0), const [], const []);

void main() {
  test('staves with a bar line running through both are read together', () {
    final staves = [_staff(155), _staff(323), _staff(614), _staff(781)];
    // System 1 is joined; system 2 has no mark.
    final groups = groupStaves(staves, [_mark(1063, 274)]);
    expect([for (final g in groups) g.staves.length], [2, 1, 1]);
    expect(groups.first.isGrandStaff, isTrue);
    // The merged staff has both staves' lines, sorted.
    final p = groups.first.staff.grid.first;
    expect(p.y, hasLength(10));
    expect(p.y.first, 155);
    expect(p.y.last, 323 + 4 * _unit);
  });

  test('no marks: every staff on its own', () {
    final staves = [_staff(155), _staff(323)];
    expect([for (final g in groupStaves(staves, [])) g.staves.length], [1, 1]);
  });

  test('a short mark (a stem) joins nothing', () {
    final staves = [_staff(155), _staff(323)];
    final stem = HRotBox(RotRect(1063, 274, 7, 40, 0), const [], const []);
    expect([for (final g in groupStaves(staves, [stem])) g.staves.length], [1, 1]);
  });
}
