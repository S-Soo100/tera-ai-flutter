import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/network/user_facing_error.dart';
import '../../../../core/theme/glass_palette.dart';
import '../../../../shared/widgets/skeleton_loading.dart';
import '../../../../shared/domain/fan_actuator.dart';
import '../../../../shared/domain/num_format.dart';
import '../../../my_cage/domain/actuator_state.dart';
import '../../../my_cage/domain/device_command.dart';
import '../../../my_cage/domain/device_settings.dart';
import '../../../my_cage/domain/telemetry_reading.dart';
import '../../../my_cage/presentation/device_settings_providers.dart';
import '../../../my_cage/presentation/management_colors.dart';
import '../../../my_cage/presentation/supabase_module_providers.dart';
import '../../../my_cage/presentation/widgets/clip_toast.dart';
import '../../../my_cage/presentation/widgets/management_widgets.dart';
import '../../domain/auto_env.dart';
import '../../domain/fan_timer_duration.dart';
import '../../domain/mist_duration.dart';
import '../../domain/running_timer.dart';
import '../../domain/schedule.dart';
import '../../domain/schedule_device.dart';
import '../../domain/schedule_last_run.dart';
import '../auto_env_providers.dart';
import '../cage_control_actions.dart';
import '../control_pending.dart';
import '../home_control_providers.dart';
import '../routine_settings_screen.dart'
    show
        ScheduleRow,
        ScheduleSwitch,
        scheduleLastRunLabel,
        scheduleRepeatLabel,
        scheduleRows,
        scheduleSingleTitle,
        scheduleStateLabel;
import '../schedule_draft_apply.dart';
import '../schedule_providers.dart';
import 'auto_env_toggle.dart';
import 'control_feedback.dart';
import 'control_loading_overlay.dart';
import 'led_brightness_row.dart';
import 'running_timer_chip.dart';
import 'schedule_device_badge.dart';
import 'schedule_editor_sheet.dart';

/// 홈 제어 타일 → 기기 제어 시트(Figma 1107:7995 BottomSheet 계열).
///
/// 시트 `#F4F4F4`·안쪽 24. 상단 segment [즉시 작동 | 예약 작동](345×32).
/// 즉시 탭: "전원 · 켜짐/꺼짐" 행(345×48 흰색, 80×32 스위치) + 기기별
/// 선택(환기팬 작동 시간 칩 / 히터 시간 칩+계속 / LED 밝기 행 / 분무
/// 분사 시간 칩 + "1회 분사 시작"). 예약 탭: 그 기기의 예약 목록 + "새 예약 추가" 또는
/// 인라인 편집기([ScheduleEditorBody]) + "예약 저장".
///
/// **송신 규칙(계획 A1, 2026-09-14 결정 유지):** 칩·슬라이더 선택만으로는
/// 명령을 보내지 않는다. 전원 스위치가 명시적 시작/정지다 — 꺼짐→켜짐이면
/// 고른 값으로 `*_on`, 켜짐→꺼짐이면 `*_off`. 이미 켜진 기기에서 칩을 바꾸면
/// 그 값으로 다시 켠다(타이머 교체). 원본에 별도 시작 버튼이 없어 스위치를
/// 시작으로 삼았다(RESULTS §결정 A1').
///
/// 예약 잠금("예약 일정이 작동 중입니다")은 서버에 진행 중 판정이 없어 넣지
/// 않았다(계획 A8). LED 작동 시간 칩은 펌웨어 미지원으로 뺐다(A7).
Future<void> openDeviceControlSheet(
  BuildContext context,
  WidgetRef ref,
  String deviceId,
  ScheduleDevice device, {
  DeviceControlTab initialTab = DeviceControlTab.immediate,
}) {
  return showModalBottomSheet<void>(
    context: context,
    // 탭 셸(StatefulShellRoute) 안에서 열리므로 루트 내비게이터에 띄워야
    // 하단 탭바까지 덮는다(Figma BottomSheet는 화면 바닥에서 시작).
    useRootNavigator: true,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    // Figma 시트 프레임(1107:7996·8469·8134)은 뒤 화면을 어둡게 하지 않고 시트
    // 상단 그림자로만 구분한다(2026-09-18 사용자 결정). 바깥 탭 닫힘은 유지.
    barrierColor: Colors.transparent,
    builder: (_) => DeviceControlSheet(
        deviceId: deviceId, device: device, initialTab: initialTab),
  );
}

enum DeviceControlTab { immediate, scheduled }

class DeviceControlSheet extends ConsumerStatefulWidget {
  const DeviceControlSheet(
      {super.key,
      required this.deviceId,
      required this.device,
      this.initialTab = DeviceControlTab.immediate});

  final String deviceId;
  final ScheduleDevice device;
  final DeviceControlTab initialTab;

