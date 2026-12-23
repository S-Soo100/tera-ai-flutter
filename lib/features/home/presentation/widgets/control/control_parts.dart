import 'dart:math' as math;

import 'package:easy_localization/easy_localization.dart' hide TextDirection;
import 'package:flutter/material.dart';

import '../../../../../core/theme/glass_palette.dart';
import '../../../../../shared/widgets/figma_icon.dart';
import '../../../../my_cage/presentation/widgets/management_widgets.dart';
import '../../../domain/cage_labels.dart';
import '../control_loading_overlay.dart';
import '../device_sheet_parts.dart';
import '../led_brightness_row.dart' show PillThumbShape;
import '../schedule_switch.dart';

/// 새 제어 시트(통합제어)의 겉모양 부품. 수치는
/// `docs/design-audits/2026-12-22-integrated-control/figma-structure.md`.
///
/// 이 파일에 provider·Repository·`cage_control_actions` import를 넣지 않는다 —
/// 둘러보기(데모)가 같은 부품을 쓴다.

/// 카드(줄 묶음·전원 줄) 사이 간격.
const double kControlGap = 16;

/// 시트 틀 — `DeviceSheetFrame`과 같은 면·그림자에 안쪽 여백만 다르다
/// (위 20, 아래 28). 홈 인디케이터가 28보다 크면 그만큼 비운다.
class ControlSheetFrame extends StatelessWidget {
  const ControlSheetFrame({super.key, required this.child, this.top});

  final Widget child;

  /// 스크롤되지 않는 머리. 있으면 위 여백 20은 [top]이 갖는다.
  final Widget? top;

  @override
  Widget build(BuildContext context) {
    final glass = context.glass;
    const radius = BorderRadius.vertical(top: Radius.circular(24));
    final top = this.top;
    final body = SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(24, top == null ? 20 : 0, 24,
          math.max(28, MediaQuery.paddingOf(context).bottom)),
      child: child,
    );
    return ConstrainedBox(
      constraints:
          BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.92),
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: radius,
          boxShadow: [BoxShadow(color: glass.menuShadow, blurRadius: 20)],
        ),
        child: ClipRRect(
          key: DeviceSheetKeys.surface,
          borderRadius: radius,
          child: ColoredBox(
            color: glass.overlay,
            child: top == null
                ? body
                : Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [top, Flexible(child: body)],
                  ),
          ),
        ),
      ),
    );
  }
}

/// 시트 머리 — 가운데 제목 18/600, [onBack]이 있으면 왼쪽 32×32 뒤로가기
/// (`2481:5982` top). 둘 다 없으면 그리지 않는다.
class ControlSheetHeader extends StatelessWidget {
  const ControlSheetHeader({super.key, this.title, this.onBack});

  final String? title;
  final VoidCallback? onBack;

  static const backKey = Key('control_sheet_back');

  @override
  Widget build(BuildContext context) {
    final title = this.title;
    if (title == null && onBack == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: kControlGap),
      child: Row(children: [
        if (onBack != null)
          SizedBox.square(
            dimension: 32,
            child: IconButton(
              key: backKey,
              padding: const EdgeInsets.all(4),
              constraints: const BoxConstraints.tightFor(width: 32, height: 32),
              tooltip: 'management_back'.tr(),
              onPressed: onBack,
              icon: FigmaIcon.tinted(FigmaIcons.arrowPrevious,
                  size: 24, color: context.glass.textSecondary),
            ),
          ),
        Expanded(
          child: Text(title ?? '',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style:
                  managementStyle(context, size: 18, weight: FontWeight.w600)),
        ),
        // 제목이 시트 가운데에 오도록 뒤로가기만큼 비운다.
        if (onBack != null) const SizedBox(width: 32),
      ]),
    );
  }
}

/// 흰 r16 카드에 52 높이 줄을 쌓는다. 줄 사이 1px `#E3E3E3`은 위 줄의 아래
/// 끝에 겹쳐 그린다(`2481:16219` Lists — 두 줄이 정확히 104).
class ControlListCard extends StatelessWidget {
  const ControlListCard({super.key, required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final glass = context.glass;
    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: ColoredBox(
        color: glass.surfaceHeader,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (i, child) in children.indexed)
              i == children.length - 1
                  ? child
                  : DecoratedBox(
                      position: DecorationPosition.foreground,
                      decoration: BoxDecoration(
                          border:
                              Border(bottom: BorderSide(color: glass.outline))),
                      child: child,
                    ),
          ],
        ),
      ),
    );
  }
}

