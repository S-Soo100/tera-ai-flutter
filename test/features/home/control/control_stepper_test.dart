import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vivanaut/core/theme/app_theme.dart';
import 'package:vivanaut/features/home/domain/fan_timer_duration.dart';
import 'package:vivanaut/features/home/presentation/widgets/control/control_stepper.dart';

void main() {
  group('cycleChoice', () {
    const m10 = FanTimerDuration.m10;
    const h2 = FanTimerDuration.h2;
    const choices = <FanTimerDuration?>[
      m10,
      FanTimerDuration.m30,
      FanTimerDuration.h1,
      h2,
      null,
    ];

    test('짧은 시간 → 긴 시간 → 계속 순서로 돈다', () {
      expect(cycleChoice(choices, null, 1), m10);
      expect(cycleChoice(choices, null, -1), h2);
      expect(cycleChoice(choices, h2, 1), isNull);
      expect(cycleChoice(choices, m10, -1), isNull);
    });

    test('목록에 없는 값에서는 양 끝부터 시작한다', () {
      expect(cycleChoice([3, 5, 9], 4, 1), 3);
      expect(cycleChoice([3, 5, 9], 4, -1), 9);
    });
  });

  Future<void> pump(WidgetTester tester,
          {VoidCallback? onPrev, VoidCallback? onNext}) =>
      tester.pumpWidget(MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
              body: Center(
                  child: SizedBox(
                      width: 345,
                      child: ControlStepper(
                          label: '실행 시간',
                          value: '2시간',
                          onPrev: onPrev,
                          onNext: onNext))))));

  Color? fill(WidgetTester tester, Key key) =>
      (tester.widget<DecoratedBox>(find.byKey(key)).decoration as BoxDecoration)
          .color;

  testWidgets('Figma 2481:16467 — 줄 345×52, 버튼 32×32 r12, 오른쪽 8',
      (tester) async {
    var prev = 0, next = 0;
    await pump(tester, onPrev: () => prev++, onNext: () => next++);
    final row = tester.getRect(find.byType(ControlStepper));
    expect(row.size, const Size(345, 52));
    final left = tester.getRect(find.byKey(ControlStepper.prevKey));
    final right = tester.getRect(find.byKey(ControlStepper.nextKey));
    expect(left.size, const Size(32, 32));
    expect(right.size, const Size(32, 32));
    expect(row.right - right.right, 8);
    expect(right.right - left.left, greaterThanOrEqualTo(140));
    expect(fill(tester, ControlStepper.prevKey), const Color(0xFF3C3C3C));
    final value = tester.widget<Text>(find.text('2시간'));
    expect(value.style!.fontSize, 18);
    expect(value.style!.fontWeight, FontWeight.w500);
    expect(value.style!.color, const Color(0xFF3C3C3C));

    await tester.tap(find.byKey(ControlStepper.prevKey));
    await tester.tap(find.byKey(ControlStepper.nextKey));
    expect((prev, next), (1, 1));
  });

  testWidgets('null이면 잠김 모양이고 눌리지 않는다', (tester) async {
    await pump(tester);
    expect(fill(tester, ControlStepper.prevKey), const Color(0xFF949090));
    expect(fill(tester, ControlStepper.nextKey), const Color(0xFF949090));
    expect(tester.widget<Text>(find.text('2시간')).style!.color,
        const Color(0xFF949090));
    await tester.tap(find.byKey(ControlStepper.nextKey));
    expect(tester.takeException(), isNull);
  });
}
