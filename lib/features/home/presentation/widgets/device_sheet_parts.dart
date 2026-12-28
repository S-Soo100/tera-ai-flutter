import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../../../../core/theme/glass_palette.dart';
import '../../../my_cage/presentation/management_colors.dart';
import '../../../my_cage/presentation/widgets/management_widgets.dart';
import 'control_loading_overlay.dart';
import 'schedule_switch.dart';

/// 기기 제어 시트의 겉모양 부품 — 시트 틀, [즉시 작동 | 예약 작동] 세그먼트,
/// 전원 줄, CTA.
///
/// provider·data·명령 모듈에 닿지 않는다. 실제 `DeviceControlSheet`와
/// 둘러보기(데모) 시트가 같은 부품을 써서 모양이 갈라지지 않게 한다
/// (2026-12-17, `docs/superpowers/plans/2026-12-17-demo-control-sheet.md`).
/// 이 파일에 provider·Repository·`cage_control_actions` import를 넣지 않는다 —
/// 데모 격리(`demo_isolation_test`)가 깨진다.
enum DeviceControlTab { immediate, scheduled }

/// 시트 부품 키 — 값은 `DeviceControlSheet`의 같은 이름 static과 같다.
abstract final class DeviceSheetKeys {
  static const surface = Key('device_sheet_surface');
  static const segment = Key('device_sheet_segment');
  static const immediateTab = Key('device_sheet_tab_immediate');
  static const scheduledTab = Key('device_sheet_tab_scheduled');
  static const powerRow = Key('device_sheet_power_row');
  static const powerSwitch = Key('device_sheet_power_switch');
  static const loading = Key('device_sheet_loading');
}

/// 기기 제어 시트를 띄운다.
Future<T?> showDeviceSheet<T>(BuildContext context, WidgetBuilder builder) {
  return showModalBottomSheet<T>(
    context: context,
    // 탭 셸(StatefulShellRoute) 안에서 열리므로 루트 내비게이터에 띄워야
    // 하단 탭바까지 덮는다(Figma BottomSheet는 화면 바닥에서 시작).
    useRootNavigator: true,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    // Figma 시트 프레임(1107:7996·8469·8134)은 뒤 화면을 어둡게 하지 않고 시트
    // 상단 그림자로만 구분한다(2026-09-18 사용자 결정). 바깥 탭 닫힘은 유지.
    barrierColor: Colors.transparent,
    builder: builder,
  );
}

/// 시트 틀 — 화면 높이 92% 상한, 위 모서리 24, 그림자, `#F4F4F4` 바탕,
/// 안쪽 24(아래는 18 + 홈 인디케이터).
class DeviceSheetFrame extends StatelessWidget {
  const DeviceSheetFrame({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final glass = context.glass;
    final maxHeight = MediaQuery.sizeOf(context).height * 0.92;
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: maxHeight),
      // 딤이 없어 시트와 뒤 화면은 그림자로만 구분한다. 원본 시트 export에
      // 그림자 여백 20이 붙지만 MCP가 effect 값을 주지 않아, 디자이너가 준
      // 드롭다운 그림자(blur20 #919497 30%)를 재사용한 근사값이다.
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          boxShadow: [BoxShadow(color: glass.menuShadow, blurRadius: 20)],
        ),
        // 원본 BottomSheet 위 모서리 24(export PNG 실측: y24부터 전폭 채움).
        child: ClipRRect(
          key: DeviceSheetKeys.surface,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          child: ColoredBox(
            color: glass.overlay,
            child: SingleChildScrollView(
              // 원본 마지막 요소 아래 52 = 18 + 홈 인디케이터 34.
              padding: EdgeInsets.fromLTRB(24, 24, 24, 18 + bottomInset),
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}

/// Figma Toggle_L/R — 345×32 트랙 #E3E3E3 r18, 안쪽 2, 선택 칸 흰색 r14
/// 14/700 #3C3C3C, 비선택 14/600 #626262.
class DeviceSheetSegment extends StatelessWidget {
  const DeviceSheetSegment(
      {super.key, required this.tab, required this.onChanged});
  final DeviceControlTab tab;
  final ValueChanged<DeviceControlTab> onChanged;

  @override
  Widget build(BuildContext context) {
    final glass = context.glass;
    Widget half(DeviceControlTab t, Key key, String label) {
      final selected = tab == t;
      return Expanded(
          child: Semantics(
              selected: selected,
              button: true,
              child: GestureDetector(
                  key: key,
                  behavior: HitTestBehavior.opaque,
                  onTap: () => onChanged(t),
                  child: Container(
                      height: 28,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                          color: selected
                              ? glass.surfaceHeader
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(14)),
                      // 글자를 키우면 28 높이에서 받침이 잘려, 모자랄 때만 줄인다.
                      child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(label,
                              style: managementStyle(context,
                                  size: 14,
                                  weight: selected
                                      ? FontWeight.w700
                                      : FontWeight.w600,
                                  color: selected
                                      ? glass.textSecondary
                                      : glass.bodySecondary)))))));
    }

    return Container(
        key: DeviceSheetKeys.segment,
        height: 32,
        padding: const EdgeInsets.all(2),
        decoration: BoxDecoration(
            color: glass.border, borderRadius: BorderRadius.circular(18)),
        child: Row(children: [
          half(DeviceControlTab.immediate, DeviceSheetKeys.immediateTab,
              'home_sheet_tab_immediate'.tr()),
          const SizedBox(width: 4), // Figma 1635:6168 — 168.5 두 칸 사이
          half(DeviceControlTab.scheduled, DeviceSheetKeys.scheduledTab,
              'home_sheet_tab_scheduled'.tr()),
        ]));
  }
}

/// "전원 · 켜짐" 행 — 345×48 흰색 r16, 글자 18/600 왼쪽 12, 스위치 오른쪽 8.
class DeviceSheetPowerRow extends StatelessWidget {
  const DeviceSheetPowerRow(
      {super.key,
      required this.label,
      required this.on,
      required this.accent,
      required this.onChanged,
      this.enabled = true,
      this.loading = false,
      this.unknown = false});
  final String label;
  final bool on;
  final Color accent;
  final ValueChanged<bool> onChanged;

