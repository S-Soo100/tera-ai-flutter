import 'dart:async';

import 'package:clock/clock.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/foundation.dart' show setEquals;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../../../../core/theme/glass_palette.dart';
import '../../../../../shared/domain/keep_all_words.dart';
import '../../../../../shared/providers/clock_providers.dart';
import '../../../../../shared/widgets/figma_icon.dart';
import '../../../../../shared/widgets/viva_modal.dart';
import '../../../../my_cage/domain/actuator_state.dart';
import '../../../../my_cage/domain/device_settings.dart';
import '../../../../my_cage/presentation/device_settings_providers.dart';
import '../../../../my_cage/presentation/supabase_module_providers.dart';
import '../../../../my_cage/presentation/widgets/management_widgets.dart';
import '../../../domain/actuator_activity.dart';
import '../../../domain/bulk_targets.dart';
import '../../../domain/cage_labels.dart';
import '../../../domain/enclosure_set.dart';
import '../../../domain/fan_timer_duration.dart';
import '../../../domain/mist_duration.dart';
import '../../../domain/overlap_notice.dart';
import '../../../domain/running_timer.dart' show formatCountdownShort;
import '../../../domain/schedule.dart';
import '../../../domain/schedule_device.dart';
import '../../all_schedules_provider.dart';
import '../../auto_env_providers.dart';
import '../../bulk_control.dart';
import '../../cage_control_actions.dart';
import '../../control_pending.dart';
import '../../device_run_providers.dart';
import '../../home_control_providers.dart';
import '../../home_set_providers.dart';
import '../../overlap_notice_text.dart';
import '../auto_env_toggle.dart';
import '../control_feedback.dart';
import '../device_sheet_parts.dart';
import '../schedule_device_badge.dart' show scheduleDeviceColor;
import 'control_general_tab.dart' show kControlAdjustDelay;
import 'control_parts.dart';
import 'control_stepper.dart';
import 'device_picker_page.dart';

/// 이력·예약 조회를 기다리는 한도. 넘으면 모르는 채로 이어 간다.
const _kReadTimeout = Duration(seconds: 5);

/// 예약을 읽는 데 이보다 걸리면 기다리는 중임을 보인다. 평소에는 깜빡이지 않는다.
const _kSlowRead = Duration(milliseconds: 300);

/// 화면이 말하는 작동 시간. 안쪽 null은 '계속', 레코드가 null이면 모름이다.
typedef _Time = ({FanTimerDuration? value});

/// 남은 시간. 안쪽 null은 '계속', 레코드가 null이면 모름이다.
typedef _Left = ({Duration? value});

/// 일괄 화면의 기능 이름. 온열 매트는 Figma 표기("온열 매트")를 쓴다.
String bulkDeviceName(ScheduleDevice d) =>
    (d == ScheduleDevice.cool ? 'bulk_name_mat' : d.nameKey).tr();

Map<String, String> _namesOf(List<BulkTarget> targets) =>
    {for (final t in targets) t.deviceId: t.name};

/// 시트가 닫혀도 명령이 끝날 때까지 대상의 연결·텔레메트리·이력 구독을 붙든다.
/// 놓으면 다시 보내기가 멀쩡한 기기를 '연결 끊김'으로 읽는다.
Future<T> _sendBulk<T>(BuildContext context, ScheduleDevice device,
    Future<T> Function(BulkControl control) send) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final hold = container.listen(bulkTargetsProvider(device), (_, __) {});
  try {
    return await send(container.read(bulkControlProvider));
  } finally {
    hold.close();
  }
}

/// 지금 고른 기기들. [run]이 있으면 그 구성원이다.
@immutable
class _Scope {
  const _Scope(this.selected, {this.run, this.scheduledOnly = false});

  final List<BulkTarget> selected;
  final BulkRun? run;

  /// 고를 수 있는 기기가 없고 예약이 켠 기기만 있다 — [selected]가 그 기기들이고
  /// 끄기만 된다.
  final bool scheduledOnly;

  Set<String> get ids => {for (final t in selected) t.deviceId};

  /// 모두 켜져 있을 때만 켜짐이다(R5).
  bool get on =>
      selected.isNotEmpty &&
      (scheduledOnly || selected.every((t) => t.group == TargetGroup.on));
}

/// 명령을 보내는 동안 화면이 보일 목표.
typedef _Flight = ({bool on, Set<String> selected, String targetLabel});

/// {실행 기기 선택}을 연 순간과 지금 고른 것.
typedef _Picking = ({BulkRun? run, Set<String> initial, Set<String> draft});

/// 일괄 시트의 '일반' 탭(환기팬·LED·온열 매트)과 {실행 기기 선택}.
///
/// 선택은 저장하지 않는다(R11). 우선순위: 끄지 못한 기기 → 일부만 바뀌어 붙잡아
/// 둔 선택 → 도는 일괄 실행의 구성원 → 이 시트에서 고른 기기 → 지금 고를 수
/// 있는 기기 전부.
///
/// 선택 화면의 머리와 뒤로가기는 시트가 그린다 — [closePicker]를 부른다.
class BulkGeneralTab extends ConsumerStatefulWidget {
  const BulkGeneralTab({
    super.key,
    required this.device,
    required this.active,
    required this.onPicking,
  }) : assert(device != ScheduleDevice.heater && device != ScheduleDevice.mist);

  final ScheduleDevice device;

  /// 예약 탭으로 가면 false — 기다리던 시간 변경을 버린다.
  final bool active;
  final ValueChanged<bool> onPicking;

  @override
  ConsumerState<BulkGeneralTab> createState() => BulkGeneralTabState();
}

class BulkGeneralTabState extends ConsumerState<BulkGeneralTab> {
  /// 화살표로 고른 시간. null은 '계속'(기본값).
  FanTimerDuration? _time;

  /// 이 시트가 건 시간 — 이력이 따라오기 전이거나, 밝기를 바꾸며 남은 시간으로
  /// 다시 걸어 이력의 길이가 고른 값과 달라졌을 때 보인다.
  _Time? _sent;

  /// 켜진 채 바꾼 시간이 나가기를 기다리는 중.
  Timer? _adjust;

  /// 고른 기기. null은 전체.
  Set<String>? _picked;

  /// 끄지 못해 켜진 채 남은 기기 — 다시 누르면 이 기기들만 끈다.
  Set<String> _stuck = const {};

  /// 따로 켠 기기들을 바꾸다 일부만 됐을 때의 선택. 된 기기만 새 실행으로 묶여,
  /// 그대로 두면 안 된 기기가 켜진 채 선택에서 빠지고 끄기도 가지 않는다.
  Set<String> _held = const {};

