// 둘러보기(데모) 라우트 — 계획서 Task 4, Review Focus 5.
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vivanaut/core/router/app_router.dart';
import 'package:vivanaut/core/router/router_top_path.dart';
import 'package:vivanaut/features/demo/presentation/demo_shell.dart';

import '../../features/demo/support/tap_all.dart';

void main() {
  test('unauthenticated user can open demo', () {
    expect(
        resolveAppRedirect('/demo',
            authenticated: false, updateRequired: false),
        isNull);
  });

  testWidgets('back from demo returns to login', (tester) async {
    final router = buildDemoTestRouter();
    await pumpDemoApp(tester, router);
    router.push('/demo');
    await tester.pumpAndSettle();
    expect(find.byType(DemoShell), findsOneWidget);

    // 안드로이드 뒤로가기 버튼과 같은 경로.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(routerTopPath(router), '/login');
    expect(find.text('login-stub'), findsOneWidget);
    expect(find.byType(DemoShell), findsNothing);
  });

  testWidgets('back from demo while authenticated goes home', (tester) async {
    var authenticated = false;
    final refresh = ValueNotifier<int>(0);
    addTearDown(refresh.dispose);
    final router = buildDemoTestRouter(
        authenticated: () => authenticated, refresh: refresh);
    await pumpDemoApp(tester, router);
    router.push('/demo');
    await tester.pumpAndSettle();

    authenticated = true;
    refresh.value++;
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(routerTopPath(router), '/home');
    expect(find.text('home-stub'), findsOneWidget);
    expect(find.byType(DemoShell), findsNothing, reason: '데모 상태는 남지 않는다');
  });

  testWidgets('signup from modal leaves demo', (tester) async {
    final router = buildDemoTestRouter();
    await pumpDemoApp(tester, router);
    router.push('/demo');
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('home_account'.tr()));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('demo-signup-cta')));
    await tester.pumpAndSettle();

    expect(
        router.routerDelegate.currentConfiguration.matches
            .map((m) => m.matchedLocation)
            .toList(),
        ['/login', '/signup']);
    expect(find.text('signup-stub'), findsOneWidget);
    expect(find.byType(DemoShell), findsNothing);

    // 가입 화면의 '이미 계정이 있으신가요?'(context.pop)와 같은 동작.
    router.pop();
    await tester.pumpAndSettle();
    expect(routerTopPath(router), '/login');
  });
}
