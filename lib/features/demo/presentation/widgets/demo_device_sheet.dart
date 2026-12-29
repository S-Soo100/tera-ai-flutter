import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/config/feature_flags.dart';
import '../../../../core/theme/glass_palette.dart';
import '../../../../shared/domain/env_thresholds.dart';
import '../../../../shared/domain/num_format.dart';
import '../../../home/domain/auto_env.dart';
import '../../../home/domain/fan_timer_duration.dart';
import '../../../home/domain/mist_duration.dart';
import '../../../home/domain/schedule_device.dart';
import '../../../home/presentation/widgets/auto_env_toggle.dart';
import '../../../home/presentation/widgets/device_sheet_parts.dart';
import '../../../home/presentation/widgets/schedule_device_badge.dart';
import '../../../home/presentation/widgets/schedule_editor_sheet.dart';
import '../../../my_cage/presentation/widgets/management_widgets.dart';
import '../demo_notice.dart';
import '../demo_state.dart';
import 'demo_control_sheet.dart';

/// 둘러보기 제어 시트를 연다 — 환기팬·분무·온열 매트(fan2)·LED만.
///
/// 실제 `openDeviceControlSheet`와 같은 [showDeviceSheet] 옵션(루트 내비게이터·
/// 투명 배리어)이다. 릴레이 히터(`ScheduleDevice.heater`)는 데모에 없다 —
/// 히터 켜기 진입점을 만들지 않는다(CLAUDE.md).
///
/// 통합제어 스위치가 켜져 있으면 새 디자인([DemoControlSheet])이다.
Future<void> openDemoDeviceSheet(BuildContext context, ScheduleDevice device) {
  if (_actuatorOf(device) == null) {
    assert(false, '데모 시트는 환기팬·분무·온열 매트·LED만: $device');
    return Future<void>.value();
  }
  return showDeviceSheet<void>(
      context,
      (_) => Consumer(
          builder: (_, ref, __) => ref.watch(integratedControlProvider)
              ? DemoControlSheet(device: device)
              : DemoDeviceSheet(device: device)));
}

DemoActuator? _actuatorOf(ScheduleDevice device) => switch (device) {
      ScheduleDevice.fan => DemoActuator.fan,
      ScheduleDevice.mist => DemoActuator.mist,
      ScheduleDevice.cool => DemoActuator.heatMat,
      ScheduleDevice.led => DemoActuator.led,
      ScheduleDevice.heater => null,
    };

/// 둘러보기 제어 시트 — 실제 `DeviceControlSheet`와 같은 부품
/// ([DeviceSheetFrame]·[DeviceSheetSegment]·[DeviceSheetPowerRow]·
/// [DeviceSheetCta]·[ScheduleChoiceChip]·[AutoEnvToggle]·[ScheduleEditorBody])
/// 으로 그린다.
///
/// **명령을 보내지 않는다.** [demoStateProvider]만 읽고 쓰고, 바뀔 때마다
/// [showDemoNotice]로 "실제 기기에는 전달되지 않아요"를 알린다.
/// - 칩 선택은 이 시트 안 상태다. 시작값은 [DemoState]의 마지막으로 켠(분사한)
///   값이고, 켜기·분사에 성공했을 때만 [DemoState]에 남는다 — 꺼진 채 칩만
///   바꾸고 닫으면 다음에 열 때 이전 값이다(실제와 같다).
/// - 켜진 환기팬에서 다른 칩 → 그 값으로 다시 켠다(타이머 교체), 같은 칩 → 무시.
/// - 켜진 온열 매트는 시간 칩이 잠긴다. 켤 때 확인 모달은 없다(2026-12-03 사용자
///   결정 — 과열 경고는 권장사양 문구).
/// - 분무: 2초 실행 취소 창 없이 바로 '분무 중', 그 동안 칩·시작이 잠긴다.
/// - 예약 탭: 편집기 + [예약 저장] → 가입 유도([showDemoSignupModal]).
/// - LED: 밝기 슬라이더 없음(운영 기기 전부 미지원).
class DemoDeviceSheet extends ConsumerStatefulWidget {
  const DemoDeviceSheet({super.key, required this.device})
      : assert(device != ScheduleDevice.heater);

  final ScheduleDevice device;

  static const mistStartKey = Key('device_sheet_mist_start');
  static const saveScheduleKey = Key('device_sheet_save_schedule');
  static const autoVentKey = Key('auto_vent_toggle');
  static const autoMistKey = Key('auto_mist_toggle');
  static const autoVentDividerKey = Key('auto_vent_divider');
  static const autoMistDividerKey = Key('auto_mist_divider');
  static Key fanChipKey(FanTimerDuration d) => Key('fan_timer_${d.minutes}');
  static const steadyChipKey = Key('fan_steady_on');
  static Key mistChipKey(MistDuration d) => Key('mist_duration_${d.seconds}');

