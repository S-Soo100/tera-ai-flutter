import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:vivanaut/shared/widgets/redesign_tab_header.dart';

// 데모(둘러보기)는 관리·계정 버튼을 실제 라우트(`/devices/add`·`/profile`)로
// 보내면 안 된다 — 콜백을 주면 팝업·push 대신 콜백만 부른다. 콜백이 없으면
// 실제 4탭은 지금 그대로다.

const _manageKey = Key('t-manage');
const _accountKey = Key('t-account');

Future<void> _pump(
  WidgetTester tester, {
  VoidCallback? onManageTap,
  VoidCallback? onAccountTap,
}) async {
  final router = GoRouter(routes: [
    GoRoute(
      path: '/',
      builder: (_, __) => Scaffold(
        body: RedesignTabHeader(
          choices: const [(id: 'a', label: 'A')],
          selectedId: 'a',
          emptyLabel: 'empty',
          onSelected: (_) {},
          managementKey: _manageKey,
          accountKey: _accountKey,
          onManageTap: onManageTap,
          onAccountTap: onAccountTap,
        ),
      ),
    ),
    GoRoute(
      path: '/profile',
      builder: (_, __) =>
          const Scaffold(body: Center(child: Text('profile-screen'))),
    ),
  ]);
  addTearDown(router.dispose);
  await tester.pumpWidget(MaterialApp.router(routerConfig: router));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('manage callback replaces popup', (tester) async {
    var calls = 0;
    await _pump(tester, onManageTap: () => calls++);
    await tester.tap(find.byKey(_manageKey));
    await tester.pumpAndSettle();
    expect(calls, 1);
    expect(find.text('redesign_device_add'), findsNothing);
    expect(find.byType(PopupMenuButton<String>), findsOneWidget,
        reason: '세트 pill의 팝업만 남는다 — 관리 버튼은 팝업이 아니다');
  });

  testWidgets('account callback replaces push', (tester) async {
    var calls = 0;
    await _pump(tester, onAccountTap: () => calls++);
    await tester.tap(find.byKey(_accountKey));
    await tester.pumpAndSettle();
    expect(calls, 1);
    expect(find.text('profile-screen'), findsNothing);
  });

  testWidgets('null callbacks keep popup and push', (tester) async {
    await _pump(tester);
    await tester.tap(find.byKey(_manageKey));
    await tester.pumpAndSettle();
    expect(find.text('redesign_device_add'), findsOneWidget);
    // 메뉴를 닫고 계정 버튼.
    await tester.tapAt(const Offset(5, 500));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(_accountKey));
    await tester.pumpAndSettle();
    expect(find.text('profile-screen'), findsOneWidget);
  });

  testWidgets('manage button keeps 44x44 with callback', (tester) async {
    await _pump(tester, onManageTap: () {});
    expect(tester.getSize(find.byKey(_manageKey)), const Size(44, 44));
  });
}