/// 다음 화면으로 가는 줄 — "실행 기기 / 전체 기기 >"(`2481:5982`). [onTap]이
/// null이면 값이 흐려진다.
class ControlNavRow extends StatelessWidget {
  const ControlNavRow({
    super.key,
    required this.label,
    required this.value,
    required this.onTap,
  });

  final String label;
  final String value;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final glass = context.glass;
    final color = onTap == null ? glass.textTertiary : glass.textSecondary;
    return MergeSemantics(
      child: Semantics(
        button: true,
        enabled: onTap != null,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 52),
            child: Padding(
              padding: const EdgeInsets.only(left: 12, right: 8),
              child: Row(children: [
                Text(label,
                    style: managementStyle(context,
                        size: 18, weight: FontWeight.w600)),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(value,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.end,
                      style: managementStyle(context, size: 18, color: color)),
                ),
                const SizedBox(width: 4),
                // 화살표는 값보다 옅다(PNG 실측 #949090).
                FigmaIcon.tinted(FigmaIcons.arrowNext,
                    size: 20, color: glass.textTertiary),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// 전원 줄 — 345×48 흰색 r16, 글자 18/600 왼쪽 12, 스위치 오른쪽 8.
///
/// 글자를 키우면 줄이 늘어난다 — 남은 시간이 말줄임되면 언제 꺼지는지 모른다.
class ControlPowerRow extends StatelessWidget {
  const ControlPowerRow({
    super.key,
    required this.label,
    required this.on,
    required this.accent,
    required this.onChanged,
    this.enabled = true,
    this.loading = false,
  });

  final String label;
  final bool on;
  final Color accent;
  final ValueChanged<bool> onChanged;

  /// false면 스위치 탭을 무시한다.
  final bool enabled;

  /// 기기 확인 대기 중 — 줄 위에 shimmer를 흘린다.
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final glass = context.glass;
    final radius = BorderRadius.circular(16);
    // 상태 글자와 스위치를 한 번에 읽는다.
    final row = MergeSemantics(
        child: Container(
      key: DeviceSheetKeys.powerRow,
      constraints: const BoxConstraints(minHeight: 48),
      padding: const EdgeInsets.fromLTRB(12, 8, 8, 8),
      decoration:
          BoxDecoration(color: glass.surfaceHeader, borderRadius: radius),
      child: Row(children: [
        Expanded(
          child: Text(label,
              style:
                  managementStyle(context, size: 18, weight: FontWeight.w600)),
        ),
        const SizedBox(width: 8),
        ScheduleSwitch(
            key: DeviceSheetKeys.powerSwitch,
            value: on,
            color: accent,
            enabled: enabled,
            onChanged: onChanged),
      ]),
    ));
    if (!loading) return row;
    return Stack(children: [
      row,
      Positioned.fill(
          child: ControlLoadingOverlay(
              key: DeviceSheetKeys.loading, borderRadius: radius)),
    ]);
  }
}

/// LED 밝기 줄 — `2481:16219` Brightness: 52 높이, 라벨 왼쪽 12, 트랙 250×6
/// (x 87~337), 썸 52×32. 잠기면 채움이 #949090(`2481:16261`).
///
/// 값은 20~100, 10% 단위. 화면에 숫자가 없어 스크린리더에는 퍼센트로 읽어 준다.
class ControlBrightnessRow extends StatelessWidget {
  const ControlBrightnessRow({
    super.key,
    required this.value,
    required this.accent,
    required this.onChanged,
    required this.onChangeEnd,
  });

  final double value;
  final Color accent;

  /// null이면 잠금.
  final ValueChanged<double>? onChanged;

  /// 손을 뗀 순간. 끄는 도중에 잠겨도 불린다.
  final ValueChanged<double>? onChangeEnd;

  @override
  Widget build(BuildContext context) {
    final glass = context.glass;
    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 52),
      child: Padding(
        padding: const EdgeInsets.only(left: 12, right: 8),
        child: Row(children: [
          ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 75),
            child: Text('home_led_brightness'.tr(),
                style: managementStyle(context,
                    size: 18, weight: FontWeight.w600)),
          ),
          Expanded(
            child: SliderTheme(
              data: SliderThemeData(
                trackHeight: 6,
                activeTrackColor: accent,
                inactiveTrackColor: glass.border,
                disabledActiveTrackColor: glass.textTertiary,
                disabledInactiveTrackColor: glass.border,
                thumbShape: const PillThumbShape(),
                tickMarkShape: SliderTickMarkShape.noTickMark,
                overlayShape: SliderComponentShape.noOverlay,
                trackShape: const _FullWidthTrackShape(),
              ),
              child: Slider(
                value: value,
                min: 20,
                max: 100,
                divisions: 8,
                semanticFormatterCallback: (v) =>
                    'unit_percent_fmt'.tr(args: ['${v.round()}']),
                onChanged: onChanged,
                onChangeEnd: onChangeEnd,
              ),
            ),
          ),
        ]),
      ),
    );
  }
}

