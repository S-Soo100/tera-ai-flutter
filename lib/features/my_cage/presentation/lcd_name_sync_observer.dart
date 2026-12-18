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
/// - 주기 확인은 하지 않는다(2026-12-18 사용자 결정 — 앱이 떠 있는 동안
///   꺼진 기기를 30초마다 조회하던 것을 없앴다). 그 밖의 시점은 이름 저장
///   직후(`request`)와 홈에서 보고 있는 기기가 켜진 걸 볼 때(`HomeLcdRow`)다.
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
  AppLifecycleListener? _lifecycle;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onResume: _onResume);
    // 콜드 스타트도 한 번 — resumed 이벤트는 백그라운드 복귀에만 온다.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _run();
    });
  }

  @override
  void dispose() {
    _lifecycle?.dispose();
    super.dispose();
  }

  void _onResume() {
    if (!mounted) return;
    _run();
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