  /// 누른 뒤 결과가 나올 때까지. 확인 창이 떠 있는 동안도 든다.
  bool _sending = false;
  _Flight? _flight;

  /// 켜기 전에 예약을 읽는 중이고, 답이 늦어 화면에 보이는가.
  bool _reading = false;
  Timer? _slowRead;

  /// 켠 뒤 이력이 따라올 때까지 붙잡아 두는 선택.
  Set<String>? _settling;

  double? _brightness;

  /// 아직 보내지 않은 밝기 변경의 직전 값 — 실패하면 여기로 되돌린다. 안의
  /// null은 고른 적이 없다는 뜻이다(기기마다 자기 밝기를 지킨다).
  ({double? value})? _brightnessBefore;

  _Picking? _picking;

  /// build에서 정한 값. 콜백은 이것을 읽는다.
  List<FanTimerDuration?> _choices = const [];

  ScheduleDevice get _device => widget.device;
  bool get _isLed => _device == ScheduleDevice.led;
  bool get _isMat => _device == ScheduleDevice.cool;
  bool get _isFan => _device == ScheduleDevice.fan;

  List<BulkTarget> get _targets => ref.read(bulkTargetsProvider(_device));
  DeviceRunState _runOf(String id) =>
      ref.read(deviceRunStateProvider((deviceId: id, device: _device)));

