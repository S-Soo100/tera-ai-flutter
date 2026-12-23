import 'package:flutter/material.dart';

import '../../../../core/theme/glass_palette.dart';

/// 원본 Toggle_on/off(1106:5317) — 80×32 r16, 손잡이 50×28 #F4F4F4 여백 2.
/// 켜짐은 기기색, 꺼짐은 [GlassPalette.deviceOff].
///
/// provider에 닿지 않는 파일에 둔다 — 둘러보기(데모) 제어 시트도 같은 스위치를
/// 쓴다(2026-12-17). 기존 import처를 위해 `routine_settings_screen.dart`가
/// 다시 내보낸다.
class ScheduleSwitch extends StatelessWidget {
  const ScheduleSwitch(
      {super.key,
      required this.value,
      required this.color,
      required this.onChanged,
      this.enabled = true,
      this.semanticLabel,
      this.onKnobColor});

  final bool value;
  final Color color;
  final ValueChanged<bool> onChanged;

  /// false면 탭을 삼킨다. 모양은 같다 — 흐리게는 부르는 쪽이 정한다.
  ///
  /// 스크린리더에도 알린다. iOS는 이 값을 받지 못한 스위치를 '사용할 수 없음'으로
  /// 읽는다(2026-12-23 시뮬레이터에서 확인).
  final bool enabled;

  /// 무엇의 스위치인지. 줄이 `MergeSemantics`로 글자를 합치면 비워 둔다.
  final String? semanticLabel;

  /// 켜짐일 때 손잡이 색. null이면 꺼짐과 같은 #F4F4F4 — 모듈 화면 설정
  /// (Figma 1659:5964)은 켜짐 손잡이가 #FAFAFA다.
  final Color? onKnobColor;

  @override
  Widget build(BuildContext context) {
    final glass = context.glass;
    return Semantics(
        toggled: value,
        button: true,
        enabled: enabled,
        label: semanticLabel,
        child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: enabled ? () => onChanged(!value) : () {},
            child: AnimatedContainer(
                duration: const Duration(milliseconds: 150),
                width: 80,
                height: 32,
                padding: const EdgeInsets.all(2),
                decoration: BoxDecoration(
                    color: value ? color : glass.deviceOff,
                    borderRadius: BorderRadius.circular(16)),
                child: AnimatedAlign(
                    duration: const Duration(milliseconds: 150),
                    alignment:
                        value ? Alignment.centerRight : Alignment.centerLeft,
                    child: Container(
                        width: 50,
                        height: 28,
                        decoration: BoxDecoration(
                            color: value
                                ? onKnobColor ?? glass.surfaceTint
                                : glass.surfaceTint,
                            borderRadius: BorderRadius.circular(14)))))));
  }
}
