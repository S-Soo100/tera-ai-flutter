// 둘러보기(데모) 실행 격리 헬퍼 — 계획서
// docs/superpowers/plans/2026-12-17-demo-browse.md Task 4 "실행 테스트 절차".
// Task 5~8이 같은 헬퍼로 "보이는 누를 곳을 모두 눌러도 서버 시도 0"을 확인한다.
//
// 1. HttpOverrides.global에 모든 HTTP 시도를 세고 throw하는 클라이언트를 넣는다.
//    Supabase는 초기화하지 않는다.
// 2. 탭마다 보이는 탭 요소(InkWell·GestureDetector·ButtonStyleButton, 독 제외)를
//    매번 다시 찾아 i번째를 ensureVisible → tap → pumpAndSettle 한다.
// 3. 모달·팝업이 열렸으면 닫고, /demo 하위 화면이 열렸으면 pop해 탭으로
//    돌아온다. 가입 모달의 [회원가입]은 누르지 않는다(닫기만 한다).
// 4. 끝나면 시도 횟수 0, 위치가 줄곧 /demo로 시작했는지 확인한다.
//
// [pumpDemoApp]은 실제 assets/l10n/ko.json 번역으로 그린다(계획서 Task 5b) —
// 키 글자 대신 실제 한국어 문구의 폭으로 넘침을 본다. 번역은 한 번 불러오면
// 그 테스트 파일(isolate) 안에서 계속 남으니, 문구 단언은 `'키'.tr()`로 쓴다.
import 'dart:io';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:vivanaut/core/router/app_router.dart';
import 'package:vivanaut/core/router/router_top_path.dart';
import 'package:vivanaut/core/router/tab_branches.dart';
import 'package:vivanaut/core/theme/app_theme.dart';
import 'package:vivanaut/features/demo/presentation/demo_shell.dart';
import 'package:vivanaut/features/home/presentation/widgets/control_feedback.dart';
import 'package:vivanaut/shared/widgets/glass_dock.dart';

import '../../notification/notification_test_host.dart';

/// HTTP 시도 기록. [attempts]가 0이어야 한다.
class NetworkAttemptLog {
  final List<String> attempts = [];
}

/// 모든 HTTP 시도를 [log]에 적고 막는 오버라이드.
class _CountingHttpOverrides extends HttpOverrides {
  _CountingHttpOverrides(this.log);
  final NetworkAttemptLog log;

  @override
  HttpClient createHttpClient(SecurityContext? context) {
    log.attempts.add('createHttpClient');
    return _BlockingHttpClient(log);
  }
}

/// 어떤 메서드든 부르면 기록하고 실패시킨다 — 요청을 열 수 없다.
class _BlockingHttpClient implements HttpClient {
  _BlockingHttpClient(this.log);
  final NetworkAttemptLog log;

  @override
  Object? noSuchMethod(Invocation invocation) {
    log.attempts.add('HttpClient.${invocation.memberName}');
    throw const SocketException('demo test: network blocked');
  }
}

/// [HttpOverrides.global]을 시도 기록기로 바꾸고, 테스트가 끝나면 되돌린다.
NetworkAttemptLog installNetworkAttemptLog() {
  final previous = HttpOverrides.current;
  final log = NetworkAttemptLog();
  HttpOverrides.global = _CountingHttpOverrides(log);
  addTearDown(() => HttpOverrides.global = previous);
  return log;
}

/// 데모 테스트용 라우터 — 실제 redirect 규칙([resolveAppRedirect])과 실제
/// 데모 라우트([buildDemoRoute])를 쓰고, 나머지 화면은 글자만 그린다.
GoRouter buildDemoTestRouter({
  bool Function()? authenticated,
  Listenable? refresh,
  String initialLocation = '/login',
}) {
  Widget stub(String name) => Scaffold(body: Center(child: Text(name)));
  return GoRouter(
    initialLocation: initialLocation,
    refreshListenable: refresh,
    redirect: (context, state) => resolveAppRedirect(state.uri.path,
        authenticated: authenticated?.call() ?? false, updateRequired: false),
    routes: [
      GoRoute(path: '/login', builder: (_, __) => stub('login-stub')),
      GoRoute(path: '/signup', builder: (_, __) => stub('signup-stub')),
      GoRoute(path: '/home', builder: (_, __) => stub('home-stub')),
      buildDemoRoute(),
    ],
  );
}

/// 이 isolate에서 번역 초기화를 마쳤는지.
bool _localizationReady = false;

/// [router]로 앱을 띄운다. 데모 상태는 실제 앱처럼 루트 ProviderScope에 산다.
/// 문구는 실제 ko.json 번역이다([localizedNotificationHost]와 같은 조립).
Future<void> pumpDemoApp(WidgetTester tester, GoRouter router,
    {Size size = const Size(393, 852),
    List<Override> overrides = const []}) async {
  if (!_localizationReady) {
    await tester.runAsync(initializeNotificationLocalization);
    _localizationReady = true;
  }
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  addTearDown(router.dispose);
  await tester.pumpWidget(ProviderScope(
    overrides: overrides,
    child: localizedNotificationHost((context) => MaterialApp.router(
          theme: AppTheme.light,
          locale: context.locale,
          supportedLocales: context.supportedLocales,
          localizationsDelegates: context.localizationDelegates,
          routerConfig: router,
        )),
  ));
  await tester.pumpAndSettle();
  // 번역이 안 실리면 `'키'.tr()` 단언이 키끼리 비교돼 공허하게 통과한다.
  expect('tab_home'.tr(), isNot('tab_home'), reason: 'ko.json 번역이 실려야 한다');
}