/// 트랙을 슬라이더 전체 폭에 그린다. 기본 모양은 썸 반폭(26)만큼 양끝을
/// 비우는데, 원본은 썸이 끝에 닿아도 트랙 안에 있다.
class _FullWidthTrackShape extends SliderTrackShape with BaseSliderTrackShape {
  const _FullWidthTrackShape();

  @override
  void paint(PaintingContext context, Offset offset,
      {required RenderBox parentBox,
      required SliderThemeData sliderTheme,
      required Animation<double> enableAnimation,
      required Offset thumbCenter,
      Offset? secondaryOffset,
      bool isEnabled = false,
      bool isDiscrete = false,
      required TextDirection textDirection}) {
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

/// "예약 일정이 작동 중입니다" 카드(`2481:16420` Alert) — 왜 잠겼는지 밝힌다.
class ScheduleRunningCard extends StatelessWidget {
  const ScheduleRunningCard({super.key});

  @override
  Widget build(BuildContext context) {
    final glass = context.glass;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
          color: glass.surfaceHeader, borderRadius: BorderRadius.circular(16)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('control_schedule_running_title'.tr(),
              style:
                  managementStyle(context, size: 18, weight: FontWeight.w600)),
          const SizedBox(height: 8),
          Text('control_schedule_running_body'.tr(),
              style: managementStyle(context,
                      size: 14,
                      weight: FontWeight.w600,
                      color: glass.textTertiary)
                  .copyWith(height: 18 / 14)),
        ],
      ),
    );
  }
}

/// 자동 환기·분무 줄 위 — 16 → 1px 선 → 20(`2481:16467` Auto).
class ControlDivider extends StatelessWidget {
  const ControlDivider({super.key});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: kControlGap, bottom: 20),
        child: ColoredBox(
            color: context.glass.outline, child: const SizedBox(height: 1)),
      );
}

/// 줄 아래 안내 글 — 자동 환기 설명과 같은 14/500 #949090, 좌우 12.
class ControlHint extends StatelessWidget {
  const ControlHint(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
        child: Text(text,
            style: managementStyle(context,
                size: 14, color: context.glass.textTertiary)),
      );
}

/// 여러 사육장을 한 낱말로 — 다 들어 있으면 "전체", 아니면 "3개".
String scheduleTargetCount(int count, {required bool isAll}) => isAll
    ? 'schedule_targets_all'.tr()
    : 'schedule_targets_count'.tr(args: ['$count']);

/// 이름 목록 글 — 16/500 줄높이 21 #626262(`2379:11880`·`2481:14933`).
class ScheduleTargetNames extends StatelessWidget {
  const ScheduleTargetNames(this.names, {super.key});

  final Iterable<String> names;

  @override
  Widget build(BuildContext context) => Text(targetNames(names),
      style: managementStyle(context, color: context.glass.bodySecondary)
          .copyWith(height: 21 / 16));
}

/// 18 칸 안의 `arrow_forward_ios`. 원본 그림은 8×14.7인데 앱의 화살표 파일은
/// 24 칸에 8.8×16이라 22로 그려야 같다(PNG 실측).
class ScheduleChevron extends StatelessWidget {
  const ScheduleChevron(
      {super.key, required this.color, this.quarterTurns = 0});

  final Color color;

  /// 0 오른쪽, 1 아래, 3 위.
  final int quarterTurns;

  @override
  Widget build(BuildContext context) => SizedBox.square(
        dimension: 18,
        child: OverflowBox(
          maxWidth: 22,
          maxHeight: 22,
          child: RotatedBox(
            quarterTurns: quarterTurns,
            // 파일 안에서 그림이 오른쪽으로 0.9 치우쳐 있다.
            child: Transform.translate(
              offset: const Offset(-.9, 0),
              child: FigmaIcon.tinted(FigmaIcons.arrowNext,
                  size: 22, color: color),
            ),
          ),
        ),
      );
}