  static const surfaceKey = Key('device_sheet_surface');
  static const segmentKey = Key('device_sheet_segment');
  static const immediateTabKey = Key('device_sheet_tab_immediate');
  static const scheduledTabKey = Key('device_sheet_tab_scheduled');
  static const powerRowKey = Key('device_sheet_power_row');
  static const powerSwitchKey = Key('device_sheet_power_switch');
  static const loadingKey = Key('device_sheet_loading');
  static const mistStartKey = Key('device_sheet_mist_start');
  static const mistStopKey = Key('device_sheet_mist_stop');
  static const mistProgressKey = Key('device_sheet_mist_progress');
  static Key mistChipKey(MistDuration d) => Key('mist_duration_${d.seconds}');
  static const addScheduleKey = Key('device_sheet_add_schedule');
  static const saveScheduleKey = Key('device_sheet_save_schedule');
  static const brightnessSliderKey = Key('device_sheet_brightness_slider');
  static const autoVentKey = Key('auto_vent_toggle');
  static const autoMistKey = Key('auto_mist_toggle');
  static const autoVentDividerKey = Key('auto_vent_divider');
  static const autoMistDividerKey = Key('auto_mist_divider');

  @override
  ConsumerState<DeviceControlSheet> createState() => _DeviceControlSheetState();
}

/// 예약 탭의 편집 대상 — 새 예약([device]) 또는 기존([single]/[pair]).
class _Editing {
  const _Editing.add()
      : single = null,
        pair = null;
  const _Editing.single(this.single) : pair = null;
  const _Editing.pair(this.pair) : single = null;
  final Schedule? single;
  final SchedulePair? pair;
}

class _DeviceControlSheetState extends ConsumerState<DeviceControlSheet> {
  late DeviceControlTab _tab = widget.initialTab;

  /// 작동 시간 선택(null = 계속). 히터(fan2)는 [_heaterChoices]만.
  FanTimerDuration? _fanChoice;
  bool _fanChoiceSeeded = false;

  /// 아무 칩도 고르지 않은 상태 — 서버 자동 환기가 켠 팬(D5). [_fanChoice]의
  /// null은 "계속"이라 따로 둔다. 사용자가 칩을 누르면 풀린다.
  bool _fanChoiceNone = false;

  /// 직전 build의 서버 자동 환기 동작 여부 — 시트를 연 뒤 자동이 시작되면
  /// 칩 선택을 비우려고 바뀌는 순간을 잡는다(리뷰 2026-11-05).
  bool? _lastAutoVentActive;

  /// 자동 환기·분무 저장 왕복 중 — 재탭을 무시하고 줄 위에 shimmer를 흘린다.
  /// 명령 왕복 잠금([_busy])과는 별개다: 저장 중에도 수동 제어는 된다.
  bool _autoSaving = false;

  /// 분무 분사 시간 — 직전 선택(미저장이면 3초).
  late MistDuration _mistChoice =
      ref.read(mistChoiceStoreProvider).load(widget.deviceId);
  double _brightness = 60;
  bool _brightnessSeeded = false;
  _Editing? _editing;
  ScheduleDraft? _draft;
  bool _saving = false;

  /// 명령 왕복 중 잠금 — 스위치·칩 연타로 두 번 보내지 않는다(리뷰 2026-09-16,
  /// 구 FanDurationSheet의 submitted 잠금과 같은 역할).
  bool _sending = false;

  /// 이 사육장의 제어가 기기 확인을 기다리는 중 — 시트 제어 전체를 잠근다
  /// (2026-09-22 사용자 결정, [controlPendingProvider]).
  bool get _busy =>
      _sending || ref.read(controlPendingProvider(widget.deviceId)) != null;

