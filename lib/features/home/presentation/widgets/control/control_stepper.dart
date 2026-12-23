import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../../../../../core/theme/glass_palette.dart';
import '../../../../../shared/widgets/figma_icon.dart';
import '../../../../my_cage/presentation/widgets/management_widgets.dart';

// 이 파일에 provider·Repository·`cage_control_actions` import를 넣지 않는다 —
// 둘러보기(데모)가 같은 위젯을 쓴다.

/// [choices]에서 [current]의 [delta]칸 옆. 끝에서 처음으로 돈다.
///
/// 목록에 없는 값(자동 환기가 켠 시간, 바뀐 기기 상한)에서는 앞으로 가면 첫
/// 값, 뒤로 가면 끝 값이다.
T cycleChoice<T>(List<T> choices, T current, int delta) {
  final i = choices.indexOf(current);
  if (i < 0) return delta > 0 ? choices.first : choices.last;
  return choices[(i + delta) % choices.length];
}

/// 시간 고르기 줄 — Figma `2481:16467` List: 345×52, 왼쪽 12 라벨 18/600,
/// 오른쪽 8에 140×32 스테퍼(버튼 32×32 r12, 값 18/500 폭 52).
///
/// [onPrev]·[onNext]가 null이면 잠김 모양(#949090)이고 눌리지 않는다.
class ControlStepper extends StatelessWidget {
  const ControlStepper({
    super.key,
    required this.label,
    required this.value,
    required this.onPrev,
    required this.onNext,
  });

  final String label;
  final String value;
  final VoidCallback? onPrev;
  final VoidCallback? onNext;

  static const prevKey = Key('control_stepper_prev');
  static const nextKey = Key('control_stepper_next');

  /// 버튼과 값 사이 12의 절반 — 버튼 터치 영역이 값 쪽으로 이만큼 넓다.
  static const double _halfGap = 6;

  @override
  Widget build(BuildContext context) {
    final glass = context.glass;
    final locked = onPrev == null && onNext == null;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 52),
      child: Padding(
        padding: const EdgeInsets.only(left: 12, right: 8),
        child: Row(children: [
          Expanded(
            // 글자를 키우면 라벨 자리가 모자라 이 줄에서만 줄여 그린다.
            child: Align(
              alignment: Alignment.centerLeft,
              heightFactor: 1,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(label,
                    style: managementStyle(context,
                        size: 18, weight: FontWeight.w600)),
              ),
            ),
          ),
          const SizedBox(width: _halfGap),
          _StepButton(
              boxKey: prevKey,
              icon: FigmaIcons.arrowPrevious,
              label: 'control_time_prev'.tr(),
              padding: const EdgeInsets.fromLTRB(0, 10, _halfGap, 10),
              onTap: onPrev),
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 52 + _halfGap * 2),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: _halfGap),
              child: Text(value,
                  maxLines: 1,
                  textAlign: TextAlign.center,
                  style: managementStyle(context,
                      size: 18,
                      color:
                          locked ? glass.textTertiary : glass.textSecondary)),
            ),
          ),
          _StepButton(
              boxKey: nextKey,
              icon: FigmaIcons.arrowNext,
              label: 'control_time_next'.tr(),
              padding: const EdgeInsets.fromLTRB(_halfGap, 10, 0, 10),
              onTap: onNext),
        ]),
      ),
    );
  }
}

class _StepButton extends StatelessWidget {
  const _StepButton({
    required this.boxKey,
    required this.icon,
    required this.label,
    required this.padding,
    required this.onTap,
  });

  final Key boxKey;
  final String icon;
  final String label;
  final EdgeInsets padding;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final glass = context.glass;
    return Semantics(
      button: true,
      enabled: onTap != null,
      label: label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Padding(
          padding: padding,
          child: DecoratedBox(
            key: boxKey,
            decoration: BoxDecoration(
                color: onTap == null ? glass.textTertiary : glass.textSecondary,
                borderRadius: BorderRadius.circular(12)),
            child: SizedBox(
              width: 32,
              height: 32,
              child: Center(
                  child: FigmaIcon.tinted(icon,
                      size: 18, color: glass.surfaceHeader)),
            ),
          ),
        ),
      ),
    );
  }
}
