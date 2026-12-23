// 카드 홈의 라이브(quiet 뷰) — 실패하면 저절로 다시 붙지 않고, 보는 뷰가 없으면
// 기다리지 않고 내린다. 기본 뷰의 규칙은 webrtc_live_controller_test가 지킨다.
import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vivanaut/features/my_cage/data/camera_exceptions.dart';
import 'package:vivanaut/features/my_cage/domain/live_limit.dart';
import 'package:vivanaut/features/my_cage/domain/terra_camera.dart';
import 'package:vivanaut/features/my_cage/presentation/my_cage_providers.dart';
import 'package:vivanaut/features/my_cage/presentation/webrtc_live_controller.dart';

import '../../helpers/fake_live_world.dart';
import '../home/home_card_fixtures.dart';

const _cam = 'cam-1';

class _H {
  _H({bool online = true}) {
    container = ProviderContainer(overrides: [
      ...live.overrides,
      camerasProvider.overrideWith((ref) => cameras.stream),
    ]);
    container.listen(camerasProvider, (_, __) {});
    container.listen(webrtcNetworkSignalProvider, (_, __) {});
    setOnline(online);
  }

  final live = LiveWorld();
  final cameras = StreamController<List<TerraCamera>>();
  late final ProviderContainer container;
  final card = Object();
  final full = Object();

  void setOnline(bool online) =>
      cameras.add([cardCamera(_cam, day: 1, online: online)]);

  void start() =>
      container.listen(webrtcLiveControllerProvider(_cam), (_, __) {});
  WebRtcLiveController get c =>
      container.read(webrtcLiveControllerProvider(_cam).notifier);
  WebRtcLiveState get state =>
      container.read(webrtcLiveControllerProvider(_cam));

  Future<void> dispose(WidgetTester tester) async {
    container.dispose();
    unawaited(cameras.close());
    unawaited(live.network.close());
    await tester.pump(const Duration(minutes: 2));
  }
}

Future<void> _wait(WidgetTester tester, int seconds) async {
  for (var i = 0; i < seconds * 2; i++) {
    await tester.pump(const Duration(milliseconds: 500));
  }
}

void main() {
  Future<_H> open(WidgetTester tester,
      {bool online = true, bool quiet = true, Object? refuse}) async {
    final h = _H(online: online);
    if (refuse != null) h.live.refuse[_cam] = refuse;
    await tester.pump();
    h.start();
    h.c.setViewerVisible(h.card, true, quiet: quiet);
    await _wait(tester, 3);
    return h;
  }

  group('오프라인', () {
    testWidgets('조용한 뷰뿐이면 카메라가 켜지거나 망이 바뀌어도 붙지 않는다', (tester) async {
      final h = await open(tester, online: false);
      expect(h.state.phase, WebRtcLivePhase.failed);
      expect(h.live.offers, isEmpty);
      h.setOnline(true);
      h.live.network.add('mobile');
      await _wait(tester, 70);
      expect(h.state.phase, WebRtcLivePhase.failed);
      expect(h.live.offers, isEmpty);
      await h.dispose(tester);
    });

    testWidgets('누르면 한 번 시도한다', (tester) async {
      final h = await open(tester, online: false);
      unawaited(h.c.retry());
      await _wait(tester, 3);
      expect(h.live.offers, hasLength(1));
      expect(h.state.phase, WebRtcLivePhase.streaming);
      await h.dispose(tester);
    });

    testWidgets('확대 라이브처럼 보통 뷰가 함께 보면 다시 스스로 붙는다', (tester) async {
      final h = await open(tester, online: false);
      h.setOnline(true);
      await _wait(tester, 2);
      expect(h.live.offers, isEmpty);
      h.c.setViewerVisible(h.full, true);
      await _wait(tester, 3);
      expect(h.live.offers, hasLength(1));
      await h.dispose(tester);
    });

    testWidgets('보통 뷰면 지금처럼 켜지는 대로 붙는다', (tester) async {
      final h = await open(tester, online: false, quiet: false);
      h.setOnline(true);
      await _wait(tester, 3);
      expect(h.live.offers, hasLength(1));
      await h.dispose(tester);
    });
  });

  testWidgets('집중 복구가 끝나 실패하면 60초 재시도도 하지 않는다', (tester) async {
    final h = await open(tester, refuse: const BackendException(500, 'x'));
    await _wait(tester, 120);
    expect(h.state.phase, WebRtcLivePhase.failed);
    final sent = h.live.offers.length;
    await _wait(tester, 180);
    expect(h.live.offers, hasLength(sent));
    await h.dispose(tester);
  });

  testWidgets('실패한 채 앱을 내렸다 올리면 새로 한 번 붙는다', (tester) async {
    final h = await open(tester, online: false);
    h.setOnline(true);
    await _wait(tester, 1);
    for (final s in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(s);
      await _wait(tester, 1);
    }
    await _wait(tester, 3);
    expect(h.live.offers, hasLength(1));
    await h.dispose(tester);
  });

  group('releaseIfHidden', () {
    testWidgets('보는 뷰가 없으면 유예 없이 내리고, 다시 보면 붙는다', (tester) async {
      final h = await open(tester);
      expect(h.state.phase, WebRtcLivePhase.streaming);
      h.c.removeViewer(h.card);
      await _wait(tester, 1);
      expect(h.live.open, 1, reason: '지금 규칙은 30초를 기다린다');
      h.c.releaseIfHidden();
      expect(h.live.open, 0);
      await tester.pump();
      expect(h.live.closedSessions, ['s1']);
      h.c.setViewerVisible(h.card, true, quiet: true);
      await _wait(tester, 3);
      expect(h.live.offers, hasLength(2));
      expect(h.live.open, 1);
      await h.dispose(tester);
    });

    testWidgets('다른 뷰가 보고 있으면 그대로 둔다', (tester) async {
      final h = await open(tester);
      h.c.setViewerVisible(h.full, true);
      h.c.removeViewer(h.card);
      h.c.releaseIfHidden();
      await _wait(tester, 2);
      expect(h.live.open, 1);
      expect(h.live.offers, hasLength(1));
      await h.dispose(tester);
    });

    testWidgets('제한 중에 내렸다 돌아와도 제한 그대로이고 가져오지 않는다', (tester) async {
      final h = await open(tester, refuse: const LiveInUseException());
      expect(h.state.limit?.kind, LiveLimitKind.inUse);
      h.c.removeViewer(h.card);
      h.c.releaseIfHidden();
      await _wait(tester, 5);
      h.c.setViewerVisible(h.card, true, quiet: true);
      await _wait(tester, 5);
      expect(h.state.limit?.kind, LiveLimitKind.inUse);
      expect(h.live.offers, [(camera: _cam, takeover: false)]);
      await h.dispose(tester);
    });

    testWidgets('가져오기를 누른 뒤 offer 전에 떠나면 돌아와도 가져오지 않는다', (tester) async {
      final h = await open(tester, refuse: const LiveInUseException());
      unawaited(h.c.takeover());
      await tester.pump();
      h.c.removeViewer(h.card);
      h.c.releaseIfHidden();
      await _wait(tester, 1);
      final before = h.live.offers.length;
      h.c.setViewerVisible(h.card, true, quiet: true);
      await _wait(tester, 3);
      expect(h.live.offers.skip(before), everyElement(
          (camera: _cam, takeover: false)));
      await h.dispose(tester);
    });
  });
}