  Future<void> _locked(Future<void> Function() run) async {
    if (_busy) return;
    setState(() => _sending = true);
    try {
      await run();
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  FanActuator? get _actuator => switch (widget.device) {
        ScheduleDevice.fan => FanActuator.ventilation,
        ScheduleDevice.cool => FanActuator.cooling,
        _ => null,
      };

  Color _accent(BuildContext context) =>
      scheduleDeviceColor(context, widget.device) ?? context.glass.textPrimary;

  ActuatorState? _powerState(TelemetryReading? t) => switch (widget.device) {
        ScheduleDevice.fan => t?.fan,
        ScheduleDevice.cool => t?.fan2,
        ScheduleDevice.led => t?.led,
        _ => null,
      };

  /// 환기팬 칩 시드: 진행 중 타이머 → 그 길이, 켜짐(타이머 없음) → 계속,
  /// 꺼짐 → 직전 저장값(기본 30분). 냉각팬은 '계속' 칩이 없어, 타이머 없이
  /// 켜져 있으면 아무 칩도 고르지 않는다 — 전엔 '30분 뒤'가 선택돼 보여 30분
  /// 뒤 꺼질 거라고 믿게 했다(2026-09-25).
  ///
  /// 서버 자동 환기가 켠 팬([autoVentActive], 타이머 없음)도 아무 칩도 고르지
  /// 않는다(D5) — "계속"으로 보이면 원인이 풀려 꺼질 때 고장으로 읽힌다.
  ///
  /// 히터(fan2, 최종 사양 2026-11-30 §1): 꺼짐이면 이력 타이머를 믿지 않는다
  /// (재부팅으로 펌웨어 타이머가 사라져도 `commands` 이력은 남는다). 진행 중
  /// 타이머 길이가 지금 선택지에 없으면 아무 칩도 고르지 않는다.
  void _seedFanChoice(bool on, RunningTimer? timer,
      {bool autoVentActive = false}) {
    if (_fanChoiceSeeded) return;
    _fanChoiceSeeded = true;
    final cooling = widget.device == ScheduleDevice.cool;
    if (timer != null && (!cooling || on)) {
      final options =
          cooling ? _heaterChoices : FanTimerDuration.ventilationChoices;
      _fanChoice =
          options.where((d) => d.minutes == timer.durationMinutes).firstOrNull;
      if (_fanChoice == null && cooling) _fanChoiceNone = true;
      return;
    }
    if (on) {
      _fanChoice = null;
      _fanChoiceNone = autoVentActive && !cooling;
      return;
    }
    _fanChoice = _savedFanChoice();
  }

  /// 꺼진 팬의 칩 시드 — 직전에 기기가 받아들인 값. 히터는 그 값이 지금
  /// 선택지(계속 포함)에 없으면 보이는 시간 중 가장 짧은 것이다.
  FanTimerDuration? _savedFanChoice() {
    final saved = ref
        .read(fanChoiceStoreProvider)
        .load(_actuator!.storageKey(widget.deviceId));
    if (widget.device != ScheduleDevice.cool) return saved;
    final options = _heaterChoices;
    if (saved == null || options.contains(saved)) return saved;
    return options.firstOrNull;
  }

  /// 이 기기의 히터 시간 선택지(build에서 [fan2TimerMaxMsProvider]를 watch).
  List<FanTimerDuration> _heaterChoices = FanTimerDuration.heaterChoices(null);

  void _seedBrightness(TelemetryReading? t) {
    if (_brightnessSeeded) return;
    _brightnessSeeded = true;
    final reported = t?.led == ActuatorState.on ? t?.ledBrightness : null;
    final seed = (reported ?? 0) > 0 ? reported! : 60;
    _brightness = ((seed / 10).round() * 10).clamp(20, 100).toDouble();
  }

  /// build에서 watch한 값 — autoDispose provider를 ref.read로만 만지면 시트가
  /// 열려 있는 동안 dispose돼 "로딩"으로 읽힌다(대상 검증이 헛돈다).
  bool _dimmable = false;
  String? _currentDeviceId;
  bool _online = false;

  /// 냉각팬을 꺼 둔 동안(FeatureFlags.coolFanEnabled) — 켜진 팬을 끄는 것만
  /// 허용한다. 예약 탭·종료 칩·켜기는 막는다.
  bool _coolOffOnly = false;

  bool _targetStillValid() {
    if (_currentDeviceId != widget.deviceId || !_online) {
      ControlFeedback.of(context).show('home_fan_target_changed'.tr());
      return false;
    }
    return true;
  }

  /// 반환값은 기기가 받아들였는지.
  Future<bool> _fanPower(bool on) async {
    var ok = false;
    await _locked(() async {
      final actuator = _actuator!;
      if (!_targetStillValid()) return;
      if (!on) {
        await stopFan(context, ref, widget.deviceId, actuator: actuator);
        ok = true;
        return;
      }
      final wasOn = actuatorStateOf(
              ref.read(telemetryStreamProvider(widget.deviceId)).valueOrNull,
              widget.device) ==
          ActuatorState.on;
      // 자동 환기가 켰던 팬이 꺼진 뒤 스위치로 켜면, 고르지 않은 "계속" 대신
      // 꺼진 팬을 열었을 때와 같은 직전 저장값으로 켠다(D5).
      if (_fanChoiceNone && !wasOn) {
        final saved = _savedFanChoice();
        setState(() {
          _fanChoice = saved;
          _fanChoiceNone = false;
        });
      }
      // 히터는 켜진 동안 시간을 바꾸지 않는다(최종 사양 §2) — 꺼진 히터만 켠다.
      if (actuator == FanActuator.cooling && wasOn) return;
      final choice = _fanChoice;
      // await 뒤에 ref를 쓰지 않도록 저장소를 먼저 잡는다(시트가 닫힐 수 있다).
      final store = ref.read(fanChoiceStoreProvider);
      final key = actuator.storageKey(widget.deviceId);
      ok = await startFan(context, ref, widget.deviceId, choice,
          actuator: actuator, wasOn: wasOn);
      // 기기가 받아들인 값만 기억한다 — 거절된 선택이 다음에 열 때 남으면
      // 연장된 것처럼 보인다(2026-09-25).
      if (ok) await store.save(key, choice);
    });
    return ok;
  }

  Future<void> _fanChip(FanTimerDuration? d, bool on) async {
    if (_busy) return;
    // 꺼져 있으면 선택만.
    if (!on) {
      setState(() {
        _fanChoice = d;
        _fanChoiceNone = false;
      });
      return;
    }
    // 켜진 히터는 시간 칩이 잠긴다(최종 사양 §2) — 바꾸려면 끄고 다시 켠다.
    if (widget.device == ScheduleDevice.cool) return;
    // 켜진 채 이미 고른 칩을 다시 누르면 보내지 않는다 — 같은 명령 재전송은
    // 기기 busy 거절이나 타이머 리셋만 낳는다(2026-09-25 점검: 운영 busy의
    // 대부분이 성공 0.7~2.4초 뒤 같은 명령). 선택 없음(D5)에서 "계속"(null)을
    // 누르는 건 고른 적 없는 칩이라 보낸다.
    if (!_fanChoiceNone && d == _fanChoice) return;
    // 켜진 채 바꾸면 그 값으로 다시 켠다(타이머 교체). 실패하면 칩을 되돌린다.
    final previous = _fanChoice;
    final previousNone = _fanChoiceNone;
    setState(() {
      _fanChoice = d;
      _fanChoiceNone = false;
    });
    final ok = await _fanPower(true);
    if (!ok && mounted) {
      setState(() {
        _fanChoice = previous;
        _fanChoiceNone = previousNone;
      });
    }
  }

  /// 자동 환기·분무 토글 저장(계약 C1). 낙관적 반영은 없다 — 스위치는
  /// [DeviceSettingsNotifier.saveAuto]가 넣은 서버 응답 값을 그린다.
  /// 실패(서버가 필드를 무시한 [AutoEnvSaveMismatch] 포함)면 시트 위 안내.
  Future<void> _saveAuto({required bool vent, required bool value}) async {
    if (_autoSaving) return;
    // 서버 설정이라 기기가 오프라인이어도 저장한다 — [_targetStillValid]는
    // 오프라인도 막으므로 대상(세트의 기기)이 바뀌었는지만 본다.
    if (_currentDeviceId != widget.deviceId) {
      ControlFeedback.of(context).show('home_fan_target_changed'.tr());
      return;
    }
    final notifier = ref.read(deviceSettingsProvider(widget.deviceId).notifier);
    // 안내는 루트 Overlay라 저장 중 시트가 닫혀도 뜬다 — await 전에 잡는다.
    final feedback = ControlFeedback.of(context);
    setState(() => _autoSaving = true);
    try {
      await (vent
          ? notifier.saveAuto(vent: value)
          : notifier.saveAuto(mist: value));
    } catch (e) {
      debugPrint('[auto-env] save failed: $e');
      feedback.show('auto_env_save_failed'.tr());
    } finally {
      if (mounted) setState(() => _autoSaving = false);
    }
  }

  /// 자동 환기([vent])·자동 분무 블록. 출시 스위치가 켜져 있고, 텔레메트리를
  /// 받았고, 그 장치(환기=`fan`, 분무=`relay`)를 보고하는 기기에서만 그린다 —
  /// 지원을 모르는 기기에 자동을 켜게 두지 않는다. 안 그리면 null.
  Widget? _autoEnvBlock(TelemetryReading? t, Color accent,
      {required bool vent}) {
    if (!ref.watch(autoEnvReleasedProvider)) return null;
    final reported = vent ? t?.fan : t?.relay;
    if (reported == null || reported == ActuatorState.unavailable) return null;
    final settings = ref.watch(deviceSettingsProvider(widget.deviceId));
    final failed = settings.hasError;
    // 불러오는 중엔 디폴트 범위로 문구를 만들어 스켈레톤 높이만 잡는다.
    final s = settings.valueOrNull ?? DeviceSettings(deviceId: widget.deviceId);
    final description = failed
        ? 'auto_env_load_failed'.tr()
        : vent
            ? 'auto_vent_desc'.tr(args: [
                formatCompact(s.humidRange.max),
                formatCompact(s.tempRange.max),
              ])
            : 'auto_mist_desc'.tr(args: [formatCompact(s.humidRange.min)]);
    return AutoEnvToggle(
      key: vent
          ? DeviceControlSheet.autoVentKey
          : DeviceControlSheet.autoMistKey,
      label: (vent ? 'auto_vent_label' : 'auto_mist_label').tr(),
      description: description,
      value: vent ? s.autoVentEnabled : s.autoMistEnabled,
      // 예약 실행 중(schedule_hold)은 보지 않는다(D2-b) — 서버가 알아서 쉰다.
      // 저장 중은 [AutoEnvToggle.saving]이 탭을 막는다 — 여기서 끄면 줄이
      // "쓸 수 없음" 회색으로 깜빡인다.
      enabled: settings is AsyncData<DeviceSettings>,
      loading: settings.isLoading && !settings.hasValue && !failed,
      saving: _autoSaving,
      accent: accent,
      onChanged: (v) => _saveAuto(vent: vent, value: v),
      // 조회 실패 줄을 누르면 다시 불러온다 — 시트를 닫았다 열지 않아도 되게.
      onRetry: failed
          ? () => ref.invalidate(deviceSettingsProvider(widget.deviceId))
          : null,
    );
  }

  Future<void> _ledPower(bool on) => _locked(() async {
        if (!_targetStillValid()) return;
        final current = actuatorStateOf(
            ref.read(telemetryStreamProvider(widget.deviceId)).valueOrNull,
            ScheduleDevice.led);
        // 구 펌웨어(상태 미보고)는 기다려도 보고가 오지 않는다 — ACK로만 확인하고
        // 목표 상태를 그리지 않는다("상태 모름" 유지, CLAUDE.md LED 규칙).
        final known =
            current == ActuatorState.on || current == ActuatorState.off;
        await sendCageCommand(
          context,
          ref,
          widget.deviceId,
          on ? CommandAction.ledOn : CommandAction.ledOff,
          device: ScheduleDevice.led,
          // 켜진 채 밝기만 바꾸면 상태 변화가 없어 ACK로만 확인한다.
          expectOn: !known || (on && current == ActuatorState.on) ? null : on,
          payload: ledCommandPayload(
              on: on, dimmable: _dimmable, brightness: _brightness.round()),
        );
      });

  Future<void> _saveDraft() async {
    final draft = _draft;
    final editing = _editing;
    if (draft == null || editing == null || _saving) return;
    setState(() => _saving = true);
    try {
      await applyScheduleDraft(ref, draft,
          editing: editing.single, editingPair: editing.pair);
      if (!mounted) return;
      setState(() {
        _editing = null;
        _draft = null;
      });
    } catch (e) {
      if (!mounted) return;
      ControlFeedback.of(context)
          .show('routine_action_failed'.tr(args: [userFacingError(e)]));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _guard(Future<void> Function() run) async {
    try {
      await run();
    } catch (e) {
      if (!mounted) return;
      ControlFeedback.of(context)
          .show('routine_action_failed'.tr(args: [userFacingError(e)]));
    }
  }

  @override
  Widget build(BuildContext context) {
    final glass = context.glass;
    final accent = _accent(context);
    _currentDeviceId = ref.watch(currentDeviceIdProvider).valueOrNull;
    _online = ref.watch(moduleOnlineProvider(widget.deviceId));
    _coolOffOnly = widget.device == ScheduleDevice.cool &&
        !ref.watch(heaterAvailableProvider);
    if (widget.device == ScheduleDevice.cool) {
      final choices =
          FanTimerDuration.heaterChoices(ref.watch(fan2TimerMaxMsProvider));
      // 기기 목록(capabilities)이 시드 뒤에 오면 선택지가 바뀐다 — 고른 값이
      // 새 선택지에 없으면 다시 고른다(옛 허브 1시간이 새 허브에 남지 않게).
      if (!listEquals(choices, _heaterChoices)) {
        _heaterChoices = choices;
        final c = _fanChoice;
        if (_fanChoiceNone || (c != null && !choices.contains(c))) {
          // 아래 [_immediate]의 시드가 새 선택지로 다시 고른다.
          _fanChoiceSeeded = false;
          _fanChoiceNone = false;
        }
      }
    }
    _dimmable = ref
            .watch(deviceListProvider)
            .valueOrNull
            ?.where((d) => d.id == widget.deviceId)
            .firstOrNull
            ?.ledDimmable ??
        false;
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
          key: DeviceControlSheet.surfaceKey,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          child: ColoredBox(
            color: glass.overlay,
            child: SingleChildScrollView(
              // 원본 마지막 요소 아래 52 = 18 + 홈 인디케이터 34.
              padding: EdgeInsets.fromLTRB(24, 24, 24, 18 + bottomInset),
              child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (!_coolOffOnly) ...[
                      _Segment(
                          tab: _tab,
                          onChanged: (t) => setState(() {
                                _tab = t;
                                _editing = null;
                                _draft = null;
                              })),
                      const SizedBox(height: 24),
                    ],
                    if (_tab == DeviceControlTab.immediate || _coolOffOnly)
                      _immediate(context, accent)
                    else
                      _scheduled(context, accent),
                  ]),
            ),
          ),
        ),
      ),
    );
  }

  // ── 일반 ──────────────────────────────────────────────────────────

  Widget _immediate(BuildContext context, Color accent) {
    final t = ref.watch(telemetryStreamProvider(widget.deviceId)).valueOrNull;
    if (widget.device == ScheduleDevice.mist) return _mist(context, accent, t);

    final pending = ref.watch(controlPendingProvider(widget.deviceId));
    final busy = _sending || pending != null;
    // 누른 장치는 확인될 때까지 목표 상태로 그린다(로딩 표시와 함께).
    final loading = pending?.device == widget.device;
    final expect = loading ? pending!.expectOn : null;
    final state = expect == null
        ? _powerState(t)
        : (expect ? ActuatorState.on : ActuatorState.off);
    final on = state == ActuatorState.on;
    final actuator = _actuator;
    RunningTimer? timer;
    if (actuator != null) {
      final timers = ref.watch(runningTimersProvider).valueOrNull ?? const [];
      timer = timers
          .where((x) => x.actuatorLabelKey == actuator.labelKey)
          .firstOrNull;
      final autoVentActive = widget.device == ScheduleDevice.fan &&
          ref.watch(autoEnvStateProvider(widget.deviceId)).ventActive;
      _seedFanChoice(on, timer, autoVentActive: autoVentActive);
      // 시트를 연 뒤 서버 자동 환기가 시작되면 칩 선택을 비운다(D5) — 시드는
      // 첫 build 한 번뿐이라 따로 본다. 사용자 타이머가 있으면 그대로 둔다.
      if (_lastAutoVentActive == false && autoVentActive && timer == null) {
        _fanChoiceNone = true;
      }
      _lastAutoVentActive = autoVentActive;
    } else {
      _seedBrightness(t);
    }
    final stateLabel = switch (state) {
      ActuatorState.on => 'device_state_on'.tr(),
      ActuatorState.off => 'device_state_off'.tr(),
      _ => 'device_state_unknown'.tr(),
    };
    // 구 펌웨어(LED unavailable)는 상태를 모른다 — 모르는 상태를 뒤집는 스위치
    // 대신 켜기/끄기를 따로 내놓는다(CLAUDE.md LED 규칙, 리뷰 2026-09-16).
    final unknown = widget.device == ScheduleDevice.led &&
        (state == null || state == ActuatorState.unavailable);
    final children = <Widget>[
      _PowerRow(
          label: 'home_sheet_power_fmt'.tr(args: [stateLabel]),
          on: on,
          accent: accent,
          // 꺼 둔 냉각팬은 켜져 있을 때(끌 때)만 스위치가 살아 있다.
          enabled: !busy && (!_coolOffOnly || on),
          loading: loading,
          unknown: unknown,
          onChanged: (v) => switch (widget.device) {
                ScheduleDevice.led => _ledPower(v),
                _ when _coolOffOnly && v =>
                  showFeatureUnavailableToast(context),
                _ => _fanPower(v),
              }),
      const SizedBox(height: 24),
    ];
    switch (widget.device) {
      case ScheduleDevice.fan:
        children.add(ScheduleSection(
            label: 'home_fan_duration_label'.tr(),
            gap: 8,
            child: Row(children: [
              for (final (i, d)
                  in FanTimerDuration.ventilationChoices.indexed) ...[
                if (i > 0) const SizedBox(width: 4),
                Expanded(
                    child: ScheduleChoiceChip(
                        key: Key('fan_timer_${d.minutes}'),
                        label: d.labelKey.tr(),
                        selected: !_fanChoiceNone && _fanChoice == d,
                        accent: accent,
                        enabled: !busy,
                        onTap: () => _fanChip(d, on))),
              ],
              const SizedBox(width: 4),
              SizedBox(
                  width: 80,
                  child: ScheduleChoiceChip(
                      key: const Key('fan_steady_on'),
                      label: 'home_fan_steady_on'.tr(),
                      selected: !_fanChoiceNone && _fanChoice == null,
                      accent: accent,
                      enabled: !busy,
                      onTap: () => _fanChip(null, on))),
            ])));
        // Figma 1635:6168: 칩 아래 자동 환기.
        if (_autoEnvBlock(t, accent, vent: true) case final auto?) {
          children.addAll(_autoEnvSection(
              context, auto, DeviceControlSheet.autoVentDividerKey));
        }
      // 꺼 둔 냉각팬은 종료 칩(=다시 켜기) 대신 끄기만 된다는 안내 한 줄.
      case ScheduleDevice.cool when _coolOffOnly:
        children.add(Padding(
            padding: const EdgeInsets.only(left: 12),
            child: Text('home_cool_fan_off_only_hint'.tr(),
                key: const Key('cool_fan_off_only_hint'),
                style: managementStyle(context,
                    size: 14, color: context.glass.textTertiary))));
      // 히터(fan2) — 환기팬 줄과 같은 칩 문법(시간 칩들 + 계속, 최종 사양
      // §1·§4). 켜져 있으면 현재 값만 선택된 채 잠근다(§2).
      case ScheduleDevice.cool:
        final chipsEnabled = !busy && !on;
        children.add(ScheduleSection(
            label: 'home_fan_duration_label'.tr(),
            gap: 8,
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(children: [
                    for (final (i, d) in _heaterChoices.indexed) ...[
                      if (i > 0) const SizedBox(width: 4),
                      Expanded(
                          child: ScheduleChoiceChip(
                              key: Key('fan_timer_${d.minutes}'),
                              label: d.labelKey.tr(),
                              selected: !_fanChoiceNone && _fanChoice == d,
                              accent: accent,
                              enabled: chipsEnabled,
                              onTap: () => _fanChip(d, on))),
                    ],
                    if (_heaterChoices.isNotEmpty) const SizedBox(width: 4),
                    SizedBox(
                        width: 80,
                        child: ScheduleChoiceChip(
                            key: const Key('fan_steady_on'),
                            label: 'home_fan_steady_on'.tr(),
                            selected: !_fanChoiceNone && _fanChoice == null,
                            accent: accent,
                            enabled: chipsEnabled,
                            onTap: () => _fanChip(null, on))),
                  ]),
                  const SizedBox(height: 8),
                  Padding(
                      padding: const EdgeInsets.only(left: 12),
                      child: Text('home_heater_spec_hint'.tr(),
                          key: const Key('heater_spec_hint'),
                          style: managementStyle(context,
                              size: 14, color: context.glass.textTertiary))),
                  if (on) ...[
                    const SizedBox(height: 8),
                    Padding(
                        padding: const EdgeInsets.only(left: 12),
                        child: Text('home_heater_locked_hint'.tr(),
                            key: const Key('heater_locked_hint'),
                            style: managementStyle(context,
                                size: 14,
                                color: context.glass.textTertiary))),
                  ],
                ])));
      case ScheduleDevice.led:
        if (_dimmable) {
          children.add(ScheduleSection(
              label: 'home_led_brightness'.tr(),
              gap: 8,
              child: LedBrightnessRow(
                  key: const Key('led_brightness_row'),
                  valueKey: const Key('led_brightness_value'),
                  sliderKey: DeviceControlSheet.brightnessSliderKey,
                  value: _brightness,
                  onChanged:
                      busy ? null : (v) => setState(() => _brightness = v),
                  // 켜진 채 손을 떼면 그 밝기로 다시 켠다. 꺼져 있으면 선택만.
                  onChangeEnd: on && !busy ? (_) => _ledPower(true) : null)));
        } else {
          children.removeLast();
        }
      default:
        children.removeLast();
    }
    return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch, children: children);
  }

  /// Figma 분무 시트(1106:6391)엔 시간 선택이 없다 — 같은 시트의 환기팬
  /// "작동 시간"(1107:8428) 칩 문법을 그대로 가져와 CTA 위에 둔다
  /// (2026-09-23 사용자 결정). 칩은 선택만, 송신은 CTA뿐.
  ///
  /// 자동 분무는 CTA 아래(Figma 1783:12062, 2026-11-06 개정): CTA → 24 →
  /// 1px 선(내용 폭 전체) → 20 → 자동 분무 — 환기 시트(1635:6168)와 같은 틀.
  /// 칩은 CTA와 한 묶음(수동 분사 시간)이라 그 사이에 끼우지 않는다.
  Widget _mist(BuildContext context, Color accent, TelemetryReading? t) {
    final locked =
        ref.watch(mistLockProvider(widget.deviceId)).isLocked(DateTime.now());
    final run = ref.watch(mistRunProvider(widget.deviceId));
    final pending = ref.watch(mistPendingProvider(widget.deviceId)) ||
        ref.watch(controlPendingProvider(widget.deviceId)) != null ||
        run != null;
    // 분무 편집기·목록과 같은 #2E408C(humidAccent).
    final color = context.glass.humidAccent;
    final auto = _autoEnvBlock(t, color, vent: false);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ScheduleSection(
          label: 'home_mist_duration_label'.tr(),
          gap: 8,
          child: Row(children: [
            for (final (i, d) in MistDuration.values.indexed) ...[
              if (i > 0) const SizedBox(width: 4),
              Expanded(
                  child: ScheduleChoiceChip(
                      key: DeviceControlSheet.mistChipKey(d),
                      label: 'home_mist_seconds'.tr(args: ['${d.seconds}']),
                      selected: _mistChoice == d,
                      accent: color,
                      enabled: !pending,
                      onTap: () => setState(() => _mistChoice = d))),
            ],
          ])),
      const SizedBox(height: 24),
      // 6·9초는 3초씩 이어 보낸다 — 도는 동안 몇 번째인지와 [중지]를 보인다
      // (2026-09-25 사용자 결정, 서버가 긴 분사를 받기 전까지).
      if (run != null && run.duration.parts > 1) ...[
        Text(
            'home_mist_running_part'
                .tr(args: ['${run.part}', '${run.duration.parts}']),
            key: DeviceControlSheet.mistProgressKey,
            textAlign: TextAlign.center,
            style: managementStyle(context,
                size: 14, color: context.glass.textTertiary)),
        const SizedBox(height: 8),
        _SheetCta(
            key: DeviceControlSheet.mistStopKey,
            label: 'home_mist_stop'.tr(),
            color: color,
            onPressed: () => stopMistRun(widget.deviceId)),
      ] else
        _SheetCta(
            key: DeviceControlSheet.mistStartKey,
            label: 'home_mist_start_once'.tr(),
            color: color,
            onPressed: locked || pending
                ? null
                : () {
                    if (!_targetStillValid()) return;
                    final choice = _mistChoice;
                    ref
                        .read(mistChoiceStoreProvider)
                        .save(widget.deviceId, choice);
                    mistWithUndo(context, ref, widget.deviceId, choice);
                  }),
      if (auto != null)
        ..._autoEnvSection(
            context, auto, DeviceControlSheet.autoMistDividerKey),
    ]);
  }

  /// 환기·분무 시트 공통 자동 블록 틀(Figma 1635:6168 · 1783:12062):
  /// 위 내용 → 24 → 1px 선(내용 폭 전체) → 20 → 자동 토글.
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

  Widget _scheduled(BuildContext context, Color accent) {
    final schedules = ref.watch(schedulesProvider);
    // 불러오는 중·실패를 '예약 없음'처럼 그리면 유저가 같은 예약을 또 만든다
    // (2026-09-25 점검).
    if (!schedules.hasValue) {
      if (schedules.hasError) {
        return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                  'routine_load_failed'
                      .tr(args: [userFacingError(schedules.error!)]),
                  style: managementStyle(context,
                      size: 14, color: Theme.of(context).colorScheme.error)),
              const SizedBox(height: 8),
              _SheetCta(
                  label: 'retry'.tr(),
                  color: accent,
                  onPressed: () => ref.invalidate(schedulesProvider)),
            ]);
      }
      return const SkeletonListLoading(itemCount: 2);
    }
    final all = schedules.valueOrNull ?? const <Schedule>[];
    final rows = scheduleRows(all
        .where((s) => ScheduleDevice.of(s.action) == widget.device)
        .toList());
    final editing = _editing ??
        // 목록이 비어 있으면 바로 편집기(Figma 1106:6415/5648/4890/5524).
        (schedules.hasValue && rows.isEmpty ? const _Editing.add() : null);
    if (editing != null) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        ScheduleEditorBody(
            key: ValueKey(
                'sheet-editor-${editing.single?.id ?? editing.pair?.pairId ?? 'new'}'),
            device: editing.single == null && editing.pair == null
                ? widget.device
                : null,
            initial: editing.single,
            initialPair: editing.pair,
            coolDurations: ScheduleDevice.coolDurationsFor(
                ref.watch(fan2TimerMaxMsProvider)),
            onChanged: (d) => setState(() => _draft = d)),
        const SizedBox(height: 24),
        _SheetCta(
            key: DeviceControlSheet.saveScheduleKey,
            label: 'home_sheet_save_schedule'.tr(),
            color: accent,
            onPressed: _draft == null || _saving
                ? null
                : () {
                    _editing ??= editing;
                    _saveDraft();
                  }),
      ]);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      for (final (i, row) in rows.indexed) ...[
        if (i > 0) const SizedBox(height: 8),
        _row(row),
      ],
      if (rows.isNotEmpty) const SizedBox(height: 24),
      _SheetCta(
          key: DeviceControlSheet.addScheduleKey,
          label: 'home_sheet_add_schedule'.tr(),
          color: accent,
          onPressed: () => setState(() {
                _editing = const _Editing.add();
                _draft = null;
              })),
    ]);
  }

  Widget _row(Object row) {
    final runs = ref.watch(scheduleLastRunsProvider).valueOrNull ?? const {};
    if (row case final SchedulePair p) {
      final on = p.on;
      return ScheduleRow(
        key: Key('schedule_pair_${p.pairId}'),
        device: widget.device,
        title: '${on.hhmm}~${p.off.hhmm}',
        parts: [
          scheduleRepeatLabel(on.kind, on.daysOfWeek),
          scheduleStateLabel(p.enabled),
          if (p.isSkewed) 'routine_pair_skewed'.tr(),
          if (latestOf(runs, [on.id, p.off.id]) case final r?)
            scheduleLastRunLabel(r),
        ],
        enabled: p.enabled,
        toggleKey: Key('schedule_pair_toggle_${p.pairId}'),
        checkKey: Key('schedule_pair_check_${p.pairId}'),
        deleteMode: false,
        selected: false,
        onToggle: (v) => _guard(
            () => ref.read(schedulesProvider.notifier).setPairEnabled(p, v)),
        onTap: () => setState(() {
          _editing = _Editing.pair(p);
          _draft = null;
        }),
      );
    }
    final s = row as Schedule;
    return ScheduleRow(
      key: Key('schedule_${s.id}'),
      device: widget.device,
      title: scheduleSingleTitle(s, widget.device),
      parts: [
        scheduleRepeatLabel(s.kind, s.daysOfWeek),
        scheduleStateLabel(s.enabled),
        if (runs[s.id] case final r?) scheduleLastRunLabel(r),
      ],
      enabled: s.enabled,
      toggleKey: Key('schedule_toggle_${s.id}'),
      checkKey: Key('schedule_check_${s.id}'),
      deleteMode: false,
      selected: false,
      onToggle: (v) =>
          _guard(() => ref.read(schedulesProvider.notifier).setEnabled(s, v)),
      onTap: () => setState(() {
        _editing = _Editing.single(s);
        _draft = null;
      }),
    );
  }
}

