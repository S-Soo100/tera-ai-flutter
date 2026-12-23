import 'dart:async';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/glass_palette.dart';
import '../../../../shared/domain/env_thresholds.dart';
import '../../../../shared/domain/num_format.dart';
import '../../../home/domain/auto_env.dart';
import '../../../home/domain/fan_timer_duration.dart';
import '../../../home/domain/mist_duration.dart';
import '../../../home/domain/running_timer.dart' show formatCountdownShort;
import '../../../home/domain/schedule_device.dart';
import '../../../home/presentation/widgets/auto_env_toggle.dart';
import '../../../home/presentation/widgets/control/control_parts.dart';
import '../../../home/presentation/widgets/control/control_stepper.dart';
import '../../../home/presentation/widgets/device_sheet_parts.dart';
import '../../../home/presentation/widgets/schedule_device_badge.dart';
import '../../../home/presentation/widgets/schedule_editor_sheet.dart';
import '../../../my_cage/presentation/widgets/management_widgets.dart';
import '../demo_notice.dart';
import '../demo_state.dart';

/// 둘러보기의 새 제어 시트(통합제어) — 실제 `ControlSheet`와 같은 부품으로
/// 그리고 [demoStateProvider]만 바꾼다. **명령을 보내지 않는다.**
///
/// 실제와 같은 것: 꺼져 있으면 시간은 고르기만 한다. '계속'으로 켜진 환기팬·
/// LED는 [_adjustDelay] 뒤 새 시간이 걸리고, 타이머가 도는 동안과 켜진 온열
/// 매트는 시간이 잠긴다. 끄기는 언제나 된다. LED 밝기는 지금 데모처럼 없다.
///
/// 다른 것: 분무는 실행 취소 2초 없이 바로 시작하고, 예약 저장은 가입 유도다.
class DemoControlSheet extends ConsumerStatefulWidget {
  const DemoControlSheet({super.key, required this.device})
      : assert(device != ScheduleDevice.heater);

  final ScheduleDevice device;

  static const mistStartKey = Key('demo_control_sheet_mist_start');
  static const addScheduleKey = Key('demo_control_sheet_add_schedule');
  static const saveScheduleKey = Key('demo_control_sheet_save_schedule');

  @override
  ConsumerState<DemoControlSheet> createState() => _DemoControlSheetState();
}

class _DemoControlSheetState extends ConsumerState<DemoControlSheet> {
  /// 실제 시트의 `kControlAdjustDelay`와 같다(그 파일은 데모가 가져올 수 없다).
  static const _adjustDelay = Duration(milliseconds: 1500);

  DeviceControlTab _tab = DeviceControlTab.immediate;

  /// 예약 탭에서 편집기가 열려 있는가.
  bool _editing = false;
  ScheduleDraft? _draft;

  /// 이 시트에서 고른 작동 시간(null = 계속)과 분사 시간.
  late FanTimerDuration? _time;
  late MistDuration _mist;

  /// 켜진 채 바꾼 시간이 걸리기를 기다리는 중.
  Timer? _adjust;

  /// 남은 시간을 다시 그리는 1초 tick.
  Timer? _tick;

  DemoActuator get _actuator => switch (widget.device) {
        ScheduleDevice.fan => DemoActuator.fan,
        ScheduleDevice.cool => DemoActuator.heatMat,
        ScheduleDevice.led => DemoActuator.led,
        _ => DemoActuator.mist,
      };

  List<FanTimerDuration?> get _choices => [
        ...switch (widget.device) {
          ScheduleDevice.cool =>
            FanTimerDuration.heaterChoices(kDemoFan2TimerMaxMs),
          ScheduleDevice.led => FanTimerDuration.ledChoices(kDemoLedTimerMaxMs),
          _ => FanTimerDuration.ventilationChoices,
        },
        null,
      ];

  DemoStateNotifier get _notifier => ref.read(demoStateProvider.notifier);

  @override
  void initState() {
    super.initState();
    final s = ref.read(demoStateProvider);
    _time = s.choiceOf(_actuator);
    _mist = s.mistChoice;
    ref.listenManual(demoStateProvider, (_, __) => _syncTick());
    _syncTick();
  }

  @override
  void dispose() {
    // 닫히면 기다리던 시간은 걸지 않는다.
    _adjust?.cancel();
    _tick?.cancel();
    super.dispose();
  }

  void _syncTick() {
    if (ref.read(demoStateProvider).offAtOf(_actuator) == null) {
      _tick?.cancel();
      _tick = null;
      return;
    }
    _tick ??= Timer.periodic(const Duration(seconds: 1), (_) {
      _notifier.expireDue(ref.read(demoClockProvider)());
      setState(() {});
    });
  }

  void _power(bool on) {
    _adjust?.cancel();
    _adjust = null;
    if (on) {
      _notifier.turnOn(_actuator, duration: _time);
    } else {
      _notifier.turnOff(_actuator);
    }
    showDemoNotice(context);
  }

  void _step(int delta) {
    setState(() => _time = cycleChoice(_choices, _time, delta));
    if (!ref.read(demoStateProvider).on.contains(_actuator)) return;
    _adjust?.cancel();
    _adjust = Timer(_adjustDelay, () {
      _adjust = null;
      // 한 바퀴 돌아 '계속'으로 왔으면 바뀐 것이 없다.
      if (_time == null) return;
      _notifier.turnOn(_actuator, duration: _time);
      showDemoNotice(context);
    });
  }

