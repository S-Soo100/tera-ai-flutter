import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vivanaut/core/theme/android_top_inset.dart';

void main() {
  MediaQueryData data({double top = 24, Size size = const Size(411, 868)}) =>
      MediaQueryData(
        size: size,
        padding: EdgeInsets.only(top: top, bottom: 16),
        viewPadding: EdgeInsets.only(top: top, bottom: 16),
      );

  test('안드로이드 세로 화면은 위쪽만 넓힌다', () {
    final r = withAndroidTopInset(data(), TargetPlatform.android);
    expect(r.padding, const EdgeInsets.only(top: 48, bottom: 16));
    expect(r.viewPadding, const EdgeInsets.only(top: 48, bottom: 16));
  });

  test('더하는 값은 상태바 높이에 따라 16~24', () {
    double extra(double top) =>
        withAndroidTopInset(data(top: top), TargetPlatform.android)
            .padding
            .top -
        top;
    expect(extra(24), 24);
    expect(extra(30), 20);
    expect(extra(48), 16);
  });

  test('아이폰은 그대로다', () {
    final d = data(top: 47);
    expect(withAndroidTopInset(d, TargetPlatform.iOS), same(d));
  });

  test('상태바를 숨긴 전체 화면 영상과 가로 화면은 그대로다', () {
    final hidden = data(top: 0);
    expect(withAndroidTopInset(hidden, TargetPlatform.android), same(hidden));
    final wide = data(size: const Size(868, 411));
    expect(withAndroidTopInset(wide, TargetPlatform.android), same(wide));
  });

  testWidgets('배경은 맨 위까지, 내용만 내려온다', (tester) async {
    await tester.pumpWidget(MediaQuery(
      data: withAndroidTopInset(data(), TargetPlatform.android),
      child: const Directionality(
        textDirection: TextDirection.ltr,
        child: ColoredBox(
          key: Key('bg'),
          color: Color(0xFF192553),
          child: SafeArea(child: SizedBox.expand(key: Key('body'))),
        ),
      ),
    ));
    expect(tester.getTopLeft(find.byKey(const Key('bg'))).dy, 0);
    expect(tester.getTopLeft(find.byKey(const Key('body'))).dy, 48);
  });
}
