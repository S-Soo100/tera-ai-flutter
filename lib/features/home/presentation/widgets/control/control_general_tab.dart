import 'dart:async';

import 'package:clock/clock.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../../core/theme/glass_palette.dart';
import '../../../../../shared/domain/fan_actuator.dart';
import '../../../../../shared/domain/num_format.dart';
import '../../../../../shared/providers/clock_providers.dart';
import '../../../../my_cage/domain/actuator_state.dart';
import '../../../../my_cage/domain/device_command.dart';
import '../../../../my_cage/domain/device_settings.dart';
import '../../../../my_cage/presentation/device_settings_providers.dart';
import '../../../../my_cage/presentation/supabase_module_providers.dart';
import '../../../domain/actuator_activity.dart';
import '../../../domain/fan_timer_duration.dart';
import '../../../domain/mist_duration.dart';
import '../../../domain/running_timer.dart' show formatCountdownShort;
import '../../../domain/schedule_device.dart';
import '../../auto_env_providers.dart';
import '../../cage_control_actions.dart';
import '../../control_pending.dart';
import '../../device_run_providers.dart';
import '../../home_control_providers.dart';
import '../auto_env_toggle.dart';
import '../control_feedback.dart';
import '../device_sheet_parts.dart';
import '../schedule_device_badge.dart' show scheduleDeviceColor;
import 'control_parts.dart';
import 'control_stepper.dart';

/// 켜진 채 시간을 바꿀 때 마지막 조작부터 보내기까지. 화살표를 누를 때마다
/// 보내면 기기가 연타를 `busy`로 거절한다.
const kControlAdjustDelay = Duration(milliseconds: 1500);

/// 고른 작동 시간. 안쪽 null은 '계속'이고, 이 레코드가 null이면 "고른 것이
/// 없음/모름"이다.
typedef _Time = ({FanTimerDuration? value});

/// 새 개별 시트의 '일반' 탭.
///
/// 시작·정지는 전원 스위치가 한다. 꺼져 있을 때 시간·밝기는 고르기만 하고,
/// 켜진 채 바꾸면 시간은 [kControlAdjustDelay] 뒤, 밝기는 손을 뗄 때 보낸다.
/// 타이머·예약이 도는 동안과 이력을 모를 때는 시간이 잠긴다. **끄기는 연결돼
/// 있고 다른 명령을 확인하는 중이 아니면 언제나 된다.**
class ControlGeneralTab extends StatelessWidget {
  const ControlGeneralTab(
      {super.key, required this.deviceId, required this.device})
      : assert(device != ScheduleDevice.heater, '릴레이 히터는 새 시트에 없다(R25)');

  final String deviceId;
  final ScheduleDevice device;

  @override
  Widget build(BuildContext context) => device == ScheduleDevice.mist
      ? _MistGeneral(deviceId: deviceId)
      : _PowerGeneral(deviceId: deviceId, device: device);
}

/// 기기와의 연결 — 텔레메트리를 한 번도 못 받았으면 '확인 중'이다. 켜져
/// 있는지 모르는 채 켜면 돌던 온열 매트의 타이머가 '계속'으로 바뀐다.
ModuleLink _watchLink(WidgetRef ref, String deviceId) {
  final received = ref.watch(telemetryStreamProvider(deviceId)
      .select((t) => t.hasValue || t.hasError));
  final online = ref.watch(moduleOnlineProvider(deviceId));
  final link = ref.watch(moduleLinkProvider(deviceId));
  if (online) return received ? ModuleLink.online : ModuleLink.unknown;
  return link == ModuleLink.unknown ? ModuleLink.unknown : ModuleLink.offline;
}

// ── 환기팬 · LED · 온열 매트 ─────────────────────────────────────────

class _PowerGeneral extends ConsumerStatefulWidget {
  const _PowerGeneral({required this.deviceId, required this.device});

  final String deviceId;
  final ScheduleDevice device;

  @override
  ConsumerState<_PowerGeneral> createState() => _PowerGeneralState();
}

class _PowerGeneralState extends ConsumerState<_PowerGeneral> {
  /// 화살표로 고른 시간. 꺼져 있으면 켤 때 쓰고, 켜져 있으면 보낼 때까지의
  /// 값이다.
  _Time? _picked;

  /// 이 시트가 보낸 시간. 이력이 아직 따라오지 않았거나, 밝기를 바꾸며 남은
  /// 시간으로 다시 걸어 이력의 길이가 고른 값과 달라졌을 때 보여 준다.
  _Time? _sent;