  @override
  void didUpdateWidget(BulkGeneralTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active && !widget.active && _adjust != null) _dropAdjust();
  }

  @override
  void dispose() {
    _adjust?.cancel();
    _slowRead?.cancel();
    super.dispose();
  }

  // ── 지금 상태 ──

  _Scope _scopeOf(List<BulkTarget> targets) {
    final selectable = [
      for (final t in targets)
        if (t.selectable) t
    ];
    List<BulkTarget> pick(Iterable<String> ids) => [
          for (final t in selectable)
            if (ids.contains(t.deviceId)) t
        ];
    if (_flight?.selected ?? _settling case final ids?) {
      return _Scope(pick(ids));
    }
    if (selectable.isEmpty) {
      final scheduled = [
        for (final t in targets)
          if (t.group == TargetGroup.scheduled) t
      ];
      return _Scope(scheduled, scheduledOnly: scheduled.isNotEmpty);
    }
    final run = currentBulkRun(targets);
    final stuck = [
      for (final t in pick(_stuck))
        if (t.group == TargetGroup.on) t
    ];
    if (stuck.isNotEmpty &&
        !setEquals(run?.memberIds.toSet(), _Scope(stuck).ids)) {
      return _Scope(stuck);
    }
    final held = pick(_held);
    if (held.any((t) => t.group == TargetGroup.on)) return _Scope(held);
    if (run != null) return _Scope(pick(run.memberIds), run: run);
    // 골라 둔 기기가 모두 끊겼으면 빈 채로 둔다 — 전체로 넘어가면 고르지 않은
    // 사육장이 켜진다.
    final picked = _picked;
    return _Scope(picked == null ? selectable : pick(picked));
  }

  String _targetLabel(List<BulkTarget> targets, Set<String> selected) {
    final s = targetSummary(targets, selected, bulkDeviceName(_device));
    return s.key.tr(
        args: s.key == 'bulk_target_one'
            ? [for (final name in s.args) shortCageName(name)]
            : s.args);
  }

  List<FanTimerDuration?> _choicesFor(
      List<BulkTarget> targets, int? Function(String id) maxMsOf) {
    final selectable = targets.where((t) => t.selectable);
    final limits = [
      for (final t in selectable.isEmpty ? targets : selectable)
        maxMsOf(t.deviceId)
    ];
    // 한 대라도 상한을 모르면 null — LED는 시간 줄을 그리지 않는다.
    final smallest = limits.isEmpty || limits.contains(null)
        ? null
        : limits.nonNulls.reduce((a, b) => a < b ? a : b);
    final times = switch (_device) {
      ScheduleDevice.fan => FanTimerDuration.ventilationChoices,
      ScheduleDevice.cool when limits.isEmpty => const <FanTimerDuration>[],
      ScheduleDevice.cool => FanTimerDuration.heaterChoices(smallest),
      _ => FanTimerDuration.ledChoices(smallest),
    };
    return times.isEmpty ? const [] : [...times, null];
  }

  /// 고른 시간. 지금 기기들이 못 쓰는 값이면 '계속'.
  FanTimerDuration? get _chosen => _choices.contains(_time) ? _time : null;
  Duration? get _chosenDuration => switch (_chosen) {
        final t? => Duration(minutes: t.minutes),
        null => null,
      };

  /// 이력이 말하는, 지금 도는 시간. 나중에 더한 기기는 남은 시간만 실려 있어
  /// 가장 긴 것을 쓴다. 모르거나 '계속'과 섞였거나 선택지에 없는 길이면 null.
  _Time? _knownTime(Iterable<DeviceRunState> runs, DateTime now) {
    Duration? longest;
    var steady = 0;
    var count = 0;
    for (final r in runs) {
      final a = r.activity;
      if (!r.isOn || !r.activityKnown || a == null) return null;
      count++;
      final end = a.endsAt;
      // 끝났는데 아직 켜짐(서버의 끄기가 늦은 LED)은 '계속'과 같다.
      if (end == null || (!end.isAfter(now) && !_isMat)) {
        steady++;
      } else if (longest == null || a.duration! > longest) {
        longest = a.duration;
      }
    }
    if (count == 0) return null;
    if (steady == count) return (value: null);
    if (steady > 0) return null;
    for (final d in FanTimerDuration.values) {
      if (Duration(minutes: d.minutes) == longest) return (value: d);
    }
    return null;
  }

  /// 고른 기기가 모두 함께 끝나면 그 시각. 자동 환기는 언제 꺼질지 모른다.
  static DateTime? _sharedEnd(List<BulkTarget> selected) {
    DateTime? first, last;
    for (final t in selected) {
      final end = t.auto ? null : t.endsAt;
      if (end == null) return null;
      if (first == null || end.isBefore(first)) first = end;
      if (last == null || end.isAfter(last)) last = end;
    }
    if (first == null || last == null) return null;
    return last.difference(first) <= kBulkRunEndTolerance ? last : null;
  }

  /// [run]의 남은 시간. 끝 시각이 없으면 구성원이 모두 '계속'인지 확인하고,
  /// 아니면 모름이다.
  _Left? _leftOf(BulkRun run, DateTime now) {
    if (run.endsAt case final end?) return (value: end.difference(now));
    return run.memberIds.any((id) => _runOf(id).timeLocked(now))
        ? null
        : (value: null);
  }

  double _reportedBrightness(Iterable<BulkTarget> selected) {
    for (final t in selected) {
      final r = ref.read(telemetryStreamProvider(t.deviceId)).valueOrNull;
      final v = r?.led == ActuatorState.on ? r?.ledBrightness : null;
      if (v != null && v > 0) {
        return ((v / 10).round() * 10).clamp(20, 100).toDouble();
      }
    }
    return 60;
  }

  /// 이 시트에서 밝기를 고르지 않았을 때 기기마다 지금 밝기 — 시간만 바꾸는데
  /// 저마다 다르던 밝기가 하나로 맞춰지면 안 된다.
  Map<String, int> _ownBrightness(Iterable<BulkTarget> selected) =>
      !_isLed || _brightness != null
          ? const {}
          : {
              for (final t in selected)
                if (ref.read(telemetryStreamProvider(t.deviceId)).valueOrNull
                    case final r?
                    when r.led == ActuatorState.on && (r.ledBrightness ?? 0) > 0)
                  t.deviceId: r.ledBrightness!
            };

  int? _brightnessToSend(Iterable<BulkTarget> selected) => _isLed
      ? (_brightness ?? _reportedBrightness(selected)).round()
      : null;

  // ── 보내기 ──

  /// 한 번에 하나만. 끝나면 목표 표시를 걷는다.
  Future<void> _exclusive(Future<void> Function() body) async {
    if (_sending) return;
    setState(() => _sending = true);
    try {
      await body();
    } finally {
      if (mounted) {
        setState(() {
          _sending = false;
          _flight = null;
          _rebasePicker();
        });
      }
    }
  }

  void _depart(bool on, Set<String> selected) => setState(() => _flight = (
        on: on,
        selected: selected,
        targetLabel: _targetLabel(_targets, selected),
      ));

  /// [ids]를 바꾼 뒤의 선택. [moved]가 전부면 새 실행이 그대로 선택이 된다.
  /// 일부만 됐으면([apart]: 묶여 있지 않던 기기들) 고른 그대로 붙잡아 둔다.
  void _hold(Set<String> ids, Iterable<String> moved, {bool apart = false}) {
    final all = moved.toSet().containsAll(ids);
    _held = !(all && ids.length > 1) && (_held.isNotEmpty || (apart && !all))
        ? ids
        : const {};
  }

  /// [changed]의 이력이 새 명령을 말할 때까지 선택과 시간을 붙잡아 둔다 — 그
  /// 사이에는 방금 켠 기기가 실행 id 없이 보인다.
  Future<void> _settle(Set<String> selected, Iterable<String> changed) async {
    setState(() => _settling = selected);
    await Future.wait([
      for (final id in changed)
        ref
            .read(deviceActivitiesProvider(id).future)
            .then<void>((_) {}, onError: (_) {})
    ]).timeout(_kReadTimeout, onTimeout: () => const []);
    if (mounted && identical(_settling, selected)) {
      setState(() {
        _settling = null;
        _rebasePicker();
      });
    }
  }

  /// 켜기가 예약과 겹치면 무엇이 언제 꺼지고 이어지는지 말하고 묻는다. 예약을
  /// 읽지 못한 기기도 그렇다고 말한다. 취소했거나 시트가 닫혔으면 false.
  ///
  /// [idsNow]는 지금 켤 기기다. 읽거나 묻는 사이 연결된 기기가 묻지 않은 채
  /// 켜지지 않게 매번 다시 본다. [durationAt]은 그 시각에 켜면 도는 시간이고
  /// null은 '계속'이다. 창을 연 채 예약 시각이 지나면 말한 것이 거짓이 되므로,
  /// 새로 할 말이 생긴 기기는 또 묻는다.
  Future<bool> _confirmOverlap(Iterable<String> Function() idsNow,
      Duration? Function(DateTime now) durationAt) async {
    final schedules = <String, List<Schedule>?>{};
    final told = <OverlapNotice>{};
    while (true) {
      if (!mounted) return false;
      final ids = idsNow().toList();
      final unread = ids.where((id) => !schedules.containsKey(id)).toList();
      if (unread.isNotEmpty) {
        schedules.addAll(await _readSchedules(unread));
        continue;
      }
      final now = clock.now();
      final duration = durationAt(now);
      final notices = [
        for (final id in ids)
          if (bulkOverlaps(id, schedules[id], _device,
                  now: now, duration: duration, spanStart: _spanStart(id, now))
              case final mine
              when !mine.every(told.contains))
            ...mine
      ];
      if (notices.isEmpty) return true;
      if (!await showVivaModal(context,
          message: 'bulk_overlap_title'.tr(),
          detail: keepAllWords(overlapNoticeText(notices,
              names: _namesOf(_targets), now: now)),
          cancelLabel: 'common_cancel'.tr(),
          confirmLabel: 'bulk_overlap_confirm'.tr())) {
        return false;
      }
      told.addAll(notices);
    }
  }

  /// 답이 늦으면 전원 줄에 기다리는 중임을 보인다. 아직 켜기로 한 것이 아니라
  /// 켜짐·꺼짐은 누르기 전 그대로 둔다.
  Future<Map<String, List<Schedule>?>> _readSchedules(List<String> ids) async {
    _slowRead = Timer(_kSlowRead, () => setState(() => _reading = true));
    try {
      return await readSchedulesOf(ref, ids, timeout: _kReadTimeout);
    } finally {
      _slowRead?.cancel();
      if (mounted && _reading) setState(() => _reading = false);
    }
  }

  /// 도는 일괄 타이머를 끄지 않고 이어 보내는 LED면 그 타이머를 켠 시각. 환기팬은
  /// 껐다 켜므로 서버가 새 구간으로 본다.
  DateTime? _spanStart(String id, DateTime now) {
    if (!_isLed) return null;
    final run = _runOf(id);
    final a = run.activity;
    if (!run.activityKnown || run.bulkRunId(now) == null) return null;
    return a?.endsAt == null ? null : a?.issuedAt;
  }

  Future<void> _power(bool on) => _exclusive(() async {
        _adjust?.cancel();
        _adjust = null;
        await (on ? _turnOn() : _turnOff());
      });

  Future<void> _turnOff() async {
    final targets = _targets;
    final scope = _scopeOf(targets);
    final ids = [
      for (final t in scope.selected)
        if (t.group != TargetGroup.off) t.deviceId,
      ...?scope.run?.offlineIds,
      // 붙잡아 둔 선택 중 끊긴 실행 구성원도 끄지 못했다고 알린다.
      if (scope.run == null)
        ...?currentBulkRun(targets)?.offlineIds.where(_held.contains),
    ];
    if (ids.isEmpty) return;
    final feedback = ControlFeedback.of(context);
    final names = _namesOf(targets);
    _depart(false, scope.ids);
    final r =
        await _sendBulk(context, _device, (c) => c.turnOff(_device, ids));
    feedback.show(
        bulkResultMessage(r, on: false, nameOf: (id) => names[id] ?? id));
    if (!mounted) return;
    _sent = null;
    _held = const {};
    _stuck = r.failed.keys.toSet();
  }

  Future<void> _turnOn() async {
    final duration = _chosenDuration;
    List<BulkTarget> plan() {
      final targets = _targets;
      final ids = turnAllOnTargets(
          targets, _scopeOf(targets).ids, duration, clock.now(),
          canExtend: !_isMat);
      return [
        for (final t in targets)
          if (ids.contains(t.deviceId)) t
      ];
    }

    if (!await _confirmOverlap(
        () => plan().map((t) => t.deviceId), (_) => duration)) {
      return;
    }
    // 묻는 사이 켜지거나 끊긴 기기가 있을 수 있다.
    final going = plan();
    if (going.isEmpty || !mounted) return;
    final feedback = ControlFeedback.of(context);
    final names = _namesOf(_targets);
    final selected = _scopeOf(_targets).ids;
    // 이미 더 오래 켜져 있어(온열 매트는 켜져 있기만 해도) 그대로 두는 곳(R6).
    // 말하지 않으면 고른 사육장이 왜 다 세지지 않는지 모른다.
    final sending = {for (final t in going) t.deviceId};
    final kept = [
      for (final t in _scopeOf(_targets).selected)
        if (!sending.contains(t.deviceId)) t.deviceId
    ];
    // 화면의 슬라이더와 같은 값 — 이미 켜져 있어 보내지 않는 기기의 밝기도 본다.
    final brightness = _brightnessToSend(_scopeOf(_targets).selected);
    _sent = (value: _chosen);
    _depart(true, selected);
    final r = await _sendBulk(
        context,
        _device,
        (c) => c.turnOn(_device, [for (final t in going) t.deviceId],
            runId: const Uuid().v4(),
            duration: duration,
            brightness: brightness,
            restart: _restarts(going, duration)));
    feedback
        .show(bulkResultMessage(r.leavingAsIs(kept),
            on: true, nameOf: (id) => names[id] ?? id));
    if (!mounted) return;
    _stuck = const {};
    _brightnessBefore = null;
    if (r.ok.isEmpty) {
      _sent = null;
    } else {
      _hold(selected, r.ok);
      unawaited(_settle(selected, r.ok));
    }
  }

  /// 껐다 켜야 새 시간이 걸리는 기기 — 타이머가 도는 팬은 시간 있는 켜기를
  /// 거절한다. '계속'은 끄지 않고도 바뀐다.
  Set<String> _restarts(List<BulkTarget> going, Duration? duration) =>
      !_isFan || duration == null
          ? const {}
          : {
              for (final t in going)
                if (t.group == TargetGroup.on) t.deviceId
            };

  // ── 켜진 채 바꾸기 ──

  /// 켜진 채 시간을 바꿀 수 있는가 — 모두 '계속'일 때만이다. 따로 켠 기기들도
  /// 된다(바꾸면 새 일괄 실행으로 묶인다). 자동 환기는 펌웨어 타이머가 돌고
  /// 있을 수 있고, 방금 끝난 타이머는 곧 꺼진다.
  bool _retimable(Iterable<DeviceRunState> runs, DateTime now) =>
      !_isMat &&
      _settling == null &&
      runs.isNotEmpty &&
      runs.every((r) =>
          r.isOn &&
          !r.timeLocked(now) &&
          !r.endingSoon(now) &&
          r.activity?.origin != ActivityOrigin.auto);

  void _step(int delta, {required bool on}) => setState(() {
        // 켜진 채 바꿀 수 있는 것은 '계속'뿐이라 거기서 출발한다.
        _time = cycleChoice(
            _choices, on && _adjust == null ? null : _chosen, delta);
        if (on) _scheduleAdjust();
      });

  void _scheduleAdjust() {
    _adjust?.cancel();
    _adjust = Timer(kControlAdjustDelay, _applyAdjust);
  }

  void _dropAdjust() {
    _adjust?.cancel();
    _adjust = null;
    _time = null;
    _sent = null;
    _revertBrightness();
  }

  /// 켜진 채 바꾼 시간(과 그 사이 바꾼 밝기)을 같은 실행으로 보낸다.
  Future<void> _applyAdjust() async {
    _adjust?.cancel();
    _adjust = null;
    // 다른 명령을 보내는 중이면 값만 되돌린다.
    if (_sending) return setState(_dropAdjust);
    await _exclusive(() async {
      /// 아직 시간을 바꿔도 되는 기기들. 그 사이 예약·다른 폰이 타이머를
      /// 걸었거나 이력을 모르게 됐으면 null.
      ({String? runId, Set<String> ids})? open() {
        final scope = _scopeOf(_targets);
        return _retimable(scope.ids.map(_runOf), clock.now())
            ? (runId: scope.run?.runId, ids: scope.ids)
            : null;
      }

      final scope = _scopeOf(_targets);
      // 기다리는 사이 꺼졌으면 고른 값은 다음에 켤 때 쓴다.
      if (!scope.on) {
        _brightnessBefore = null;
        return;
      }
      final run = open();
      if (run == null) return _dropAdjust();
      if (_chosen == null && _brightnessBefore == null) return;
      final duration = _chosenDuration;
      // 밝기만 바뀌었으면 도는 시간도 예약과의 관계도 그대로다.
      final confirmed = _chosen == null ||
          await _confirmOverlap(() => run.ids, (_) => duration);
      if (!mounted) return;
      final now = open();
      // 묻지 않은 기기가 늘었으면 보내지 않는다.
      if (!confirmed ||
          now == null ||
          now.runId != run.runId ||
          !run.ids.containsAll(now.ids)) {
        return _dropAdjust();
      }
      await _adjustRun(_scopeOf(_targets).selected,
          runId: run.runId,
          sent: (value: _chosen),
          durations: {for (final id in now.ids) id: duration},
          onFailed: _dropAdjust);
    });
  }

  /// 켜진 기기들에 바뀐 값을 보낸다. 잘되면 조용하고, 안 된 곳만 알린다. 한
  /// 대도 안 되면 [onFailed]. [runId]가 null이면 묶여 있지 않던 기기들이라 새
  /// 실행으로 묶는다.
  Future<void> _adjustRun(
    List<BulkTarget> selected, {
    required String? runId,
    required _Time? sent,
    required Map<String, Duration?> durations,
    required VoidCallback onFailed,
  }) async {
    final feedback = ControlFeedback.of(context);
    final names = _namesOf(_targets);
    final ids = _Scope(selected).ids;
    final brightness = _brightnessToSend(selected);
    final own = _ownBrightness(selected);
    _sent = sent;
    _depart(true, ids);
    final r = await _sendBulk(
        context,
        _device,
        (c) => c.turnOn(_device, durations.keys.toList(),
            runId: runId ?? const Uuid().v4(),
            durationById: durations,
            brightness: brightness,
            brightnessById: own));
    if (r.failed.isNotEmpty || r.offline.isNotEmpty) {
      feedback.show(
          bulkResultMessage(r, on: true, nameOf: (id) => names[id] ?? id));
    }
    if (!mounted) return;
    if (r.ok.isEmpty) return onFailed();
    _brightnessBefore = null;
    _hold(ids, r.ok, apart: runId == null);
    // 새 시간이 걸린 곳과 아닌 곳이 섞였다 — 시간은 이력이 말하는 대로 둔다.
    if (_held.isNotEmpty && r.ok.length < ids.length) _sent = null;
    unawaited(_settle(ids, r.ok));
  }

  void _revertBrightness() {
    if (_brightnessBefore case (:final value)) _brightness = value;
    _brightnessBefore = null;
  }

  void _dragBrightness(double v) => setState(() {
        _brightnessBefore ??= (value: _brightness);
        _brightness = v;
      });

  Future<void> _releaseBrightness() async {
    final scope = _scopeOf(_targets);
    if (!scope.on) {
      _brightnessBefore = null; // 꺼져 있으면 고르기만 한다.
      return;
    }
    // 끄는 도중에 잠겼다(이력 모름·예약 시작·다른 제어).
    if (_sending ||
        scope.scheduledOnly ||
        scope.selected.any((t) => !_runOf(t.deviceId).activityKnown)) {
      return setState(_revertBrightness);
    }
    // 시간이 나가기를 기다리는 중이면 한 명령으로 모은다.
    if (_adjust != null) return _scheduleAdjust();
    await _exclusive(() async {
      final now = clock.now();
      final runs = {for (final id in scope.ids) id: _runOf(id)};
      // 남은 시간을 함께 싣지 않으면 서버가 '계속'으로 읽어 꺼지지 않는다.
      final durations = <String, Duration?>{};
      for (final MapEntry(key: id, value: run) in runs.entries) {
        if (run.endingSoon(now)) continue;
        final left = run.remaining(now) ?? Duration.zero;
        durations[id] = left > Duration.zero ? left : null;
      }
      if (durations.isEmpty) {
        ControlFeedback.of(context).show('control_led_ending_soon'.tr());
        return _revertBrightness();
      }
      await _adjustRun(scope.selected,
          runId: scope.run?.runId,
          sent: _knownTime(runs.values, now) ?? _sent,
          durations: durations,
          onFailed: _revertBrightness);
    });
  }

  // ── 실행 기기 선택 ──

  /// 명령을 보내는 동안에는 새 실행을 아직 모른다. 그때 연 선택 화면의 기준을
  /// 끝난 뒤의 상태로 다시 잡는다(그동안 체크는 잠겨 있다) — 안 하면 여기서 뺀
  /// 기기가 꺼지지 않는다.
  void _rebasePicker() {
    final p = _picking;
    if (p == null || !setEquals(p.draft, p.initial)) return;
    final scope = _scopeOf(_targets);
    _picking = (run: scope.run, initial: scope.ids, draft: scope.ids);
  }

  void _openPicker() {
    // 바꾸던 시간은 지금 보낸다 — 고르는 도중에 나가면 무엇이 바뀌었는지 모른다.
    if (_adjust != null) unawaited(_applyAdjust());
    final scope = _scopeOf(_targets);
    setState(() =>
        _picking = (run: scope.run, initial: scope.ids, draft: scope.ids));
    widget.onPicking(true);
  }

  /// 선택 화면에서 돌아온다. 일괄 실행 중이었으면 바뀐 만큼만 끄고 켠다(R10).
  void closePicker() {
    final p = _picking;
    if (p == null) return;
    setState(() => _picking = null);
    widget.onPicking(false);
    if (setEquals(p.draft, p.initial)) return;
    final opened = p.run;
    // 고르는 사이 그 실행이 끝났으면 선택만 바뀐 것이다.
    if (opened == null ||
        _scopeOf(_targets).run?.runId != opened.runId) {
      return setState(() => _pick(p.draft));
    }
    unawaited(_exclusive(() => _changeMembers(opened.runId, p)));
  }

  void _pick(Set<String> ids) {
    final all = _targets.where((t) => t.selectable).map((t) => t.deviceId);
    _picked = ids.containsAll(all) ? null : ids;
    _stuck = const {};
    if (_held.isNotEmpty) _held = ids;
  }

  /// 연 뒤 사용자가 **직접 바꾼 것만** 적용한다 — 그 사이 다른 폰이 끈 구성원은
  /// 체크돼 있어도 다시 켜지 않는다.
  Future<void> _changeMembers(String runId, _Picking p) async {
    final lines = <String>[];
    final feedback = ControlFeedback.of(context);
    final dropped = <String>{};

    /// 지금 더하고 뺄 기기. 실행이 사라졌으면 null. 남은 시간이 모자라거나
    /// 모르면 더할 기기를 비우고 이유를 남긴다.
    ({List<String> remove, List<BulkTarget> add, Duration? left})? plan() {
      // 묻는 동안 여러 번 부른다. 이유는 마지막 것만 남긴다.
      lines.clear();
      dropped.clear();
      final targets = _targets;
      final run = _scopeOf(targets).run;
      if (run == null || run.runId != runId) return null;
      final add = [
        for (final t in targets)
          if (t.selectable &&
              p.draft.contains(t.deviceId) &&
              !p.initial.contains(t.deviceId) &&
              !run.memberIds.contains(t.deviceId) &&
              !(_isMat && t.group == TargetGroup.on))
            t
      ];
      final left = _leftOf(run, clock.now());
      final reason = add.isEmpty
          ? null
          : left == null
              ? 'bulk_add_end_unknown'
              : (left.value ?? kBulkMinRemaining) < kBulkMinRemaining
                  ? 'bulk_add_ending_soon'
                  : null;
      if (reason != null) {
        lines.add(reason.tr());
        dropped.addAll(add.map((t) => t.deviceId));
        add.clear();
      }
      return (
        remove: [
          for (final id in run.memberIds)
            if (p.initial.contains(id) && !p.draft.contains(id)) id
        ],
        add: add,
        left: left?.value,
      );
    }

    var going = plan();
    if (going == null) return;
    if (going.add.isNotEmpty) {
      final left = going.left;
      final end = left == null ? null : clock.now().add(left);
      // 취소하면 뺀 것까지 모두 되돌린다.
      if (!await _confirmOverlap(
          () => plan()?.add.map((t) => t.deviceId) ?? const [],
          (now) => end?.difference(now))) {
        return;
      }
      // 묻는 사이 시간이 흘렀다.
      going = plan();
      if (going == null || !mounted) return;
    }
    _pick(p.draft.difference(dropped));
    final (:remove, :add, :left) = going;
    if (remove.isEmpty && add.isEmpty) {
      if (lines.isNotEmpty) feedback.show(lines.join('\n'));
      return;
    }

    final targets = _targets;
    final names = _namesOf(targets);
    final members = _scopeOf(targets);
    final selected = members.ids
        .difference(remove.toSet())
        .union({for (final t in add) t.deviceId});
    final brightness = _brightnessToSend(members.selected);
    _sent = _knownTime(members.ids.map(_runOf), clock.now()) ?? _sent;
    _depart(true, selected);
    final (off, on) = await _sendBulk(
        context,
        _device,
        (c) => (
              remove.isEmpty
                  ? Future<BulkResult?>.value()
                  : c.turnOff(_device, remove),
              add.isEmpty
                  ? Future<BulkResult?>.value()
                  : c.turnOn(_device, [for (final t in add) t.deviceId],
                      runId: runId,
                      duration: left,
                      brightness: brightness,
                      restart: _restarts(add, left)),
            ).wait);
    String nameOf(String id) => names[id] ?? id;
    feedback.show([
      ...lines,
      if (off != null) bulkResultMessage(off, on: false, nameOf: nameOf),
      if (on != null) bulkResultMessage(on, on: true, nameOf: nameOf),
    ].join('\n'));
    if (mounted) unawaited(_settle(selected, [...?off?.ok, ...?on?.ok]));
  }

  List<PickerGroup> _groups(
      List<BulkTarget> targets, _Picking p, Set<String> retrying) {
    final now = clock.now();
    var ticking = false;
    String? note(BulkTarget t) {
      if (retrying.contains(t.deviceId)) return 'bulk_retrying'.tr();
      if (t.group != TargetGroup.on) return null;
      final run = ref.watch(
          deviceRunStateProvider((deviceId: t.deviceId, device: _device)));
      if (!run.activityKnown) return 'bulk_end_unknown'.tr();
      if (t.auto) return 'bulk_auto_on'.tr();
      final left = run.remaining(now);
      if (left == null || left == Duration.zero) return 'bulk_steady_on'.tr();
      ticking = true;
      return 'bulk_ends_in'.tr(args: [formatCountdownShort(left)]);
    }

    // 켜진 매트는 시간을 바꿀 수 없어 도는 실행에 더하지 못한다.
    bool fixed(BulkTarget t) =>
        _isMat &&
        p.run != null &&
        t.group == TargetGroup.on &&
        !p.initial.contains(t.deviceId);

    PickerGroup group(TargetGroup g, String title,
        {String? badge, bool selectable = false}) {
      final members = [
        for (final t in targets)
          if (t.group == g) t
      ];
      return PickerGroup(
        key: g.name,
        title: title,
        badge: badge,
        selectable: selectable,
        hint: members.any(fixed) ? 'bulk_mat_on_hint'.tr() : null,
        items: [
          for (final t in members)
            (
              id: t.deviceId,
              name: t.name,
              notes: [if (note(t) case final n?) n],
              enabled: !fixed(t),
            )
        ],
      );
    }

    String badge(bool on) => switch (_device) {
          ScheduleDevice.fan => FigmaIcons.fanBadge(on: on, compact: true),
          ScheduleDevice.led => FigmaIcons.ledBadge(on: on, compact: true),
          _ => on ? FigmaIcons.heatOn : FigmaIcons.heatOff,
        };
    final name = bulkDeviceName(_device);
    final groups = [
      group(TargetGroup.off, 'bulk_group_off'.tr(args: [name]),
          badge: badge(false), selectable: true),
      group(TargetGroup.on, 'bulk_group_on'.tr(args: [name]),
          badge: badge(true), selectable: true),
      group(TargetGroup.scheduled, 'bulk_group_scheduled'.tr()),
      group(TargetGroup.checking, 'control_checking'.tr()),
      group(TargetGroup.offline, 'bulk_group_power_off'.tr()),
    ];
    if (ticking) ref.watch(secondTickProvider);
    return groups;
  }

  // ── 그리기 ──

  @override
  Widget build(BuildContext context) {
    final glass = context.glass;
    final sets = ref.watch(homeDeviceSetsProvider);
    final targets = ref.watch(bulkTargetsProvider(_device));
    // 예약 탭으로 넘어가면 바로 보이게 읽어 둔다.
    ref.listen(allSchedulesProvider, (_, __) {});
    ref.listen(bulkTargetsProvider(_device), (_, next) {
      // 다 꺼졌다 다시 켜진 것은 이 시트가 건 시간이 아니다.
      if (_flight == null &&
          _settling == null &&
          next.every((t) => t.group != TargetGroup.on)) {
        _sent = null;
      }
    });
    var ready = sets.hasValue;
    for (final t in targets) {
      // 처음 읽는 동안에는 켜진 기기가 실행 id 없이 보인다. 그때 고르면 도는
      // 실행을 '모두 켜기'로 덮는다.
      if (!ref.watch(deviceActivitiesProvider(t.deviceId)
          .select((a) => a.hasValue || a.hasError))) {
        ready = false;
      }
    }
    final retrying = ref
        .watch(bulkRetryingProvider)
        .intersection({for (final t in targets) t.deviceId});

    if (_picking case final p?) {
      return PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) closePicker();
        },
        child: DevicePickerPage(
          groups: _groups(targets, p, retrying),
          selected: p.draft,
          onChanged: _sending || _settling != null || retrying.isNotEmpty
              ? null
              : (draft) => setState(() => _picking =
                  (run: p.run, initial: p.initial, draft: draft)),
        ),
      );
    }

    if (sets.hasError && !sets.hasValue) {
      return _Notice('bulk_load_failed'.tr(),
          onTap: () => ref.invalidate(homeDeviceSetsProvider));
    }
    final oldHubs = !_isMat
        ? const <String>[]
        : [
            for (final s in sets.valueOrNull ?? const <EnclosureSet>[])
              if (s.device?.id case final id?
                  when ref.watch(heaterAvailableForProvider(id)) &&
                      !ref.watch(bulkMatCapableProvider(id)))
                s.homeLabel
          ];
    final oldHubHint = oldHubs.isEmpty
        ? null
        : ControlHint('bulk_old_hub'.tr(args: [targetNames(oldHubs)]));
    if (ready && targets.isEmpty) {
      return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _Notice('bulk_no_target'.tr()),
            if (oldHubHint != null) oldHubHint,
          ]);
    }

    _choices = _choicesFor(
        targets,
        (id) => ref.watch(_isMat
            ? fan2TimerMaxMsForProvider(id)
            : ledTimerMaxMsForProvider(id)));
    final scope = _scopeOf(targets);
    final flight = _flight;
    final on = flight?.on ?? (ready && scope.on);
    final runs = [
      for (final t in scope.selected)
        ref.watch(
            deviceRunStateProvider((deviceId: t.deviceId, device: _device)))
    ];
    var busy = _sending || retrying.isNotEmpty;
    for (final t in scope.selected) {
      if (ref.watch(controlPendingProvider(t.deviceId)) != null ||
          ref.watch(mistPendingProvider(t.deviceId))) {
        busy = true;
      }
    }

    var now = clock.now();
    final end = on && flight == null ? _sharedEnd(scope.selected) : null;
    if (end != null && end.isAfter(now)) {
      ref.watch(secondTickProvider);
      now = clock.now();
    }
    final left = end?.difference(now);

    final auto = runs.isNotEmpty &&
        runs.every((r) =>
            r.isOn &&
            r.activityKnown &&
            r.activity?.origin == ActivityOrigin.auto);
    final _Time? time;
    if (!on || _adjust != null) {
      time = (value: _chosen);
    } else if (flight != null || _settling != null) {
      time = _sent;
    } else {
      time = auto ? null : _knownTime(runs, now) ?? _sent;
    }
    final usable = ready && !busy && scope.selected.isNotEmpty;
    final timeEnabled = usable &&
        !scope.scheduledOnly &&
        (!on || _retimable(runs, now));
    final brightnessEnabled = usable &&
        !scope.scheduledOnly &&
        _settling == null &&
        !(on && runs.any((r) => !r.activityKnown));

    final label = !ready
        ? 'control_checking'.tr()
        : flight == null && scope.selected.isEmpty
            ? _lockedLabel(targets)
            : !on
                ? 'device_state_off'.tr()
                : left != null && left > Duration.zero
                    ? 'control_on_ends_in'
                        .tr(args: [formatCountdownShort(left)])
                    : 'device_state_on'.tr();
    final accent = scheduleDeviceColor(context, _device) ?? glass.textPrimary;

    final rows = [
      if (_choices.isNotEmpty)
        ControlStepper(
          label: 'control_run_time'.tr(),
          value: time != null
              ? (time.value?.labelKey ?? 'home_fan_steady_on').tr()
              : (auto ? 'control_time_auto' : 'home_value_none').tr(),
          onPrev: timeEnabled ? () => _step(-1, on: on) : null,
          onNext: timeEnabled ? () => _step(1, on: on) : null,
        ),
      ControlNavRow(
        label: 'bulk_targets_label'.tr(),
        value: !ready
            ? 'home_value_none'.tr()
            : flight?.targetLabel ?? _targetLabel(targets, scope.ids),
        onTap: ready && !scope.scheduledOnly ? _openPicker : null,
      ),
      if (_isLed && _watchDimmable(targets))
        _brightnessRow(scope.selected, accent, enabled: brightnessEnabled),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (ready && scope.scheduledOnly) ...[
          const ScheduleRunningCard(),
          const SizedBox(height: kControlGap),
        ],
        ControlListCard(children: rows),
        const SizedBox(height: kControlGap),
        ControlPowerRow(
            label: label,
            on: on,
            accent: accent,
            enabled: usable,
            loading: flight != null || _reading,
            onChanged: _power),
        if (retrying.isNotEmpty)
          ControlHint('bulk_retrying_names'.tr(args: [
            targetNames([
              for (final t in targets)
                if (retrying.contains(t.deviceId)) t.name
            ])
          ])),
        if (_isMat) ...[
          if (on) ControlHint('home_heater_locked_hint'.tr()),
          ControlHint('home_heater_spec_hint'.tr()),
        ],
        if (oldHubHint != null) oldHubHint,
        if (_isFan)
          _BulkAutoSection(
              targets: targets,
              vent: true,
              locked: !ready || scope.scheduledOnly),
      ],
    );
  }

  /// 고른 기기를 하나도 제어할 수 없는 이유.
  String _lockedLabel(List<BulkTarget> targets) {
    final picked = _picked;
    return (targets.any((t) =>
                t.group == TargetGroup.checking &&
                (picked == null || picked.contains(t.deviceId)))
            ? 'control_checking'
            : 'control_offline')
        .tr();
  }

  bool _watchDimmable(List<BulkTarget> targets) {
    final ids = {for (final t in targets) t.deviceId};
    return ref.watch(deviceListProvider.select((l) =>
        l.valueOrNull?.any((d) => ids.contains(d.id) && d.ledDimmable) ??
        false));
  }

  Widget _brightnessRow(List<BulkTarget> selected, Color accent,
      {required bool enabled}) {
    for (final t in selected) {
      // 밝기 보고가 바뀌면 슬라이더가 따라간다.
      ref.watch(telemetryStreamProvider(t.deviceId)
          .select((r) => r.valueOrNull?.ledBrightness));
    }
    final value = _brightness ?? _reportedBrightness(selected);
    return ControlBrightnessRow(
      value: value,
      accent: accent,
      onChanged: enabled ? (v) => _dragBrightness(v) : null,
      onChangeEnd: (_) => _releaseBrightness(),
    );
  }
}

