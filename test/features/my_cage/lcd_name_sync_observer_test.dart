import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vivanaut/features/my_cage/presentation/lcd_name_sync_observer.dart';
import 'package:vivanaut/features/my_cage/presentation/lcd_name_sync_providers.dart';

import '../../helpers/fake_lcd_name_sync.dart';

/// `runAll` 호출 수를 세고 대기 여부를 테스트가 정한다.
class _CountingSync extends FakeLcdNameSync {
  int runs = 0;
  bool pending = false;

  @override
  bool get hasPending => pending;

  @override
  Future<void> runAll() async => runs++;
}

Future<_CountingSync> _mount(WidgetTester tester) async {
  final sync = _CountingSync();
  await tester.pumpWidget(ProviderScope(
    overrides: [lcdNameSyncProvider.overrideWith((ref) => sync)],
    child: const Directionality(
      textDirection: TextDirection.ltr,
      child: LcdNameSyncObserver(child: SizedBox()),
    ),
  ));
  // 콜드 스타트 실행은 첫 프레임 뒤다.
  await tester.pump();
  return sync;
}

void _toBackground(WidgetTester tester) {
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
}

void _toForeground(WidgetTester tester) {
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
  tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
}

void main() {
  testWidgets('runs once on start', (tester) async {
    final sync = await _mount(tester);
    expect(sync.runs, 1);

    // 다시 그려도 더 돌지 않는다.
    await tester.pump();
    expect(sync.runs, 1);
  });

  testWidgets('runs on resume', (tester) async {
    final sync = await _mount(tester);
    expect(sync.runs, 1);

    _toBackground(tester);
    await tester.pump();
    expect(sync.runs, 1);

    _toForeground(tester);
    await tester.pump();
    expect(sync.runs, 2);
  });

  testWidgets('does not poll while open, even when pending', (tester) async {
    final sync = await _mount(tester);
    expect(sync.runs, 1);

    // 대기열이 있어도 떠 있는 동안 주기적으로 돌지 않는다(2026-12-18 사용자 결정).
    sync.pending = true;
    await tester.pump(const Duration(minutes: 10));
    expect(sync.runs, 1);

    // 복귀하면 한 번 돈다.
    _toBackground(tester);
    await tester.pump();
    _toForeground(tester);
    await tester.pump();
    expect(sync.runs, 2);
    await tester.pump(const Duration(minutes: 10));
    expect(sync.runs, 2);
  });

  testWidgets('leaves no timer after dispose', (tester) async {
    final sync = await _mount(tester);
    sync.pending = true;

    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 90));
    expect(sync.runs, 1);
    // 남은 Timer가 있으면 테스트 프레임워크가 실패시킨다.
  });
}