  /// 켜진 채 바꾼 시간이 나가기를 기다리는 중.
  Timer? _adjust;

  /// 바꾼 시간을 보내고 이력이 따라오기를 기다리는 중 — 시간만 잠근다.
  bool _applying = false;

  /// 명령 왕복 중 — 두 번 보내지 않는다.
  bool _sending = false;

  /// 슬라이더로 고른 밝기. null이면 기기가 보고한 값.
  double? _brightness;

  /// 아직 보내지 않은 밝기 변경의 직전 값 — 실패하면 여기로 되돌린다.
  double? _brightnessBefore;

  String get _id => widget.deviceId;
  bool get _isLed => widget.device == ScheduleDevice.led;
  bool get _isMat => widget.device == ScheduleDevice.cool;
  RunKey get _runKey => (deviceId: _id, device: widget.device);

  FanActuator get _actuator =>
      _isMat ? FanActuator.cooling : FanActuator.ventilation;

  /// 직전 값 저장 키. 환기팬·온열 매트는 지금 시트와 같은 값을 쓴다.
  String get _storeKey => _isLed ? '$_id:led' : _actuator.storageKey(_id);

  /// build에서 watch한 값. 콜백은 이것을 읽는다.
  List<FanTimerDuration?> _choices = const [];
  bool _dimmable = false;
  bool _matAvailable = true;
  ModuleLink _link = ModuleLink.unknown;

  @override
  void dispose() {
    // 시트가 닫히거나 예약 탭으로 가면 기다리던 시간은 보내지 않는다.
    _adjust?.cancel();
    super.dispose();
  }

  bool get _busy =>
      _sending ||
      ref.read(controlPendingProvider(_id)) != null ||
      ref.read(mistPendingProvider(_id));

  List<FanTimerDuration?> _watchChoices() {
    final times = switch (widget.device) {
      ScheduleDevice.fan => FanTimerDuration.ventilationChoices,
      ScheduleDevice.cool => FanTimerDuration.heaterChoices(
          ref.watch(fan2TimerMaxMsForProvider(_id))),
      ScheduleDevice.led =>
        FanTimerDuration.ledChoices(ref.watch(ledTimerMaxMsForProvider(_id))),
      _ => const <FanTimerDuration>[],
    };
    return times.isEmpty ? const [] : [...times, null];
  }

  /// 꺼져 있을 때의 시간: 고른 값 → 저장된 직전 값 → '계속'. 지금 기기가 못
  /// 쓰는 값(다른 허브에서 저장한 시간)은 건너뛴다.
  FanTimerDuration? _offTime() {
    if (_picked case final p? when _choices.contains(p.value)) return p.value;
    final store = ref.read(fanChoiceStoreProvider);
    if (!store.hasSaved(_storeKey)) return null;
    final saved = store.load(_storeKey);
    return _choices.contains(saved) ? saved : null;
  }

  /// 이력이 말하는, 지금 도는 시간. 모르거나 선택지에 없는 길이면 null.
  _Time? _runningTime(DeviceRunState run, DateTime now) {
    final a = run.activity;
    if (!run.isOn || !run.activityKnown || a == null) return null;
    final end = a.endsAt;
    if (end == null) return (value: null);
    // 끝났는데 아직 켜짐(서버의 끄기가 늦거나 못 간 LED)은 '계속'과 같다.
    if (!end.isAfter(now) && !_isMat) return (value: null);
    for (final d in FanTimerDuration.values) {
      if (Duration(minutes: d.minutes) == a.duration) return (value: d);
    }
    return null;
  }

  double _reportedBrightness() {
    final t = ref.read(telemetryStreamProvider(_id)).valueOrNull;
    final reported = t?.led == ActuatorState.on ? t?.ledBrightness : null;
    final seed = reported != null && reported > 0 ? reported : 60;
    return ((seed / 10).round() * 10).clamp(20, 100).toDouble();
  }

  // ── 보내기 ──

