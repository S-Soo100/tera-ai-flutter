import 'dart:async';
import 'dart:math' as math;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/glass_palette.dart';
import '../../../../shared/widgets/figma_icon.dart';
import '../../../home/domain/running_timer.dart';
import '../../../home/domain/schedule_device.dart';
import '../../../home/presentation/widgets/cage_device_tile.dart';
import '../demo_state.dart';
import 'demo_device_sheet.dart';

/// 둘러보기 제어 그리드 — 실제 홈 `CageControlGrid`와 같은 [CageDeviceTile]
/// 2열 배치(타일 72, 갭 8). 순서도 실제와 같다: 환기팬 → 분무 → 온열매트 → LED.
///
/// **명령을 보내지 않는다.** 네 타일 모두 누르면 실제 앱과 같은 제어 시트
/// ([openDemoDeviceSheet])가 열리고, 상태는 시트 안 조작으로만
/// [demoStateProvider]에서 바뀐다. 그리드는 상태를 그리기만 한다 — 분무 종료·
/// 자동 꺼짐 같은 만료는 [DemoStateNotifier]가 쥔 Timer가 푼다.
/// - 환기팬·온열매트: 타이머로 켰으면 부제가 "켜짐 · N 뒤 꺼짐"
///   (꺼질 시각 − [demoClockProvider], 계획서 선택지 3A). 남은 시간이 있을
///   때만, 그리고 이 탭이 보일 때만 1초 [Timer.periodic]으로 다시 그린다.
/// - 온열매트: 데모 사육장은 허브라 켜고 끈다(실제 그리드처럼 켜짐이면 열 색).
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
  /// 남은 시간 부제를 다시 그리는 1초 tick — 꺼질 시각이 있고 이 탭이 보일
  /// 때만 돈다(숨긴 탭은 `TickerMode(false)`, DemoShell).
  Timer? _tick;

  /// 이 탭이 보이는가 — [TickerMode]를 따른다.
  bool _visible = true;

  @override
  void initState() {
    super.initState();
    // tick 시작·정지는 build 밖에서 — 상태가 바뀔 때와 보임이 바뀔 때만.
    ref.listenManual(demoStateProvider, (_, __) => _syncTick());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final visible = TickerMode.of(context);
    if (visible && !_visible) {
      // 숨긴 사이 지난 시각을 맞춘다 — 빌드 중 provider를 바꾸지 않게 프레임 뒤에.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _expireDue();
      });
    }
    _visible = visible;
    _syncTick();
  }

  @override
  void dispose() {
    _tick?.cancel();
    super.dispose();
  }

  /// 꺼질 시각이 지난 기기를 끈다 — 잠든 동안 멈춘 Timer 대신 벽시계로.
  void _expireDue() => ref
      .read(demoStateProvider.notifier)
      .expireDue(ref.read(demoClockProvider)());

  /// 꺼질 시각이 있고 보이면 1초 tick을 켜고, 아니면 끈다.
  void _syncTick() {
    final s = ref.read(demoStateProvider);
    final counting = _visible &&
        ((s.on.contains(DemoActuator.fan) && s.fanOffAt != null) ||
            (s.on.contains(DemoActuator.heatMat) && s.heatMatOffAt != null));
    if (counting) {
      _tick ??= Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) return;
        _expireDue();
        setState(() {});
      });
    } else {
      _tick?.cancel();
      _tick = null;
    }
  }

  void _open(ScheduleDevice device) => openDemoDeviceSheet(context, device);

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(demoStateProvider);
    final glass = context.glass;
    final fanOn = state.on.contains(DemoActuator.fan);
    final mistOn = state.misting;
    final heatMatOn = state.on.contains(DemoActuator.heatMat);
    final ledOn = state.on.contains(DemoActuator.led);
    final fanOffAt = fanOn ? state.fanOffAt : null;
    final heatMatOffAt = heatMatOn ? state.heatMatOffAt : null;
    final clock = ref.watch(demoClockProvider);
    final now = fanOffAt != null || heatMatOffAt != null ? clock() : null;

    String onOff(bool on) => (on ? 'device_state_on' : 'device_state_off').tr();
    // 실제 그리드 `fanStatus`와 같은 문구 — 타이머가 돌면 남은 시간.
    String timedStatus(bool on, DateTime? offAt) {
      if (offAt == null || now == null) return onOff(on);
      final left = offAt.difference(now);
      return 'home_tile_on_with_fmt'.tr(args: [
        'home_tile_off_in_fmt'.tr(args: [
          formatCountdownShort(left.isNegative ? Duration.zero : left)
        ])
      ]);
    }

    final tiles = <Widget>[
      CageDeviceTile(
        key: DemoControlGrid.ventFanKey,
        name: 'device_vent_fan'.tr(),
        status: timedStatus(fanOn, fanOffAt),
        glyph: FigmaIcon.metric(fanOn ? FigmaIcons.fanOn : FigmaIcons.fanOff,
            size: 40),
        active: fanOn,
        tileColor: fanOn ? glass.deviceFanBg : glass.surfaceTint,
        iconCircleColor: fanOn ? glass.deviceFan : glass.deviceOff,
        onTap: () => _open(ScheduleDevice.fan),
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
        onTap: () => _open(ScheduleDevice.mist),
      ),
      // 온열매트(fan2) — 실제 그리드 ③과 같은 색(cage_control_grid.dart).
      CageDeviceTile(
        key: DemoControlGrid.heatMatKey,
        name: 'device_cool_fan'.tr(),
        status: timedStatus(heatMatOn, heatMatOffAt),
        glyph: FigmaIcon.metric(
            heatMatOn ? FigmaIcons.heatOn : FigmaIcons.heatOff,
            size: 40),
        active: heatMatOn,
        tileColor: heatMatOn ? glass.deviceHeatBg : glass.surfaceTint,
        iconCircleColor: heatMatOn ? glass.deviceHeat : glass.deviceOff,
        onTap: () => _open(ScheduleDevice.cool),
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
        onTap: () => _open(ScheduleDevice.led),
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
