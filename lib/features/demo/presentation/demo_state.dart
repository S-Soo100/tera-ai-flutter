import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/config/feature_flags.dart';
import '../../home/domain/fan_timer_duration.dart';
import '../../home/domain/mist_duration.dart';

/// 데모의 "지금". 기본은 기기 시계이고, 테스트가 고정 시각으로 덮는다.
/// 데모 기록은 이 시각의 날짜로 옮겨지고(`DemoCageFixture.rebasedTo`),
/// 오늘 그래프·기록·현재값이 이 시각에서 잘린다. 환기팬·온열 매트의 꺼질
/// 시각([DemoState.fanOffAt])도 이 시각으로 계산한다.
final demoClockProvider =
    Provider.autoDispose<DateTime Function()>((ref) => DateTime.now);

/// 데모 사육장의 온열 매트(fan2) 타이머 상한 — 새 허브(0.5.40+)가 보고하는
/// `capabilities.fan2_timer_max_ms` 12시간. 선택지는 6·8·12시간 + 계속
/// ([FanTimerDuration.heaterChoices]).
const kDemoFan2TimerMaxMs = 12 * 3600000;

/// 데모 사육장의 LED 자동 끄기 상한 — 통합제어와 함께 서버가 내려 줄
/// `capabilities.led_timer_max_ms` 3시간. 새 시트([DemoState]의 LED 시간)만 쓴다.
const kDemoLedTimerMaxMs = 3 * 3600000;

/// 데모에서 켜고 끌 수 있는 기기. 데모 사육장은 허브라 온열 매트(fan2)도
/// 켜고 끈다(계획서 2026-12-17-demo-control-sheet 선택지 2). 릴레이 히터
/// (`heater_on`)는 데모에 없다 — 히터 켜기 진입점은 만들지 않는다(CLAUDE.md).
enum DemoActuator { fan, mist, heatMat, led }

/// 둘러보기 화면 속 상태 — 서버·기기로 가지 않는다. 데모를 나가면 사라진다.
@immutable
class DemoState {
  const DemoState({
    this.on = const <DemoActuator>{},
    this.misting = false,
    this.fanChoice = FanTimerDuration.m30,
    this.heatMatChoice = FanTimerDuration.h6,
    this.ledChoice,
    this.mistChoice = MistDuration.defaultValue,
    this.fanOffAt,
    this.heatMatOffAt,
    this.ledOffAt,
    this.autoVent = false,
    this.autoMist = false,
    this.likedPosts = const <int>{},
  });

  /// 켜진 기기(화면 속 상태). 분무는 [misting]으로 따로 본다.
  final Set<DemoActuator> on;

  /// 분무 중 — [DemoStateNotifier.startMist]가 켜고, 고른 초가 지나면 푼다.
  final bool misting;

  /// 환기팬 작동 시간(null = 계속). 켜기에 성공했을 때만 바뀐다 — 실제 앱
  /// `fan_choice_store`의 기본 30분과 같다.
  final FanTimerDuration? fanChoice;

  /// 온열 매트 작동 시간(null = 계속). 기본은
  /// `heaterChoices(kDemoFan2TimerMaxMs).first`(6시간, 테스트가 확인).
  final FanTimerDuration? heatMatChoice;

  /// LED 작동 시간(null = 계속). 새 시트만 고른다.
  final FanTimerDuration? ledChoice;

  /// 분무 분사 시간 — 분사를 시작했을 때만 바뀐다(기본 3초).
  final MistDuration mistChoice;

  /// 스스로 꺼질 시각(타이머 없이 켰거나 꺼졌으면 null).
  final DateTime? fanOffAt;
  final DateTime? heatMatOffAt;
  final DateTime? ledOffAt;

  /// 자동 환기·분무 — 화면에서만 바뀐다(기본 꺼짐).
  final bool autoVent;
  final bool autoMist;

  /// 좋아요를 누른 예시 글 순번.
  final Set<int> likedPosts;

  /// [a]의 작동 시간(null = 계속).
  FanTimerDuration? choiceOf(DemoActuator a) => switch (a) {
        DemoActuator.fan => fanChoice,
        DemoActuator.heatMat => heatMatChoice,
        DemoActuator.led => ledChoice,
        DemoActuator.mist => null,
      };

  /// 켜진 [a]가 스스로 꺼질 시각(없으면 null).
  DateTime? offAtOf(DemoActuator a) => !on.contains(a)
      ? null
      : switch (a) {
          DemoActuator.fan => fanOffAt,
          DemoActuator.heatMat => heatMatOffAt,
          DemoActuator.led => ledOffAt,
          DemoActuator.mist => null,
        };

  DemoState copyWith({
    Set<DemoActuator>? on,
    bool? misting,
    FanTimerDuration? Function()? fanChoice,
    FanTimerDuration? Function()? heatMatChoice,
    FanTimerDuration? Function()? ledChoice,
    MistDuration? mistChoice,
    DateTime? Function()? fanOffAt,
    DateTime? Function()? heatMatOffAt,
    DateTime? Function()? ledOffAt,
    bool? autoVent,
    bool? autoMist,
    Set<int>? likedPosts,
  }) =>
      DemoState(
        on: on ?? this.on,
        misting: misting ?? this.misting,
        fanChoice: fanChoice != null ? fanChoice() : this.fanChoice,
        heatMatChoice:
            heatMatChoice != null ? heatMatChoice() : this.heatMatChoice,
        ledChoice: ledChoice != null ? ledChoice() : this.ledChoice,
        mistChoice: mistChoice ?? this.mistChoice,
        fanOffAt: fanOffAt != null ? fanOffAt() : this.fanOffAt,
        heatMatOffAt: heatMatOffAt != null ? heatMatOffAt() : this.heatMatOffAt,
        ledOffAt: ledOffAt != null ? ledOffAt() : this.ledOffAt,
        autoVent: autoVent ?? this.autoVent,
        autoMist: autoMist ?? this.autoMist,
        likedPosts: likedPosts ?? this.likedPosts,
      );
}