  Future<bool> _locked(Future<bool> Function() send) async {
    if (_busy) return false;
    setState(() => _sending = true);
    try {
      return await send();
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  /// 고른 시간으로 켠다(켜져 있으면 다시 건다). 기기가 받아들였는지 돌려준다.
  ///
  /// [restart]는 타이머가 도는 환기팬이다 — 껐다가 켠다.
  Future<bool> _sendOn(FanTimerDuration? time,
          {required bool wasOn, bool restart = false}) =>
      _locked(() async {
        // await 뒤에는 시트가 닫혀 ref를 못 쓸 수 있어 먼저 잡는다.
        final store = ref.read(fanChoiceStoreProvider);
        final remember = _choices.isNotEmpty;
        final sending = _isLed
            ? _sendLed(time == null ? null : Duration(minutes: time.minutes))
            : startFan(context, ref, _id, time,
                actuator: _actuator, wasOn: wasOn, restart: restart);
        final ok = await sending;
        // 기기가 받아들인 값만 기억한다.
        if (ok && remember) await store.save(_storeKey, time);
        return ok;
      });

  /// [runId]는 이어받을 일괄 실행 id. 밝기만 바꿀 때만 준다.
  Future<bool> _sendLed(Duration? duration, {String? runId}) => sendCageCommand(
        context,
        ref,
        _id,
        CommandAction.ledOn,
        device: ScheduleDevice.led,
        // 꺼져 있던 것만 상태 변화로 확인한다. 켜졌거나 모르면 ACK로.
        expectOn:
            ref.read(deviceRunStateProvider(_runKey)).state == ActuatorState.off
                ? true
                : null,
        payload: ledCommandPayload(
            on: true,
            dimmable: _dimmable,
            brightness: (_brightness ?? _reportedBrightness()).round(),
            // 상한을 보고하지 않는 기기에는 시간을 싣지 않는다.
            duration: _choices.isEmpty ? null : duration),
        sourceId: runId,
      );

  Future<void> _power(bool on) async {
    if (_busy) return;
    _adjust?.cancel();
    _adjust = null;
    if (!on) {
      setState(() => _sent = null);
      await _locked(() async {
        if (!_isLed) {
          await stopFan(context, ref, _id, actuator: _actuator);
          return true;
        }
        final known = ref.read(deviceRunStateProvider(_runKey)).isOn;
        return sendCageCommand(context, ref, _id, CommandAction.ledOff,
            device: ScheduleDevice.led, expectOn: known ? false : null);
      });
      return;
    }
    if (_isMat && !_matAvailable) return;
    if (ref.read(deviceRunStateProvider(_runKey)).isOn) return;
    final time = _offTime();
    _sent = (value: time);
    final ok = await _sendOn(time, wasOn: false);
    if (!ok && mounted) setState(() => _sent = null);
  }

  void _step(int delta, _Time? from, {required bool on}) {
    setState(() {
      // 자동 환기가 켠 시간(from이 null)은 '계속' 자리에서 출발한다 — 앞이
      // 가장 짧은 시간, 뒤가 가장 긴 시간이다.
      _picked = (value: cycleChoice(_choices, from?.value, delta));
      if (on) _scheduleAdjust();
    });
  }

  void _scheduleAdjust() {
    _adjust?.cancel();
    _adjust = Timer(kControlAdjustDelay, _applyAdjust);
  }

  /// 켜진 채 바꾼 시간(과 그 사이 바꾼 밝기)을 한 번에 보낸다.
  Future<void> _applyAdjust() async {
    _adjust = null;
    final picked = _picked;
    final run = ref.read(deviceRunStateProvider(_runKey));
    final now = clock.now();
    // 기다리는 사이 꺼졌으면 고른 값은 다음에 켤 때 쓴다.
    if (picked == null || !run.isOn) return setState(() {});
    // 그 사이 예약·다른 폰이 타이머를 걸었거나 연결이 끊겼으면 보내지 않는다.
    if (_busy || _link != ModuleLink.online || run.timeLocked(now)) {
      return _revertAdjust();
    }
    final auto = run.activity?.origin == ActivityOrigin.auto;
    if (!auto &&
        picked == _runningTime(run, now) &&
        _brightnessBefore == null) {
      return setState(() {});
    }
    // 자동 환기가 건 타이머가 아직 돌면 기기가 시간 있는 켜기를 거절한다. '계속'은
    // 끄지 않고도 바뀐다.
    final restart = widget.device == ScheduleDevice.fan &&
        picked.value != null &&
        (run.activity?.endsAt?.isAfter(now) ?? false);
    setState(() => _applying = true);
    try {
      final ok = await _sendOn(picked.value, wasOn: true, restart: restart);
      if (!mounted) return;
      if (!ok) return _revertAdjust();
      _sent = picked;
      _brightnessBefore = null;
      // 이력이 새 시간을 말할 때까지 '계속'으로 되돌아 보이지 않게 기다린다.
      // 실패하면 이력 모름이 되어 시간은 잠긴 채다.
      await ref
          .read(deviceActivitiesProvider(_id).future)
          .then<void>((_) {}, onError: (_) {});
    } finally {
      if (mounted) setState(() => _applying = false);
    }
  }

  void _revertAdjust() => setState(() {
        _picked = null;
        _revertBrightness();
      });

  void _revertBrightness() {
    if (_brightnessBefore case final before?) _brightness = before;
    _brightnessBefore = null;
  }

  void _dragBrightness(double v) => setState(() {
        _brightnessBefore ??= _brightness ?? _reportedBrightness();
        _brightness = v;
      });

  Future<void> _releaseBrightness() async {
    final run = ref.read(deviceRunStateProvider(_runKey));
    if (!run.isOn) {
      _brightnessBefore = null; // 꺼져 있으면 고르기만 한다.
      return;
    }
    final now = clock.now();
    // 끄는 도중에 잠겼다(연결 끊김·예약 시작·이력 모름).
    if (_busy ||
        _link != ModuleLink.online ||
        !run.activityKnown ||
        run.isScheduleRunning(now)) {
      return setState(_revertBrightness);
    }
    // 시간이 나가기를 기다리는 중이면 한 명령으로 모은다.
    if (_adjust != null) return _scheduleAdjust();
    final left = _choices.isEmpty ? null : run.remaining(now);
    final timed = left != null && left > Duration.zero;
    if (left != null && run.endingSoon(now)) {
      ControlFeedback.of(context).show('control_led_ending_soon'.tr());
      return setState(_revertBrightness);
    }
    _sent = _runningTime(run, now) ?? _sent;
    // 남은 시간을 함께 싣지 않으면 서버가 '계속'으로 읽어 꺼지지 않는다.
    // 일괄 타이머면 그 실행을 이어받는다 — 새 실행으로 보내면 이 사육장만 일괄
    // 실행에서 빠지고, 서버가 그동안의 예약을 건너뛰지 않는다.
    final ok = await _locked(() => _sendLed(timed ? left : null,
        runId: timed ? run.bulkRunId(now) : null));
    if (!mounted) return;
    setState(() {
      if (ok) {
        _brightnessBefore = null;
      } else {
        _revertBrightness();
      }
    });
  }

  // ── 그리기 ──

  @override
  Widget build(BuildContext context) {
    final glass = context.glass;
    _choices = _watchChoices();
    _link = _watchLink(ref, _id);
    _matAvailable = !_isMat || ref.watch(heaterAvailableForProvider(_id));
    if (_isLed) {
      _dimmable = ref.watch(deviceListProvider.select((l) =>
          l.valueOrNull?.any((d) => d.id == _id && d.ledDimmable) ?? false));
      // 밝기 보고가 바뀌면 슬라이더가 따라간다.
      ref.watch(telemetryStreamProvider(_id)
          .select((t) => t.valueOrNull?.ledBrightness));
    }
    ref.listen(deviceRunStateProvider(_runKey), (prev, next) {
      // 꺼졌다 다시 켜진 것은 이 시트가 보낸 것이 아니다.
      if ((prev?.isOn ?? false) && !next.isOn) _sent = null;
    });
    final run = ref.watch(deviceRunStateProvider(_runKey));
    final pending = ref.watch(controlPendingProvider(_id));
    final busy =
        _sending || pending != null || ref.watch(mistPendingProvider(_id));

    var now = clock.now();
    final auto = run.isOn &&
        run.activityKnown &&
        run.activity?.origin == ActivityOrigin.auto;
    var left = auto || !run.activityKnown || (_isLed && _choices.isEmpty)
        ? null
        : run.remaining(now);
    if (left != null && left > Duration.zero) {
      // 남은 시간이 있을 때만 1초마다 다시 그린다.
      ref.watch(secondTickProvider);
      now = clock.now();
      left = run.remaining(now);
    }

    // 누른 기능은 확인될 때까지 목표 상태로 그린다.
    final loading = pending?.device == widget.device;
    final expected = loading ? pending!.expectOn : null;
    final on = expected ?? run.isOn;
    final online = _link == ModuleLink.online;
    final scheduled = run.isScheduleRunning(now);
    final unknown = expected == null &&
        run.state != ActuatorState.on &&
        run.state != ActuatorState.off;

    final _Time? time;
    if (!on) {
      time = (value: _offTime());
    } else if (_adjust != null || _applying) {
      time = _picked;
    } else if (auto) {
      time = null;
    } else {
      time = _runningTime(run, now) ?? _sent;
    }
    final timeEnabled = online &&
        !busy &&
        !_applying &&
        !run.timeLocked(now) &&
        !(_isMat && on);
    final brightnessEnabled = online &&
        !busy &&
        !_applying &&
        !scheduled &&
        !(run.isOn && !run.activityKnown);

    final accent =
        scheduleDeviceColor(context, widget.device) ?? glass.textPrimary;
    final label = switch (_link) {
      ModuleLink.unknown => 'control_checking'.tr(),
      ModuleLink.offline => 'control_offline'.tr(),
      ModuleLink.online when unknown => 'device_state_unknown'.tr(),
      ModuleLink.online when !on => 'device_state_off'.tr(),
      ModuleLink.online when left != null && left > Duration.zero =>
        'control_on_ends_in'.tr(args: [formatCountdownShort(left)]),
      ModuleLink.online => 'device_state_on'.tr(),
    };

    final rows = [
      if (_choices.isNotEmpty && _matAvailable)
        ControlStepper(
          label: 'control_run_time'.tr(),
          value: time != null
              ? (time.value?.labelKey ?? 'home_fan_steady_on').tr()
              : (auto ? 'control_time_auto' : 'home_value_none').tr(),
          onPrev: timeEnabled ? () => _step(-1, time, on: on) : null,
          onNext: timeEnabled ? () => _step(1, time, on: on) : null,
        ),
      if (_isLed && _dimmable)
        ControlBrightnessRow(
          value: _brightness ?? _reportedBrightness(),
          accent: accent,
          onChanged: brightnessEnabled ? _dragBrightness : null,
          onChangeEnd: (_) => _releaseBrightness(),
        ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (scheduled) ...[
          const ScheduleRunningCard(),
          const SizedBox(height: kControlGap),
        ],
        if (rows.isNotEmpty) ...[
          ControlListCard(children: rows),
          const SizedBox(height: kControlGap),
        ],
        // 상태를 모르는 LED(구 펌웨어)는 뒤집는 스위치 대신 켜기/끄기를 둘 다
        // 내놓는다.
        if (_isLed && unknown && online)
          DeviceSheetPowerRow(
              label: label,
              on: false,
              accent: accent,
              enabled: !busy,
              loading: loading,
              unknown: true,
              onChanged: _power)
        else
          ControlPowerRow(
              label: label,
              on: on,
              accent: accent,
              // 못 쓰는 온열 매트는 끄기만 된다.
              enabled: online && !busy && (_matAvailable || on),
              loading: loading,
              onChanged: _power),
        if (_isMat && !_matAvailable)
          ControlHint('home_cool_fan_off_only_hint'.tr())
        else if (_isMat) ...[
          if (on) ControlHint('home_heater_locked_hint'.tr()),
          ControlHint('home_heater_spec_hint'.tr()),
        ],
        if (widget.device == ScheduleDevice.fan)
          _AutoEnvSection(
              deviceId: _id,
              vent: true,
              locked: scheduled || _link == ModuleLink.unknown),
      ],
    );
  }
}

// ── 분무 ────────────────────────────────────────────────────────────

/// 분무는 순간 동작이라 전원 스위치도 '예약 작동 중' 잠금도 없다. 시간을
/// 고르고 [1회 분사 시작]을 누르면 실행 취소 2초 뒤 한 번 나간다.
class _MistGeneral extends ConsumerStatefulWidget {
  const _MistGeneral({required this.deviceId});

  final String deviceId;

  @override
  ConsumerState<_MistGeneral> createState() => _MistGeneralState();
}

class _MistGeneralState extends ConsumerState<_MistGeneral> {
  late MistDuration _choice =
      ref.read(mistChoiceStoreProvider).load(widget.deviceId);

  void _step(int delta) => setState(
      () => _choice = cycleChoice(MistDuration.values, _choice, delta));

  void _start() {
    ref.read(mistChoiceStoreProvider).save(widget.deviceId, _choice);
    mistWithUndo(context, ref, widget.deviceId, _choice);
  }

  @override
  Widget build(BuildContext context) {
    final id = widget.deviceId;
    final link = _watchLink(ref, id);
    final waiting = ref.watch(mistPendingProvider(id)) ||
        ref.watch(controlPendingProvider(id)) != null ||
        ref.watch(mistRunProvider(id)) != null;
    final locked = ref.watch(mistLockProvider(id)).isLocked(clock.now());
    final ready = link == ModuleLink.online && !waiting;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ControlListCard(children: [
          ControlStepper(
            label: 'home_mist_duration_label'.tr(),
            value: 'home_mist_seconds'.tr(args: ['${_choice.seconds}']),
            onPrev: ready ? () => _step(-1) : null,
            onNext: ready ? () => _step(1) : null,
          ),
        ]),
        const SizedBox(height: kControlGap),
        DeviceSheetCta(
          // 전원 줄이 없어 못 누르는 이유를 버튼에 적는다.
          label: switch (link) {
            ModuleLink.unknown => 'control_checking'.tr(),
            ModuleLink.offline => 'control_offline'.tr(),
            ModuleLink.online => 'home_mist_start_once'.tr(),
          },
          color: context.glass.humidAccent,
          onPressed: ready && !locked ? _start : null,
        ),
        _AutoEnvSection(
            deviceId: id, vent: false, locked: link == ModuleLink.unknown),
      ],
    );
  }
}