  @override
  ConsumerState<DemoDeviceSheet> createState() => _DemoDeviceSheetState();
}

class _DemoDeviceSheetState extends ConsumerState<DemoDeviceSheet> {
  DeviceControlTab _tab = DeviceControlTab.immediate;

  /// 이 시트에서 고른 작동 시간(null = 계속) — 환기팬·온열 매트.
  late FanTimerDuration? _fanChoice;

  /// 이 시트에서 고른 분사 시간.
  late MistDuration _mistChoice;

  /// 예약 편집기 초안 — 없으면 [예약 저장] 비활성.
  ScheduleDraft? _draft;

  DemoActuator get _actuator => _actuatorOf(widget.device)!;

  @override
  void initState() {
    super.initState();
    final s = ref.read(demoStateProvider);
    _fanChoice =
        widget.device == ScheduleDevice.cool ? s.heatMatChoice : s.fanChoice;
    _mistChoice = s.mistChoice;
  }

  DemoStateNotifier get _notifier => ref.read(demoStateProvider.notifier);

  void _power(bool on) {
    if (on) {
      _notifier.turnOn(_actuator,
          duration: widget.device == ScheduleDevice.led ? null : _fanChoice);
    } else {
      _notifier.turnOff(_actuator);
    }
    showDemoNotice(context);
  }

  void _fanChip(FanTimerDuration? d, bool on) {
    // 꺼져 있으면 선택만(안내 없음).
    if (!on) {
      setState(() => _fanChoice = d);
      return;
    }
    // 켜진 온열 매트는 시간 칩이 잠긴다 — 바꾸려면 끄고 다시 켠다.
    if (widget.device == ScheduleDevice.cool) return;
    // 켜진 채 같은 칩은 무시한다(실제도 같은 명령을 다시 보내지 않는다).
    if (d == _fanChoice) return;
    setState(() => _fanChoice = d);
    _notifier.turnOn(_actuator, duration: d);
    showDemoNotice(context);
  }

  void _startMist() {
    if (!_notifier.startMist(_mistChoice)) return;
    showDemoNotice(context);
  }