/// 제어할 것이 없을 때 카드 대신 보이는 글.
class _Notice extends StatelessWidget {
  const _Notice(this.text, {this.onTap});

  final String text;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 24),
          child: Text(text,
              textAlign: TextAlign.center,
              style: managementStyle(context,
                  size: 14, color: context.glass.textTertiary)),
        ),
      );
}

// ── 분무 ────────────────────────────────────────────────────────────

/// 분무 일괄(`2481:5952`) — 시간을 고르고 [1회 분사 시작]을 누르면 실행 취소
/// 2초 뒤 연결된 사육장 모두에 한 번씩 나간다. 그림에 '실행 기기' 줄이 없다.
class BulkMistTab extends ConsumerStatefulWidget {
  const BulkMistTab({super.key});

  @override
  ConsumerState<BulkMistTab> createState() => _BulkMistTabState();
}

class _BulkMistTabState extends ConsumerState<BulkMistTab> {
  MistDuration _choice = MistDuration.defaultValue;
  bool _sending = false;

  void _step(int delta) => setState(
      () => _choice = cycleChoice(MistDuration.values, _choice, delta));

  Future<void> _start() async {
    final targets = ref.read(bulkTargetsProvider(ScheduleDevice.mist));
    final ids = [
      for (final t in targets)
        if (t.selectable) t.deviceId
    ];
    if (_sending || ids.isEmpty) return;
    final names = _namesOf(targets);
    final feedback = ControlFeedback.of(context);
    setState(() => _sending = true);
    try {
      await _sendBulk(
          context,
          ScheduleDevice.mist,
          (c) => c.mist(feedback, ids, _choice,
              nameOf: (id) => names[id] ?? id));
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final sets = ref.watch(homeDeviceSetsProvider);
    final targets = ref.watch(bulkTargetsProvider(ScheduleDevice.mist));
    if (sets.hasError && !sets.hasValue) {
      return _Notice('bulk_load_failed'.tr(),
          onTap: () => ref.invalidate(homeDeviceSetsProvider));
    }
    if (sets.hasValue && targets.isEmpty) {
      return _Notice('bulk_no_target'.tr());
    }
    final retrying = ref
        .watch(bulkRetryingProvider)
        .intersection({for (final t in targets) t.deviceId});
    final waiting = _sending || retrying.isNotEmpty;
    var free = 0;
    for (final t in targets.where((t) => t.selectable)) {
      final id = t.deviceId;
      final pending = ref.watch(mistPendingProvider(id));
      final control = ref.watch(controlPendingProvider(id));
      final run = ref.watch(mistRunProvider(id));
      final lock = ref.watch(mistLockProvider(id));
      if (!pending &&
          control == null &&
          run == null &&
          !lock.isLocked(clock.now())) {
        free++;
      }
    }
    final linked = targets.any((t) => t.selectable);
    final checking = !sets.hasValue ||
        targets.any((t) => t.group == TargetGroup.checking);
    final ready = linked && !waiting;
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
          label: (linked
                  ? 'home_mist_start_once'
                  : checking
                      ? 'control_checking'
                      : 'control_offline')
              .tr(),
          color: context.glass.humidAccent,
          // 모두 분무·제어 중이면 누를 것이 없다. 일부만이면 나머지에 보내고
          // 결과가 빠진 이름을 밝힌다.
          onPressed: ready && free > 0 ? _start : null,
        ),
        if (retrying.isNotEmpty)
          ControlHint('bulk_retrying_names'.tr(args: [
            targetNames([
              for (final t in targets)
                if (retrying.contains(t.deviceId)) t.name
            ])
          ])),
        _BulkAutoSection(targets: targets, vent: false, locked: !linked),
      ],
    );
  }
}