/// 데모 내부 UI 상태(계획서 선택지 4). autoDispose라 데모 화면이 사라지면
/// 함께 사라진다 — 다시 들어오면 처음 상태다.
///
/// 만료(분무 종료·환기팬/온열 매트 자동 꺼짐)는 이 notifier가 쥔 [Timer]가
/// 푼다 — 시계 비교가 아니라서 고정 시계 테스트에서도 풀린다. 다시 켜거나
/// 끄면 이전 Timer를 취소하고, 데모를 나가면([Ref.onDispose]) 모두 취소한다.
class DemoStateNotifier extends AutoDisposeNotifier<DemoState> {
  final Map<DemoActuator, Timer> _timers = {};

  @override
  DemoState build() {
    ref.onDispose(_cancelAll);
    // 통합제어의 처음 시간은 세 기기 모두 '계속'이다.
    return ref.watch(integratedControlProvider)
        ? const DemoState(fanChoice: null, heatMatChoice: null)
        : const DemoState();
  }

  void _cancelAll() {
    for (final t in _timers.values) {
      t.cancel();
    }
    _timers.clear();
  }

  void _cancel(DemoActuator a) => _timers.remove(a)?.cancel();

  /// [a]를 화면 속에서만 켠다. [duration](null = 계속)을 작동 시간으로
  /// 기억하고, 시간이 있으면 그만큼 뒤 스스로 꺼진다. 이미 켜져 있으면 타이머를
  /// 새로 시작한다. 분무는 [startMist].
  void turnOn(DemoActuator a, {FanTimerDuration? duration}) {
    if (a == DemoActuator.mist) {
      assert(false, '분무는 startMist로 시작한다');
      return;
    }
    _cancel(a);
    final DateTime? offAt = duration == null
        ? null
        : ref.read(demoClockProvider)().add(_lengthOf(duration));
    final on = {...state.on, a};
    state = switch (a) {
      DemoActuator.fan => state.copyWith(
          on: on, fanChoice: () => duration, fanOffAt: () => offAt),
      DemoActuator.heatMat => state.copyWith(
          on: on, heatMatChoice: () => duration, heatMatOffAt: () => offAt),
      _ => state.copyWith(
          on: on, ledChoice: () => duration, ledOffAt: () => offAt),
    };
    if (duration != null) {
      _timers[a] = Timer(_lengthOf(duration), () => _expire(a));
    }
  }

  /// [a]를 화면 속에서만 끈다. 고른 작동 시간은 그대로 둔다.
  void turnOff(DemoActuator a) {
    assert(a != DemoActuator.mist, '분무는 끄지 않는다(고른 초가 지나면 끝)');
    _cancel(a);
    _clearOn(a);
  }

  /// 꺼질 시각이 [now] 이전인 기기를 바로 끈다. 기기가 잠든 동안 [Timer]는
  /// 멈추지만 벽시계는 가서, 깨어난 뒤 "0s 뒤 꺼짐"으로 남지 않게 그리드와
  /// 시트의 1초 tick이 부른다(실제 앱도 남은 시간을 벽시계로 본다).
  void expireDue(DateTime now) {
    for (final a in [...state.on]) {
      final offAt = state.offAtOf(a);
      if (offAt != null && !offAt.isAfter(now)) turnOff(a);
    }
  }

  void _expire(DemoActuator a) {
    _timers.remove(a);
    _clearOn(a);
  }

  void _clearOn(DemoActuator a) => state = state.copyWith(
        on: {...state.on}..remove(a),
        fanOffAt: a == DemoActuator.fan ? () => null : null,
        heatMatOffAt: a == DemoActuator.heatMat ? () => null : null,
        ledOffAt: a == DemoActuator.led ? () => null : null,
      );

  /// 분무를 [d]만큼 '분무 중'으로 두고 [d]를 분사 시간으로 기억한다. 이미
  /// 분무 중이면 무시하고 false.
  bool startMist(MistDuration d) {
    if (state.misting) return false;
    _cancel(DemoActuator.mist);
    state = state.copyWith(misting: true, mistChoice: d);
    _timers[DemoActuator.mist] =
        Timer(Duration(milliseconds: d.milliseconds), () {
      _timers.remove(DemoActuator.mist);
      state = state.copyWith(misting: false);
    });
    return true;
  }

  /// 자동 환기를 화면 속에서만 뒤집는다.
  void toggleAutoVent() => state = state.copyWith(autoVent: !state.autoVent);

  /// 자동 분무를 화면 속에서만 뒤집는다.
  void toggleAutoMist() => state = state.copyWith(autoMist: !state.autoMist);

  /// 예시 글 [index]의 좋아요를 화면 속에서만 뒤집는다.
  void toggleLike(int index) {
    final next = {...state.likedPosts};
    if (!next.remove(index)) next.add(index);
    state = state.copyWith(likedPosts: next);
  }

  static Duration _lengthOf(FanTimerDuration d) => Duration(minutes: d.minutes);
}

final demoStateProvider =
    AutoDisposeNotifierProvider<DemoStateNotifier, DemoState>(
        DemoStateNotifier.new);
