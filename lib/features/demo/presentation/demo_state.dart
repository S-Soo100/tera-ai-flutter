import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// 데모에서 켜고 끌 수 있는 기기. 온열매트는 기준 사육장 기기 정보대로
/// '비활성'이라 없고, 히터 켜기 진입점은 만들지 않는다(CLAUDE.md).
enum DemoActuator { fan, mist, led }

/// 둘러보기 화면 속 상태 — 서버·기기로 가지 않는다. 데모를 나가면 사라진다.
@immutable
class DemoState {
  const DemoState({
    this.on = const <DemoActuator>{},
    this.mistUntil,
    this.likedPosts = const <int>{},
  });

  /// 켜진 기기(화면 속 상태).
  final Set<DemoActuator> on;

  /// 분무 중이면 끝나는 시각.
  final DateTime? mistUntil;

  /// 좋아요를 누른 예시 글 순번.
  final Set<int> likedPosts;

  DemoState copyWith({
    Set<DemoActuator>? on,
    DateTime? Function()? mistUntil,
    Set<int>? likedPosts,
  }) =>
      DemoState(
        on: on ?? this.on,
        mistUntil: mistUntil != null ? mistUntil() : this.mistUntil,
        likedPosts: likedPosts ?? this.likedPosts,
      );
}

/// 데모 내부 UI 상태(계획서 선택지 4). autoDispose라 데모 화면이 사라지면
/// 함께 사라진다 — 다시 들어오면 처음 상태다.
class DemoStateNotifier extends AutoDisposeNotifier<DemoState> {
  @override
  DemoState build() => const DemoState();

  /// [actuator]를 화면 속에서만 켜고 끈다.
  void toggle(DemoActuator actuator) {
    final next = {...state.on};
    if (!next.remove(actuator)) next.add(actuator);
    state = state.copyWith(on: next);
  }

  /// 분무를 [until]까지 '분무 중'으로 둔다. 이미 분무 중이면 무시하고 false.
  bool startMist(DateTime now, DateTime until) {
    final running = state.mistUntil;
    if (running != null && running.isAfter(now)) return false;
    state = state.copyWith(mistUntil: () => until);
    return true;
  }

  /// 분무 표시를 끝낸다.
  void endMist() => state = state.copyWith(mistUntil: () => null);

  /// 예시 글 [index]의 좋아요를 화면 속에서만 뒤집는다.
  void toggleLike(int index) {
    final next = {...state.likedPosts};
    if (!next.remove(index)) next.add(index);
    state = state.copyWith(likedPosts: next);
  }
}

final demoStateProvider =
    AutoDisposeNotifierProvider<DemoStateNotifier, DemoState>(
        DemoStateNotifier.new);
