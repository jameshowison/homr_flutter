// ignore_for_file: implementation_imports
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:homr_flutter/src/pipeline/homr/bounding_boxes.dart';

/// A clef that segmented as two pieces, split at its thin stem: a tall
/// narrow piece (too narrow for the clef size filter) overlapping a shorter
/// wide one, as on an on-device scan of a two-staff page (2026-12-09).
void main() {
  const w = 120, h = 140;
  Uint8List mask() {
    final m = Uint8List(w * h);
    void fill(int x0, int y0, int x1, int y1) {
      for (int y = y0; y < y1; y++) {
        for (int x = x0; x < x1; x++) {
          m[y * w + x] = 255;
        }
      }
    }
    fill(30, 20, 45, 92); // tall stem: 15 wide, 72 high
    fill(46, 60, 70, 112); // body: 52 high
    fill(30, 100, 46, 112); // its foot, under the stem but not touching it
    fill(80, 60, 92, 96); // a sharp beside it: 12 wide, 36 high
    return m;
  }

  test('homr\'s filter keeps only the lower half of a split clef', () {
    final boxes = createRotatedBoundingBoxes(mask(), w, h,
        minSize: (20, 40), maxSize: (1000, 1000));
    expect(boxes, hasLength(1));
    expect(boxes.single.h, lessThan(60));
  });

  test('the tall piece rejoins it, and the sharp stays out', () {
    final boxes = createRotatedBoundingBoxes(mask(), w, h,
        minSize: (20, 40), maxSize: (1000, 1000), rejoinTallPieces: true);
    expect(boxes, hasLength(1));
    final clef = boxes.single;
    expect(clef.h, greaterThan(85));
    expect(clef.cx + clef.w / 2, lessThan(75)); // the sharp at x≥80 isn't in it
  });
}
