/// 앱 수명주기 훅 — 앱이 켜져 있는 동안 LCD를 사육장 이름에 맞춘다
/// (2026-12-18 D3·D8). 대기열·판정은 `lcd_name_sync.dart`.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'lcd_name_sync_providers.dart';

/// 앱 루트에 한 번 감싼다(`app.dart` builder). 화면을 그리지 않는다.
///
/// - 콜드 스타트(첫 프레임 뒤)와 백그라운드 복귀 때 [LcdNameSync.runAll].
/// - 앞에 떠 있는 동안 30초마다 대기열을 보고, 항목이 있을 때만 `runAll`.
///   대기열은 다른 화면의 `request`로도 생기므로 확인 타이머는 계속 돈다
///   (`hasPending`은 이 폰 Hive만 읽는 가벼운 확인이다).
/// - 백그라운드(hidden·paused)에선 타이머를 멈추고 복귀 때 다시 켠다.
///
/// 계정이 없으면(로그아웃·둘러보기) `runAll`이 아무것도 하지 않는다.
/// 겹침 방지는 `runAll` 안에 있다 — build에서 provider를 watch해 인스턴스를
/// 하나로 붙잡아 두는 이유다(autoDispose).
class LcdNameSyncObserver extends ConsumerStatefulWidget {
  const LcdNameSyncObserver({super.key, required this.child});

  final Widget child;

  @override
  ConsumerState<LcdNameSyncObserver> createState() =>
      _LcdNameSyncObserverState();
}

class _LcdNameSyncObserverState extends ConsumerState<LcdNameSyncObserver> {
  static const _tick = Duration(seconds: 30);

  AppLifecycleListener? _lifecycle;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(
      onResume: _onResume,
      onHide: _stopTimer,
      onPause: _stopTimer,
    );
    // 콜드 스타트도 한 번 — resumed 이벤트는 백그라운드 복귀에만 온다.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _run();
      if (_inForeground) _startTimer();
    });
  }

  @override
  void dispose() {
    _stopTimer();
    _lifecycle?.dispose();
    super.dispose();
  }

  /// 아직 상태 보고가 없거나(null) 화면에 보이는 상태.
  bool get _inForeground {
    final state = WidgetsBinding.instance.lifecycleState;
    return state == null ||
        state == AppLifecycleState.resumed ||
        state == AppLifecycleState.inactive;
  }

  void _onResume() {
    if (!mounted) return;
    _run();
    _startTimer();
  }

  void _startTimer() {
    _timer?.cancel();
    _timer = Timer.periodic(_tick, (_) => _onTick());
  }

  void _stopTimer() {
    _timer?.cancel();
    _timer = null;
  }

  void _onTick() {
    if (!mounted) return;
    if (ref.read(lcdNameSyncProvider).hasPending) _run();
  }

  void _run() {
    // runAll은 예외를 밖으로 내지 않는다.
    unawaited(ref.read(lcdNameSyncProvider).runAll());
  }

  @override
  Widget build(BuildContext context) {
    ref.watch(lcdNameSyncProvider);
    return widget.child;
  }
}
