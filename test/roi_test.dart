import 'package:flutter_test/flutter_test.dart';
import 'package:museum_inscription_camera/core/analysis/gray_frame.dart';

void main() {
  test('centered ROI is symmetric and covers the requested fraction', () {
    final roi = Roi.center(0.5);
    final bounds = roi.toPixels(100, 80);

    expect(bounds.x, 25);
    expect(bounds.y, 20);
    expect(bounds.width, 50);
    expect(bounds.height, 40);
  });

  test('fraction 1 covers the whole frame', () {
    final bounds = Roi.center(1).toPixels(64, 32);
    expect(bounds.x, 0);
    expect(bounds.y, 0);
    expect(bounds.width, 64);
    expect(bounds.height, 32);
  });

  test('absurd fractions are clamped instead of producing bad reads', () {
    final tiny = Roi.center(0).toPixels(100, 100);
    expect(tiny.width, greaterThan(0));
    expect(tiny.height, greaterThan(0));

    final huge = Roi.center(4).toPixels(100, 100);
    expect(huge.x, 0);
    expect(huge.width, 100);
    expect(huge.y, 0);
    expect(huge.height, 100);
  });

  test('extremely small frames still yield a 1x1 ROI', () {
    final bounds = Roi.center(0.7).toPixels(1, 1);
    expect(bounds.width, 1);
    expect(bounds.height, 1);
    expect(bounds.x, 0);
    expect(bounds.y, 0);
  });
}