  void _startMist() {
    if (_notifier.startMist(_mist)) showDemoNotice(context);
  }

  void _edit(bool open) => setState(() {
        _editing = open;
        _draft = null;
      });

  Color get _accent =>
      scheduleDeviceColor(context, widget.device) ?? context.glass.textPrimary;

  @override
  Widget build(BuildContext context) {
    final scheduled = _tab == DeviceControlTab.scheduled;
    return PopScope(
      canPop: !scheduled || !_editing,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _edit(false);
      },
      child: ControlSheetFrame(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DeviceSheetSegment(
                tab: _tab,
                onChanged: (t) {
                  // 예약 탭을 다시 누르면 목록으로 간다.
                  if (t == _tab) return _edit(false);
                  setState(() => _tab = t);
                }),
            const SizedBox(height: kControlGap),
            if (scheduled)
              ..._schedule()
            else if (widget.device == ScheduleDevice.mist)
              ..._mistRows()
            else
              ..._powerRows(),
          ],
        ),
      ),
    );
  }

  // ── 일반 ──

  List<Widget> _powerRows() {
    final state = ref.watch(demoStateProvider);
    final on = state.on.contains(_actuator);
    final offAt = state.offAtOf(_actuator);
    final left = offAt?.difference(ref.watch(demoClockProvider)());
    final isMat = widget.device == ScheduleDevice.cool;
    final locked = on && (isMat || offAt != null);
    return [
      ControlListCard(children: [
        ControlStepper(
          label: 'control_run_time'.tr(),
          value: (_time?.labelKey ?? 'home_fan_steady_on').tr(),
          onPrev: locked ? null : () => _step(-1),
          onNext: locked ? null : () => _step(1),
        ),
      ]),
      const SizedBox(height: kControlGap),
      ControlPowerRow(
        label: left != null && left > Duration.zero
            ? 'control_on_ends_in'.tr(args: [formatCountdownShort(left)])
            : (on ? 'device_state_on' : 'device_state_off').tr(),
        on: on,
        accent: _accent,
        onChanged: _power,
      ),
      if (isMat) ...[
        if (on) ControlHint('home_heater_locked_hint'.tr()),
        ControlHint('home_heater_spec_hint'.tr()),
      ],
      if (widget.device == ScheduleDevice.fan)
        ..._auto(
          label: 'auto_vent_label'.tr(),
          // 미설정 계정과 같은 기본 적정 범위(서버 판정도 같다).
          description: 'auto_vent_desc'.tr(args: [
            formatCompact(EnvRange.humidDefault.max),
            formatCompact(EnvRange.tempDefault.max),
          ]),
          value: state.autoVent,
          toggle: _notifier.toggleAutoVent,
        ),
    ];
  }

  List<Widget> _mistRows() {
    final state = ref.watch(demoStateProvider);
    void step(int delta) =>
        setState(() => _mist = cycleChoice(MistDuration.values, _mist, delta));
    return [
      ControlListCard(children: [
        ControlStepper(
          label: 'home_mist_duration_label'.tr(),
          value: 'home_mist_seconds'.tr(args: ['${_mist.seconds}']),
          onPrev: state.misting ? null : () => step(-1),
          onNext: state.misting ? null : () => step(1),
        ),
      ]),
      const SizedBox(height: kControlGap),
      DeviceSheetCta(
          key: DemoControlSheet.mistStartKey,
          label: 'home_mist_start_once'.tr(),
          color: _accent,
          onPressed: state.misting ? null : _startMist),
      ..._auto(
        label: 'auto_mist_label'.tr(),
        description: 'auto_mist_desc'
            .tr(args: [formatCompact(EnvRange.humidDefault.min)]),
        value: state.autoMist,
        toggle: _notifier.toggleAutoMist,
      ),
    ];
  }

  List<Widget> _auto({
    required String label,
    required String description,
    required bool value,
    required VoidCallback toggle,
  }) =>
      [
        if (kAutoEnvReleased) ...[
          const ControlDivider(),
          AutoEnvToggle(
            label: label,
            description: description,
            value: value,
            enabled: true,
            loading: false,
            accent: _accent,
            onChanged: (_) {
              toggle();
              showDemoNotice(context);
            },
          ),
        ],
      ];

  // ── 예약 ──

  /// 데모에는 저장된 예약이 없다. 저장은 계정이 필요해 가입 유도다.
  List<Widget> _schedule() => _editing
      ? [
          ScheduleEditorBody(
            device: widget.device,
            matSpan: true,
            layout: ScheduleEditorLayout.sheet,
            onChanged: (d) {
              if (mounted) setState(() => _draft = d);
            },
          ),
          const SizedBox(height: kControlGap),
          DeviceSheetCta(
              key: DemoControlSheet.saveScheduleKey,
              label: 'home_sheet_save_schedule'.tr(),
              color: _accent,
              onPressed:
                  _draft == null ? null : () => showDemoSignupModal(context)),
        ]
      : [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 24),
            child: Text('routine_schedule_empty'.tr(),
                textAlign: TextAlign.center,
                style: managementStyle(context,
                    size: 14, color: context.glass.textTertiary)),
          ),
          DeviceSheetCta(
              key: DemoControlSheet.addScheduleKey,
              label: 'home_sheet_add_schedule'.tr(),
              color: _accent,
              onPressed: () => _edit(true)),
        ];
}
