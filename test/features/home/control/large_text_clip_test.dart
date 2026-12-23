// 글자 2배에서 고정 크기 칸의 글자가 잘리지 않는지 — 넘침 예외 없이 조용히
// 잘리는 자리라 화면 넘침 테스트가 잡지 못한다(2026-12-23 시뮬레이터에서 발견).
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vivanaut/core/theme/app_theme.dart';
import 'package:vivanaut/features/home/presentation/widgets/device_sheet_parts.dart';
import 'package:vivanaut/features/home/presentation/widgets/led_brightness_row.dart';
import 'package:vivanaut/shared/widgets/viva_modal.dart';

import 'schedule_sheet_fixtures.dart';

Future<void> _pump(WidgetTester tester, Widget child, double scale) =>
    tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        // 확인 창에도 걸리게 앱 전체에 준다.
        builder: (context, app) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(scale)),
            child: app!),
        home:
            Scaffold(body: Center(child: SizedBox(width: 345, child: child)))));

/// 글자가 받은 칸보다 크거나 줄이 바뀌면 잘린 것이다.
void _expectWhole(WidgetTester tester, String text) {
  final p = tester.renderObject<RenderParagraph>(
      find.descendant(of: find.text(text), matching: find.byType(RichText)));
  expect(p.getMaxIntrinsicWidth(double.infinity),
      lessThanOrEqualTo(p.size.width + 0.5),
      reason: '$text 폭');
  expect(p.getMinIntrinsicHeight(p.size.width),
      lessThanOrEqualTo(p.size.height + 0.5),
      reason: '$text 높이');
}

void main() {
  setUpAll(loadKo);

  testWidgets('[일반]·[예약] 탭', (tester) async {
    await _pump(
        tester,
        DeviceSheetSegment(tab: DeviceControlTab.immediate, onChanged: (_) {}),
        2);
    _expectWhole(tester, '일반');
    _expectWhole(tester, '예약');
  });

  testWidgets('시트 아래 버튼', (tester) async {
    await _pump(
        tester,
        DeviceSheetCta(label: '예약 저장', color: Colors.green, onPressed: () {}),
        2);
    _expectWhole(tester, '예약 저장');
  });

  testWidgets('밝기 % — 글자와 화면 읽기 값이 같다', (tester) async {
    final handle = tester.ensureSemantics();
    await _pump(tester, LedBrightnessRow(value: 100, onChanged: (_) {}), 2);
    _expectWhole(tester, 'unit_percent_fmt'.tr(args: ['100']));
    await _pump(tester, LedBrightnessRow(value: 50, onChanged: (_) {}), 1);
    expect(tester.getSemantics(find.byType(Slider)),
        containsSemantics(value: '50%'));
    handle.dispose();
  });

  testWidgets('확인 창 버튼', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(390, 844);
    addTearDown(tester.view.reset);
    await _pump(
        tester,
        Builder(
            builder: (context) => TextButton(
                onPressed: () => showVivaModal(context,
                    message: '제목', cancelLabel: '취소', confirmLabel: '일괄 제어 실행'),
                child: const Text('열기'))),
        2);
    await tester.tap(find.text('열기'));
    await tester.pumpAndSettle();
    _expectWhole(tester, '일괄 제어 실행');
  });
}