// ── 자동 환기 · 자동 분무 ───────────────────────────────────────────

/// 출시 스위치가 켜져 있고 그 장치를 보고하는 기기에서만 그린다. 서버 설정이라
/// 기기가 꺼져 있어도 저장한다. 낙관적 반영은 없다 — 서버 응답 값을 그린다.
class _AutoEnvSection extends ConsumerStatefulWidget {
  const _AutoEnvSection(
      {required this.deviceId, required this.vent, required this.locked});

  final String deviceId;

  /// true = 자동 환기, false = 자동 분무.
  final bool vent;
  final bool locked;

  @override
  ConsumerState<_AutoEnvSection> createState() => _AutoEnvSectionState();
}

class _AutoEnvSectionState extends ConsumerState<_AutoEnvSection> {
  bool _saving = false;

  Future<void> _save(bool value) async {
    if (_saving) return;
    final notifier = ref.read(deviceSettingsProvider(widget.deviceId).notifier);
    // 저장 중 시트가 닫혀도 실패는 알린다.
    final feedback = ControlFeedback.of(context);
    setState(() => _saving = true);
    try {
      await (widget.vent
          ? notifier.saveAuto(vent: value)
          : notifier.saveAuto(mist: value));
    } catch (e) {
      debugPrint('[auto-env] save failed: $e');
      feedback.show('auto_env_save_failed'.tr());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final vent = widget.vent;
    if (!ref.watch(autoEnvReleasedProvider)) return const SizedBox.shrink();
    final reported = ref.watch(telemetryStreamProvider(widget.deviceId)
        .select((t) => vent ? t.valueOrNull?.fan : t.valueOrNull?.relay));
    if (reported == null || reported == ActuatorState.unavailable) {
      return const SizedBox.shrink();
    }
    final glass = context.glass;
    final settings = ref.watch(deviceSettingsProvider(widget.deviceId));
    final failed = settings.hasError;
    // 불러오는 중에는 문구로 높이만 잡는다(스켈레톤이 덮는다).
    final s = settings.valueOrNull ?? DeviceSettings(deviceId: widget.deviceId);
    final description = failed
        ? 'auto_env_load_failed'.tr()
        : vent
            ? 'auto_vent_desc'.tr(args: [
                formatCompact(s.humidRange.max),
                formatCompact(s.tempRange.max),
              ])
            : 'auto_mist_desc'.tr(args: [formatCompact(s.humidRange.min)]);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const ControlDivider(),
        AutoEnvToggle(
          label: (vent ? 'auto_vent_label' : 'auto_mist_label').tr(),
          description: description,
          value: vent ? s.autoVentEnabled : s.autoMistEnabled,
          enabled: settings is AsyncData<DeviceSettings> && !widget.locked,
          loading: settings.isLoading && !settings.hasValue && !failed,
          saving: _saving,
          accent: vent ? glass.deviceFan : glass.humidAccent,
          onChanged: _save,
          onRetry: failed
              ? () => ref.invalidate(deviceSettingsProvider(widget.deviceId))
              : null,
        ),
      ],
    );
  }
}
