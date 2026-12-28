import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vivanaut/core/theme/app_theme.dart';
import 'package:vivanaut/core/theme/glass_palette.dart';
import 'package:vivanaut/features/home/presentation/widgets/led_brightness_row.dart';

/// Figma 1106:4137 — 345 폭 줄 안에서 막대는 x 75~337(262×6)이다. 기본 모양은
/// 손잡이 반폭(26)만큼 양끝을 비워 210으로 짧고, 채운 쪽이 8로 두꺼웠다.
void main() {
  testWidgets('밝기 막대 — 폭 262, 채운 쪽도 두께 6', (tester) async {
    late GlassPalette glass;
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light,
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 345,
            child: Builder(builder: (c) {
              glass = c.glass;
              return LedBrightnessRow(value: 50, onChanged: (_) {});
            }),
          ),
        ),
      ),
    ));
    final bars = <(Rect, Color)>[];
    expect(
        find.byType(Slider),
        paints
          ..everything((method, args) {
            if (method == #drawRRect) {
              bars.add((
                (args[0] as RRect).outerRect,
                (args[1] as Paint).color,
              ));
            }
            return true;
          }));
    final left = tester.getRect(find.byType(LedBrightnessRow)).left;
    Rect of(Color color) => bars
        .where((b) => b.$2.toARGB32() == color.toARGB32())
        .map((b) => b.$1)
        .reduce((a, b) => a.expandToInclude(b));
    final track = of(glass.border), active = of(glass.deviceLed);
    final all = track.expandToInclude(active);
    final origin = tester.getRect(find.byType(Slider)).left;
    // 그림 좌표가 화면 기준이든 위젯 기준이든 폭은 같다.
    expect(all.width, 262);
    expect(origin - left, 75);
    expect(active.height, 6);
    expect(track.height, 6);
  });
}