// ── 자동 환기 · 자동 분무 ───────────────────────────────────────────

/// 그 장치를 보고하는 모든 사육장의 자동 설정. 모두 켜져 있을 때만 켜짐이고,
/// 섞였으면 꺼진 곳만 켠다(R16). 서버 설정이라 연결이 끊긴 곳도 저장한다.
class _BulkAutoSection extends ConsumerStatefulWidget {
  const _BulkAutoSection(
      {required this.targets, required this.vent, required this.locked});

  final List<BulkTarget> targets;

  /// true = 자동 환기, false = 자동 분무.
  final bool vent;
  final bool locked;

  @override
  ConsumerState<_BulkAutoSection> createState() => _BulkAutoSectionState();
}

class _BulkAutoSectionState extends ConsumerState<_BulkAutoSection> {
  bool _saving = false;

  bool _isOn(DeviceSettings s) =>
      widget.vent ? s.autoVentEnabled : s.autoMistEnabled;

  Future<void> _save(List<String> ids, bool value) async {
    if (_saving) return;
    final names = _namesOf(widget.targets);
    // 저장 중 시트가 닫혀도 실패는 알린다.
    final feedback = ControlFeedback.of(context);
    setState(() => _saving = true);
    final failed = <String>[];
    try {
      await Future.wait([
        for (final id in ids)
          if (ref.read(deviceSettingsProvider(id)).valueOrNull case final s?
              when _isOn(s) != value)
            () async {
              try {
                final notifier = ref.read(deviceSettingsProvider(id).notifier);
                await (widget.vent
                    ? notifier.saveAuto(vent: value)
                    : notifier.saveAuto(mist: value));
              } catch (e) {
                debugPrint('[auto-env] $id save failed: $e');
                failed.add(id);
              }
            }()
      ]);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
    if (failed.isEmpty) return;
    feedback.show('bulk_auto_save_failed'.tr(args: [
      [
        for (final id in ids)
          if (failed.contains(id))
            'bulk_quoted_name'.tr(args: [names[id] ?? id])
      ].join(', ')
    ]));
  }

  @override
  Widget build(BuildContext context) {
    final vent = widget.vent;
    if (!ref.watch(autoEnvReleasedProvider)) return const SizedBox.shrink();
    final settings = <String, AsyncValue<DeviceSettings>>{};
    for (final t in widget.targets) {
      final reported = ref.watch(telemetryStreamProvider(t.deviceId)
          .select((r) => vent ? r.valueOrNull?.fan : r.valueOrNull?.relay));
      if (reported == null || reported == ActuatorState.unavailable) continue;
      settings[t.deviceId] = ref.watch(deviceSettingsProvider(t.deviceId));
    }
    if (settings.isEmpty) return const SizedBox.shrink();
    final failed = [
      for (final e in settings.entries)
        if (e.value.hasError) e.key
    ];
    final loading =
        settings.values.any((s) => s.isLoading && !s.hasValue && !s.hasError);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const ControlDivider(),
        AutoEnvToggle(
          label: (vent ? 'auto_vent_label' : 'auto_mist_label').tr(),
          description: (failed.isNotEmpty
                  ? 'auto_env_load_failed'
                  : vent
                      ? 'bulk_auto_vent_desc'
                      : 'bulk_auto_mist_desc')
              .tr(),
          value: settings.values
              .every((s) => s.hasValue && _isOn(s.requireValue)),
          enabled: !widget.locked &&
              settings.values.every((s) => s is AsyncData<DeviceSettings>),
          loading: loading && failed.isEmpty,
          saving: _saving,
          accent: vent ? context.glass.deviceFan : context.glass.humidAccent,
          onChanged: (v) => _save(settings.keys.toList(), v),
          onRetry: failed.isEmpty
              ? null
              : () {
                  for (final id in failed) {
                    ref.invalidate(deviceSettingsProvider(id));
                  }
                },
        ),
      ],
    );
  }
}
