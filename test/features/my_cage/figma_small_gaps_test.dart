import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vivanaut/core/theme/app_theme.dart';
import 'package:vivanaut/features/home/presentation/widgets/device_sheet_parts.dart';
import 'package:vivanaut/features/my_cage/presentation/widgets/crecam_detail_top_bar.dart';

/// 2026-12-28 전체 대조(docs/design-audits/2026-12-28-full)에서 나온 작은 어긋남.
void main() {
  Future<void> pump(WidgetTester tester, Widget child) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
        theme: AppTheme.light,
        home: Scaffold(
            body: Align(alignment: Alignment.topCenter, child: child))));
  }

  testWidgets('상단바 달력 버튼과 선택 버튼 사이 4 (Figma 1493:9218)', (tester) async {
    await pump(
        tester,
        CrecamDetailTopBar(
            title: '하이라이트',
            onCalendarTap: () {},
            trailing: const SizedBox(key: Key('trailing'), width: 44)));
    expect(
        tester.getRect(find.byKey(CrecamDetailTopBar.calendarButtonKey)).left,
        289);
    expect(tester.getRect(find.byKey(const Key('trailing'))).left, 337);
  });

  testWidgets('선택 버튼이 없으면 달력은 오른쪽 끝 그대로', (tester) async {
    await pump(tester, CrecamDetailTopBar(title: '북마크', onCalendarTap: () {}));
    expect(
        tester.getRect(find.byKey(CrecamDetailTopBar.calendarButtonKey)).right,
        381);
  });

  testWidgets('제어 시트 [일반|예약] 두 칸 168.5, 사이 4 (Figma 1635:6168)',
      (tester) async {
    await pump(
        tester,
        SizedBox(
            width: 345,
            child: DeviceSheetSegment(
                tab: DeviceControlTab.values.first, onChanged: (_) {})));
    final halves = find.descendant(
        of: find.byKey(DeviceSheetKeys.segment),
        matching: find.byType(GestureDetector));
    final a = tester.getRect(halves.first), b = tester.getRect(halves.last);
    expect(a.width, 168.5);
    expect(b.width, 168.5);
    expect(b.left - a.right, 4);
  });
}