  /// 명령 왕복 중 false — 스위치 탭을 무시한다.
  final bool enabled;

  /// 기기 확인 대기 중 — 행 위에 shimmer를 흘린다.
  final bool loading;

  /// 상태 모름(구 펌웨어) — 스위치 대신 켜기/끄기 버튼 둘.
  final bool unknown;

  @override
  Widget build(BuildContext context) {
    final glass = context.glass;
    final row = Container(
        key: DeviceSheetKeys.powerRow,
        height: 48,
        padding: const EdgeInsets.only(left: 12, right: 8),
        decoration: BoxDecoration(
            color: glass.surfaceHeader,
            borderRadius: BorderRadius.circular(16)),
        child: Row(children: [
          Expanded(
              child: Text(label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: managementStyle(context,
                      size: 18,
                      weight: FontWeight.w600,
                      color: glass.textSecondary))),
          if (unknown) ...[
            _MiniButton(
                key: const Key('led_on'),
                label: 'home_led_turn_on'.tr(),
                color: accent,
                onPressed: enabled ? () => onChanged(true) : null),
            const SizedBox(width: 4),
            _MiniButton(
                key: const Key('led_off'),
                label: 'home_led_turn_off'.tr(),
                color: glass.deviceOff,
                onPressed: enabled ? () => onChanged(false) : null),
          ] else
            ScheduleSwitch(
                key: DeviceSheetKeys.powerSwitch,
                value: on,
                color: accent,
                enabled: enabled,
                onChanged: onChanged),
        ]));
    if (!loading) return row;
    return Stack(children: [
      row,
      Positioned.fill(
          child: ControlLoadingOverlay(
              key: DeviceSheetKeys.loading,
              borderRadius: BorderRadius.circular(16))),
    ]);
  }
}

/// 시트 CTA — 345×44 r12, 16/600/28 #FAFAFA, 비활성 #E3E3E3.
class DeviceSheetCta extends StatelessWidget {
  const DeviceSheetCta(
      {super.key,
      required this.label,
      required this.color,
      required this.onPressed});
  final String label;
  final Color color;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => SizedBox(
      height: 44,
      child: FilledButton(
          onPressed: onPressed,
          style: FilledButton.styleFrom(
              backgroundColor: color,
              disabledBackgroundColor: context.glass.border,
              foregroundColor: ManagementColors.buttonForeground(context),
              disabledForegroundColor:
                  ManagementColors.buttonForeground(context),
              padding: EdgeInsets.zero,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12)),
              textStyle: managementStyle(context, weight: FontWeight.w600)
                  .copyWith(height: 28 / 16)),
          child: FittedBox(fit: BoxFit.scaleDown, child: Text(label))));
}

/// 상태 모름 LED의 켜기/끄기 — 스위치 자리(32 높이)에 맞춘 작은 버튼.
class _MiniButton extends StatelessWidget {
  const _MiniButton(
      {super.key,
      required this.label,
      required this.color,
      required this.onPressed});
  final String label;
  final Color color;
  final VoidCallback? onPressed;
  @override
  Widget build(BuildContext context) => SizedBox(
      height: 32,
      child: FilledButton(
          onPressed: onPressed,
          style: FilledButton.styleFrom(
              backgroundColor: color,
              disabledBackgroundColor: context.glass.border,
              foregroundColor: ManagementColors.buttonForeground(context),
              padding: const EdgeInsets.symmetric(horizontal: 12),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16)),
              textStyle:
                  managementStyle(context, size: 14, weight: FontWeight.w600)),
          child: Text(label)));
}
