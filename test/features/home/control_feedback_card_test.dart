import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vivanaut/core/theme/app_theme.dart';
import 'package:vivanaut/features/home/presentation/widgets/control_feedback.dart';

void main() {
  testWidgets('아랫줄이 있으면 분무 대기 카드 — Figma 1106:6910', (tester) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var undone = 0;
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light,
      home: Builder(
        builder: (context) => TextButton(
            onPressed: () => ControlFeedback.of(context).show('대기 문구',
                detail: '2초', actionLabel: '취소', onAction: () => undone++),
            child: const Text('open')),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pump();

    final card = tester.getRect(find.byKey(const Key('control_feedback_bar')));
    expect(card.width, 369);
    expect(card.height, closeTo(72, 1));
    TextStyle style(String t) => tester.widget<Text>(find.text(t)).style!;
    expect((style('대기 문구').fontSize, style('대기 문구').fontWeight),
        (16.0, FontWeight.w600));
    expect((style('2초').fontSize, style('2초').fontWeight),
        (14.0, FontWeight.w500));
    final action = tester
        .widget<RichText>(find.descendant(
            of: find.text('취소'), matching: find.byType(RichText)))
        .text
        .style!;
    expect((action.fontSize, action.fontWeight), (18.0, FontWeight.w600));
    // 글자는 왼쪽 24 + 원 36 + 12, 동작 글자는 오른쪽 24.
    expect(tester.getRect(find.text('대기 문구')).left - card.left, 72);
    expect(card.right - tester.getRect(find.text('취소')).right, 24);

    await tester.tap(find.text('취소'));
    await tester.pump();
    expect(undone, 1);
    expect(find.byKey(const Key('control_feedback_bar')), findsNothing);
  });

  testWidgets('글자를 두 배로 키워도 넘치지 않는다', (tester) async {
    tester.view.physicalSize = const Size(360, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
      theme: AppTheme.light,
      builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: const TextScaler.linear(2)),
          child: child!),
      home: Builder(
        builder: (context) => TextButton(
            onPressed: () => ControlFeedback.of(context).show('잠시 후 분무가 실행됩니다',
                detail: '2초', actionLabel: '실행 취소', onAction: () {}),
            child: const Text('open')),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pump();
    expect(tester.takeException(), isNull);
    await tester.pump(const Duration(seconds: 5));
  });
}