/// Figma Toggle_L/R — 345×32 트랙 #E3E3E3 r18, 안쪽 2, 선택 칸 흰색 r14
/// 14/700 #3C3C3C, 비선택 14/600 #626262.
class _Segment extends StatelessWidget {
  const _Segment({required this.tab, required this.onChanged});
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
                      child: Text(label,
                          style: managementStyle(context,
                              size: 14,
                              weight:
                                  selected ? FontWeight.w700 : FontWeight.w600,
                              color: selected
                                  ? glass.textSecondary
                                  : glass.bodySecondary))))));
    }

    return Container(
        key: DeviceControlSheet.segmentKey,
        height: 32,
        padding: const EdgeInsets.all(2),
        decoration: BoxDecoration(
            color: glass.border, borderRadius: BorderRadius.circular(18)),
        child: Row(children: [
          half(DeviceControlTab.immediate, DeviceControlSheet.immediateTabKey,
              'home_sheet_tab_immediate'.tr()),
          half(DeviceControlTab.scheduled, DeviceControlSheet.scheduledTabKey,
              'home_sheet_tab_scheduled'.tr()),
        ]));
  }
}

/// "전원 · 켜짐" 행 — 345×48 흰색 r16, 글자 18/600 왼쪽 12, 스위치 오른쪽 8.
class _PowerRow extends StatelessWidget {
  const _PowerRow(
      {required this.label,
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
        key: DeviceControlSheet.powerRowKey,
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
                key: DeviceControlSheet.powerSwitchKey,
                value: on,
                color: accent,
                onChanged: enabled ? onChanged : (_) {}),
        ]));
    if (!loading) return row;
    return Stack(children: [
      row,
      Positioned.fill(
          child: ControlLoadingOverlay(
              key: DeviceControlSheet.loadingKey,
              borderRadius: BorderRadius.circular(16))),
    ]);
  }
}

/// 시트 CTA — 345×44 r12, 16/600/28 #FAFAFA, 비활성 #E3E3E3.
class _SheetCta extends StatelessWidget {
  const _SheetCta(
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
          child: Text(label)));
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
