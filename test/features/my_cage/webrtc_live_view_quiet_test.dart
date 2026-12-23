// 카드 홈이 쓰는 조용한 라이브 뷰 — 영상이 나올 때만 그리고, 묻지 않는다.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:vivanaut/core/theme/app_theme.dart';
import 'package:vivanaut/features/my_cage/data/camera_exceptions.dart';
import 'package:vivanaut/features/my_cage/domain/live_limit.dart';
import 'package:vivanaut/features/my_cage/presentation/my_cage_providers.dart';
import 'package:vivanaut/features/my_cage/presentation/webrtc_live_controller.dart';
import 'package:vivanaut/features/my_cage/presentation/widgets/webrtc_live_view.dart';
import 'package:vivanaut/shared/providers/screen_wake_lock_provider.dart';

import '../../helpers/fake_live_world.dart';
import '../home/control/schedule_sheet_fixtures.dart' show loadKo;
import '../home/home_card_fixtures.dart';

void main() {
  setUpAll(loadKo);

  Future<(LiveWorld, List<bool>)> pump(WidgetTester tester,
      {Object? refuse, bool quiet = true}) async {
    final live = LiveWorld();
    if (refuse != null) live.refuse['c'] = refuse;
    final wake = <bool>[];
    await tester.pumpWidget(ProviderScope(
        overrides: [
          ...live.overrides,
          camerasProvider
              .overrideWith((ref) => Stream.value([cardCamera('c', day: 1)])),
          screenWakeLockProvider.overrideWithValue(
              ScreenWakeLock(toggle: (on) async => wake.add(on))),
        ],
        child: MaterialApp(
            theme: AppTheme.light,
            home: Scaffold(
                body: WebRtcLiveView(
                    cameraUuid: 'c', cover: true, quiet: quiet)))));
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(minutes: 2));
    });
    return (live, wake);
  }

  Future<void> wait(WidgetTester tester, int seconds) async {
    for (var i = 0; i < seconds * 2; i++) {
      await tester.pump(const Duration(milliseconds: 500));
    }
  }

  testWidgets('첫 프레임 전에는 아무것도 그리지 않고 화면도 붙잡지 않는다', (tester) async {
    final (live, wake) = await pump(tester);
    await tester.pump();
    for (final drawn in [Text, ColoredBox]) {
      expect(
          find.descendant(
              of: find.byType(WebRtcLiveView), matching: find.byType(drawn)),
          findsNothing);
    }
    expect(wake.contains(true), isFalse);
    await wait(tester, 3);
    expect(live.offers, hasLength(1));
    expect(find.byType(RTCVideoView), findsOneWidget);
    expect(wake.last, isTrue);
  });

  testWidgets('다른 기기 시청 중이어도 모달도 안내도 그리지 않는다', (tester) async {
    final (live, wake) = await pump(tester, refuse: const LiveInUseException());
    await wait(tester, 5);
    expect(
        ProviderScope.containerOf(tester.element(find.byType(WebRtcLiveView)))
            .read(webrtcLiveControllerProvider('c'))
            .limit
            ?.kind,
        LiveLimitKind.inUse);
    expect(find.byKey(const Key('viva_modal_confirm')), findsNothing);
    expect(find.byType(Text), findsNothing);
    expect(live.offers, [(camera: 'c', takeover: false)]);
    expect(wake.contains(true), isFalse);
  });

  testWidgets('기본 뷰는 지금처럼 묻는다', (tester) async {
    await pump(tester, refuse: const LiveInUseException(), quiet: false);
    await wait(tester, 2);
    expect(find.byKey(const Key('viva_modal_confirm')), findsOneWidget);
  });
}