  Color _accent(BuildContext context) =>
      scheduleDeviceColor(context, widget.device) ?? context.glass.textPrimary;

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(demoStateProvider);
    final accent = _accent(context);
    return DeviceSheetFrame(
      child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DeviceSheetSegment(
                tab: _tab,
                onChanged: (t) => setState(() {
                      _tab = t;
                      _draft = null;
                    })),
            const SizedBox(height: 24),
            if (_tab == DeviceControlTab.immediate)
              _immediate(context, state, accent)
            else
              _scheduled(context, accent),
          ]),
    );
  }

  // ── 즉시 ──────────────────────────────────────────────────────────

  Widget _immediate(BuildContext context, DemoState state, Color accent) {
    if (widget.device == ScheduleDevice.mist) return _mist(context, state);
    final on = state.on.contains(_actuator);
    final children = <Widget>[
      DeviceSheetPowerRow(
          label: 'home_sheet_power_fmt'
              .tr(args: [(on ? 'device_state_on' : 'device_state_off').tr()]),
          on: on,
          accent: accent,
          onChanged: _power),
    ];
    switch (widget.device) {
      case ScheduleDevice.fan:
        children.addAll([
          const SizedBox(height: 24),
          ScheduleSection(
              label: 'home_fan_duration_label'.tr(),
              gap: 8,
              child: _chipRow(FanTimerDuration.ventilationChoices, accent,
                  on: on, enabled: true)),
        ]);
        if (kAutoEnvReleased) {
          children.addAll(_autoEnvSection(
              context,
              AutoEnvToggle(
                key: DemoDeviceSheet.autoVentKey,
                label: 'auto_vent_label'.tr(),
                // 미설정 계정과 같은 기획 v4 기본 적정 범위(서버 판정도 같다).
                description: 'auto_vent_desc'.tr(args: [
                  formatCompact(EnvRange.humidDefault.max),
                  formatCompact(EnvRange.tempDefault.max),
                ]),
                value: state.autoVent,
                enabled: true,
                loading: false,
                accent: accent,
                onChanged: (_) {
                  _notifier.toggleAutoVent();
                  showDemoNotice(context);
                },
              ),
              DemoDeviceSheet.autoVentDividerKey));
        }
      case ScheduleDevice.cool:
        final hint = managementStyle(context,
            size: 14, color: context.glass.textTertiary);
        children.addAll([
          const SizedBox(height: 24),
          ScheduleSection(
              label: 'home_fan_duration_label'.tr(),
              gap: 8,
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _chipRow(
                        FanTimerDuration.heaterChoices(kDemoFan2TimerMaxMs),
                        accent,
                        on: on,
                        enabled: !on),
                    const SizedBox(height: 8),
                    Padding(
                        padding: const EdgeInsets.only(left: 12),
                        child: Text('home_heater_spec_hint'.tr(),
                            key: const Key('heater_spec_hint'), style: hint)),
                    if (on) ...[
                      const SizedBox(height: 8),
                      Padding(
                          padding: const EdgeInsets.only(left: 12),
                          child: Text('home_heater_locked_hint'.tr(),
                              key: const Key('heater_locked_hint'),
                              style: hint)),
                    ],
                  ])),
        ]);
      default:
        // LED — 전원 줄만(밝기 슬라이더 없음).
        break;
    }
    return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch, children: children);
  }

  /// 시간 칩들 + 80폭 "계속" 칩(실제 시트와 같은 줄).
  Widget _chipRow(List<FanTimerDuration> choices, Color accent,
      {required bool on, required bool enabled}) {
    return Row(children: [
      for (final (i, d) in choices.indexed) ...[
        if (i > 0) const SizedBox(width: 4),
        Expanded(
            child: ScheduleChoiceChip(
                key: DemoDeviceSheet.fanChipKey(d),
                label: d.labelKey.tr(),
                selected: _fanChoice == d,
                accent: accent,
                enabled: enabled,
                onTap: () => _fanChip(d, on))),
      ],
      if (choices.isNotEmpty) const SizedBox(width: 4),
      SizedBox(
          width: 80,
          child: ScheduleChoiceChip(
              key: DemoDeviceSheet.steadyChipKey,
              label: 'home_fan_steady_on'.tr(),
              selected: _fanChoice == null,
              accent: accent,
              enabled: enabled,
              onTap: () => _fanChip(null, on))),
    ]);
  }

  /// 분사 시간 칩 → [1회 분사 시작] → 자동 분무(실제 시트와 같은 순서).
  Widget _mist(BuildContext context, DemoState state) {
    final color = context.glass.humidAccent;
    final running = state.misting;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ScheduleSection(
          label: 'home_mist_duration_label'.tr(),
          gap: 8,
          child: Row(children: [
            for (final (i, d) in MistDuration.values.indexed) ...[
              if (i > 0) const SizedBox(width: 4),
              Expanded(
                  child: ScheduleChoiceChip(
                      key: DemoDeviceSheet.mistChipKey(d),
                      label: 'home_mist_seconds'.tr(args: ['${d.seconds}']),
                      selected: _mistChoice == d,
                      accent: color,
                      enabled: !running,
                      onTap: () => setState(() => _mistChoice = d))),
            ],
          ])),
      const SizedBox(height: 24),
      DeviceSheetCta(
          key: DemoDeviceSheet.mistStartKey,
          label: 'home_mist_start_once'.tr(),
          color: color,
          onPressed: running ? null : _startMist),
      if (kAutoEnvReleased)
        ..._autoEnvSection(
            context,
            AutoEnvToggle(
              key: DemoDeviceSheet.autoMistKey,
              label: 'auto_mist_label'.tr(),
              description: 'auto_mist_desc'
                  .tr(args: [formatCompact(EnvRange.humidDefault.min)]),
              value: state.autoMist,
              enabled: true,
              loading: false,
              accent: color,
              onChanged: (_) {
                _notifier.toggleAutoMist();
                showDemoNotice(context);
              },
            ),
            DemoDeviceSheet.autoMistDividerKey),
    ]);
  }

  /// 위 내용 → 24 → 1px 선(내용 폭 전체) → 20 → 자동 토글(실제 시트와 같은 틀).
  List<Widget> _autoEnvSection(
          BuildContext context, Widget auto, Key dividerKey) =>
      [
        const SizedBox(height: 24),
        ColoredBox(
            key: dividerKey,
            color: context.glass.outline,
            child: const SizedBox(height: 1)),
        const SizedBox(height: 20),
        auto,
      ];

  // ── 예약 ──────────────────────────────────────────────────────────

  /// 데모엔 예약이 없다 — 실제 빈 목록처럼 바로 편집기를 보인다. 저장은
  /// 계정이 필요해 가입 유도.
  Widget _scheduled(BuildContext context, Color accent) {
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ScheduleEditorBody(
          key: ValueKey('demo-sheet-editor-${widget.device.name}'),
          device: widget.device,
          coolDurations: widget.device == ScheduleDevice.cool
              ? ScheduleDevice.coolDurationsFor(kDemoFan2TimerMaxMs)
              : null,
          onChanged: (d) {
            if (!mounted) return;
            setState(() => _draft = d);
          }),
      const SizedBox(height: 24),
      DeviceSheetCta(
          key: DemoDeviceSheet.saveScheduleKey,
          label: 'home_sheet_save_schedule'.tr(),
          color: accent,
          onPressed:
              _draft == null ? null : () => showDemoSignupModal(context)),
    ]);
  }
}
