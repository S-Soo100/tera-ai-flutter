import 'dart:math' as math;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/glass_palette.dart';
import '../../../../shared/widgets/figma_icon.dart';
import '../../../home/domain/mist_duration.dart';
import '../../../home/presentation/widgets/cage_device_tile.dart';
import '../../../my_cage/presentation/widgets/clip_toast.dart';
import '../demo_notice.dart';
import '../demo_state.dart';

/// 타일을 바로 눌렀을 때의 분무 시간 — 기본 분사 시간(3초). 타일이 제어
/// 시트를 열게 되면(계획서 2026-12-17-demo-control-sheet Task 3) 함께 지운다.
final kDemoMistDuration =
    Duration(milliseconds: MistDuration.defaultValue.milliseconds);

/// 둘러보기 제어 그리드 — 실제 홈 `CageControlGrid`와 같은 [CageDeviceTile]
/// 2열 배치(타일 72, 갭 8). 순서도 실제와 같다: 환기팬 → 분무 → 온열매트 → LED.
///
/// **명령을 보내지 않는다.** 누르면 [demoStateProvider]의 화면 속 상태만
/// 바뀌고 [showDemoNotice]로 "실제 기기에는 전달되지 않아요"를 알린다.
/// 분무 종료·자동 꺼짐 같은 만료는 [DemoStateNotifier]가 쥔 Timer가 푼다 —
/// 그리드는 상태를 그리기만 한다.
/// - 분무: 기본 분사 시간 동안 '작동 중', 그 사이 누름은 무시(안내도 없음).
/// - 온열매트: 아직 실제 앱처럼 '비활성화', 누르면 [showFeatureUnavailableToast].
/// - 히터 타일은 없다(기준 기록에서 꺼짐 → 실제 앱도 숨김, 켜기 진입점 금지).
class DemoControlGrid extends ConsumerStatefulWidget {
  const DemoControlGrid({super.key});

  static const ventFanKey = Key('demo_control_vent_fan');
  static const mistKey = Key('demo_control_mist');
  static const heatMatKey = Key('demo_control_heat_mat');
  static const ledKey = Key('demo_control_led');

  static const double _tileHeight = 72;
  static const double _gap = 8;

  @override
  ConsumerState<DemoControlGrid> createState() => _DemoControlGridState();
}

class _DemoControlGridState extends ConsumerState<DemoControlGrid> {
  void _toggle(DemoActuator actuator) {
    final state = ref.read(demoStateProvider);
    final notifier = ref.read(demoStateProvider.notifier);
    if (state.on.contains(actuator)) {
      notifier.turnOff(actuator);
    } else {
      notifier.turnOn(actuator,
          duration: actuator == DemoActuator.fan ? state.fanChoice : null);
    }
    showDemoNotice(context);
  }

  void _mist() {
    final started = ref
        .read(demoStateProvider.notifier)
        .startMist(MistDuration.defaultValue);
    if (!started) return; // 분무 중 연타는 무시한다(Review Focus 3).
    showDemoNotice(context);
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(demoStateProvider);
    final glass = context.glass;
    final fanOn = state.on.contains(DemoActuator.fan);
    final mistOn = state.misting;
    final ledOn = state.on.contains(DemoActuator.led);
    String onOff(bool on) => (on ? 'device_state_on' : 'device_state_off').tr();

    final tiles = <Widget>[
      CageDeviceTile(
        key: DemoControlGrid.ventFanKey,
        name: 'device_vent_fan'.tr(),
        status: onOff(fanOn),
        glyph: FigmaIcon.metric(fanOn ? FigmaIcons.fanOn : FigmaIcons.fanOff,
            size: 40),
        active: fanOn,
        tileColor: fanOn ? glass.deviceFanBg : glass.surfaceTint,
        iconCircleColor: fanOn ? glass.deviceFan : glass.deviceOff,
        onTap: () => _toggle(DemoActuator.fan),
      ),
      CageDeviceTile(
        key: DemoControlGrid.mistKey,
        name: 'device_mist'.tr(),
        status: (mistOn ? 'device_state_running' : 'device_state_off').tr(),
        glyph: FigmaIcon.metric(mistOn ? FigmaIcons.mistOn : FigmaIcons.mistOff,
            size: 40),
        active: mistOn,
        tileColor: mistOn ? glass.deviceMistBg : glass.surfaceTint,
        iconCircleColor: mistOn ? glass.deviceMist : glass.deviceOff,
        onTap: _mist,
      ),
      CageDeviceTile(
        key: DemoControlGrid.heatMatKey,
        name: 'device_cool_fan'.tr(),
        status: 'device_state_disabled'.tr(),
        glyph: const FigmaIcon.metric(FigmaIcons.heatOff, size: 40),
        active: false,
        tileColor: glass.surfaceTint,
        iconCircleColor: glass.deviceOff,
        onTap: () => showFeatureUnavailableToast(context),
      ),
      CageDeviceTile(
        key: DemoControlGrid.ledKey,
        name: 'device_led'.tr(),
        // 기준 기록에 밝기 보고가 없다 — 실제 앱처럼 켜짐/꺼짐만.
        status: onOff(ledOn),
        glyph: FigmaIcon.metric(ledOn ? FigmaIcons.ledOn : FigmaIcons.ledOff,
            size: 40),
        active: ledOn,
        tileColor: ledOn ? glass.deviceLedBg : glass.surfaceTint,
        iconCircleColor: ledOn ? glass.deviceLed : glass.deviceOff,
        onTap: () => _toggle(DemoActuator.led),
      ),
    ];

    // 실제 그리드와 같은 규칙 — 글자를 키우면 이름·상태 두 줄만큼 타일을 늘린다.
    final scaler = MediaQuery.textScalerOf(context);
    final tileHeight = math.max(DemoControlGrid._tileHeight,
        (scaler.scale(16) + scaler.scale(14)) * 1.2 + 4 + 16);
    return Column(
      children: [
        for (var row = 0; row * 2 < tiles.length; row++) ...[
          if (row > 0) const SizedBox(height: DemoControlGrid._gap),
          Row(
            children: [
              Expanded(
                child: SizedBox(height: tileHeight, child: tiles[row * 2]),
              ),
              const SizedBox(width: DemoControlGrid._gap),
              Expanded(
                child: SizedBox(height: tileHeight, child: tiles[row * 2 + 1]),
              ),
            ],
          ),
        ],
      ],
    );
  }
}
