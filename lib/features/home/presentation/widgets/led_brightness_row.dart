import 'dart:ui' as ui show TextDirection;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../../../../core/theme/glass_palette.dart';

/// LED 밝기 행 — Figma 1106:4127(제어 시트) / 1107:8758(예약 편집기) 공용.
/// 345×48 r16 흰색, 퍼센트 18/600 좌 12(폭 51 + 12), 트랙 6 #E3E3E3·채움
/// LED색, 흰 52×32 썸. 값은 20~100, 10% 단위.
class LedBrightnessRow extends StatelessWidget {
  const LedBrightnessRow(
      {super.key,
      required this.value,
      required this.onChanged,
      this.onChangeEnd,
      this.valueKey,
      this.sliderKey});

  final double value;

  /// null이면 잠금(전송 중).
  final ValueChanged<double>? onChanged;

  /// 손을 뗀 순간 — 제어 시트가 켜진 LED의 밝기를 여기서 보낸다(드래그 중엔 안 보냄).
  final ValueChanged<double>? onChangeEnd;
  final Key? valueKey;
  final Key? sliderKey;

  @override
  Widget build(BuildContext context) {
    final glass = context.glass;
    return Container(
      height: 48,
      padding: const EdgeInsets.only(left: 12, right: 8),
      decoration: BoxDecoration(
          color: glass.surfaceHeader, borderRadius: BorderRadius.circular(16)),
      child: Row(children: [
        SizedBox(
            width: 51,
            // 글자를 키우면 '%'가 다음 줄로 밀려 사라져, 모자랄 때만 줄인다.
            child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text('unit_percent_fmt'.tr(args: ['${value.round()}']),
                    key: valueKey,
                    style: TextStyle(
                        fontFamily: 'Pretendard',
                        fontSize: 18,
                        height: 21.48046875 / 18,
                        fontWeight: FontWeight.w600,
                        letterSpacing: -0.36,
                        color: glass.textSecondary)))),
        const SizedBox(width: 12),
        Expanded(
          child: SliderTheme(
            data: SliderThemeData(
              trackHeight: 6,
              activeTrackColor: glass.deviceLed,
              inactiveTrackColor: glass.border,
              disabledActiveTrackColor: glass.deviceLed,
              disabledInactiveTrackColor: glass.border,
              thumbShape: const PillThumbShape(),
              // 원본 트랙에는 눈금이 없다(시뮬 확인 2026-09-16).
              tickMarkShape: SliderTickMarkShape.noTickMark,
              overlayShape: SliderComponentShape.noOverlay,
              trackShape: const PillTrackShape(),
            ),
            child: Slider(
              key: sliderKey,
              value: value,
              min: 20,
              max: 100,
              divisions: 8,
              // 없으면 20~100을 0~100%로 바꿔 읽는다(50%를 38%로).
              semanticFormatterCallback: (v) =>
                  'unit_percent_fmt'.tr(args: ['${v.round()}']),
              onChanged: onChanged,
              onChangeEnd: onChangeEnd,
            ),
          ),
        ),
      ]),
    );
  }
}

/// Figma 밝기 썸 — 흰 52×32 r16, 옅은 그림자.
class PillThumbShape extends SliderComponentShape {
  const PillThumbShape();
  static const Size _size = Size(52, 32);

  @override
  Size getPreferredSize(bool isEnabled, bool isDiscrete) => _size;

  @override
  void paint(PaintingContext context, Offset center,
      {required Animation<double> activationAnimation,
      required Animation<double> enableAnimation,
      required bool isDiscrete,
      required TextPainter labelPainter,
      required RenderBox parentBox,
      required SliderThemeData sliderTheme,
      required ui.TextDirection textDirection,
      required double value,
      required double textScaleFactor,
      required Size sizeWithOverflow}) {
    final rect = RRect.fromRectAndRadius(
        Rect.fromCenter(
            center: center, width: _size.width, height: _size.height),
        const Radius.circular(16));
    final canvas = context.canvas;
    canvas.drawRRect(
        rect.shift(const Offset(0, 1)),
        Paint()
          ..color = Colors.black.withValues(alpha: 0.12)
          ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 3));
    canvas.drawRRect(rect, Paint()..color = Colors.white);
  }
}

/// 트랙을 슬라이더 전체 폭에 그린다. 기본 모양은 썸 반폭(26)만큼 양끝을
/// 비우는데, 원본은 썸이 끝에 닿아도 트랙 안에 있다.
class PillTrackShape extends SliderTrackShape with BaseSliderTrackShape {
  const PillTrackShape();

  @override
  void paint(PaintingContext context, Offset offset,
      {required RenderBox parentBox,
      required SliderThemeData sliderTheme,
      required Animation<double> enableAnimation,
      required Offset thumbCenter,
      Offset? secondaryOffset,
      bool isEnabled = false,
      bool isDiscrete = false,
      required ui.TextDirection textDirection}) {
    final height = sliderTheme.trackHeight ?? 6;
    final track = RRect.fromRectAndRadius(
        Rect.fromLTWH(
            offset.dx,
            offset.dy + (parentBox.size.height - height) / 2,
            parentBox.size.width,
            height),
        Radius.circular(height / 2));
    final canvas = context.canvas;
    Paint fill(Color? disabled, Color? enabled) => Paint()
      ..color =
          Color.lerp(disabled, enabled, enableAnimation.value) ?? enabled!;
    canvas.drawRRect(
        track,
        fill(sliderTheme.disabledInactiveTrackColor,
            sliderTheme.inactiveTrackColor));
    canvas.save();
    canvas.clipRect(
        Rect.fromLTRB(track.left, track.top, thumbCenter.dx, track.bottom));
    canvas.drawRRect(
        track,
        fill(sliderTheme.disabledActiveTrackColor,
            sliderTheme.activeTrackColor));
    canvas.restore();
  }
}