/// 독의 [index]번째 탭을 누른다.
///
/// 홈 제어 안내([ControlFeedback])는 독 바로 위에 몇 초 떠 있어 독 라벨을
/// 가린다 — 먼저 걷어야 누름이 독에 닿는다(안 걷으면 누름이 안내에 먹혀
/// 탭이 안 바뀐 채 다음 탭 검사가 앞 탭을 다시 누른다).
Future<void> tapDemoDock(WidgetTester tester, int index) async {
  ControlFeedback.hideCurrent();
  await tester.pumpAndSettle();
  await tester.tap(find.descendant(
      of: find.byType(GlassDock),
      matching: find.text(kHomeTabLabelKeys[index].tr())));
  await tester.pumpAndSettle();
}

/// 독 밖의, 보이는(onstage) 누를 수 있는 요소.
Finder _tappables() => find.byWidgetPredicate(
    (w) => w is InkWell || w is GestureDetector || w is ButtonStyleButton);

bool _insideDock(Element e) {
  var inside = false;
  e.visitAncestorElements((a) {
    if (a.widget is GlassDock) {
      inside = true;
      return false;
    }
    return true;
  });
  return inside;
}

List<Element> _currentTargets() => _tappables()
    .evaluate()
    .where((e) => !_insideDock(e))
    .toList(growable: false);

/// 열린 모달·팝업(페이지 없는 route)과 /demo 하위 화면을 닫아 탭으로 돌아온다.
Future<void> _recover(
    WidgetTester tester, GoRouter router, List<String> visited) async {
  for (var guard = 0; guard < 10; guard++) {
    final top = routerTopPath(router);
    visited.add(top);
    final navigator =
        tester.state<NavigatorState>(find.byType(Navigator).first);
    // 페이지 없는 route(다이얼로그·팝업 메뉴·시트)가 위에 있으면 닫는다.
    Route<Object?>? topRoute;
    navigator.popUntil((route) {
      topRoute = route;
      return true; // 맨 위만 본다 — 실제로 pop하지 않는다.
    });
    if (topRoute != null && topRoute!.settings is! Page) {
      navigator.pop();
      await tester.pumpAndSettle();
      continue;
    }
    if (top != '/demo' && top.startsWith('/demo/')) {
      router.pop();
      await tester.pumpAndSettle();
      continue;
    }
    return;
  }
  fail('데모 화면으로 돌아오지 못했다: ${routerTopPath(router)}');
}

/// [tapEverythingInDemo] 결과.
class DemoTapReport {
  DemoTapReport(this.visited, this.taps);

  /// 누를 때마다 본 맨 위 경로(모두 `/demo`로 시작해야 한다).
  final List<String> visited;

  /// 실제로 누른 횟수 — 0이면 아무것도 안 누르고 통과한 것이다.
  final int taps;
}

/// 데모의 각 탭에서 보이는 누를 곳을 모두 누른다.
///
/// [midway]는 두 번째 탭을 마친 뒤 한 번 부른다(예: 앱 백그라운드 → 복귀).
Future<DemoTapReport> tapEverythingInDemo(WidgetTester tester, GoRouter router,
    {Future<void> Function()? midway}) async {
  final visited = <String>[routerTopPath(router)];
  var taps = 0;
  for (var tab = 0; tab < kHomeTabPaths.length; tab++) {
    await tapDemoDock(tester, tab);
    expect(find.byType(DemoShell), findsOneWidget);
    expect(tester.widget<GlassDock>(find.byType(GlassDock)).currentIndex, tab,
        reason: '독 누름이 탭을 바꿔야 그 탭을 검사한다');
    for (var i = 0;; i++) {
      final targets = _currentTargets();
      if (i >= targets.length) break;
      final target = find.byElementPredicate((e) => identical(e, targets[i]));
      await tester.ensureVisible(target);
      await tester.pumpAndSettle();
      // 스크롤로 다시 그려졌으면 같은 순번을 새로 찾는다.
      final fresh = _currentTargets();
      if (i >= fresh.length) break;
      await tester.tap(find.byElementPredicate((e) => identical(e, fresh[i])),
          warnIfMissed: false);
      taps++;
      await tester.pumpAndSettle();
      await _recover(tester, router, visited);
      // 데모 안 누름이 탭을 바꾸면 안 된다 — 바뀌었으면 원래 탭으로.
      if (find.byType(DemoShell).evaluate().isNotEmpty) {
        final dock = tester.widget<GlassDock>(find.byType(GlassDock));
        if (dock.currentIndex != tab) await tapDemoDock(tester, tab);
      }
    }
    if (tab == 1 && midway != null) await midway();
  }
  return DemoTapReport(visited, taps);
}

/// 앱이 백그라운드로 갔다가 돌아온다(Review Focus 1).
Future<void> pauseAndResume(WidgetTester tester) async {
  for (final s in const [
    AppLifecycleState.inactive,
    AppLifecycleState.hidden,
    AppLifecycleState.paused,
    AppLifecycleState.hidden,
    AppLifecycleState.inactive,
    AppLifecycleState.resumed,
  ]) {
    tester.binding.handleAppLifecycleStateChanged(s);
    await tester.pump();
  }
  await tester.pumpAndSettle();
}
