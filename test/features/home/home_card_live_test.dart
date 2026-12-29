// 카드 홈의 라이브 — 가운데 카드 하나만 켜지고, 겹치지 않고, 저절로 가져오지 않는다.
// 진짜 라이브 컨트롤러가 가짜 시그널링에 보낸 offer와 동시에 열린 연결을 센다.
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vivanaut/features/home/domain/schedule_device.dart';
import 'package:vivanaut/features/home/presentation/widgets/bulk_dock_sheet.dart';
import 'package:vivanaut/features/home/presentation/widgets/control/control_sheet.dart';
import 'package:vivanaut/features/home/presentation/home_set_providers.dart';
import 'package:vivanaut/features/home/presentation/home_screen.dart';
import 'package:vivanaut/features/home/presentation/widgets/home_card_view.dart';
import 'package:vivanaut/features/home/presentation/widgets/home_filter_chips.dart';
import 'package:vivanaut/features/my_cage/data/camera_exceptions.dart';
import 'package:vivanaut/features/my_cage/domain/live_limit.dart';
import 'package:vivanaut/features/my_cage/domain/motion_clip.dart';
import 'package:vivanaut/features/my_cage/presentation/my_cage_providers.dart';
import 'package:vivanaut/features/my_cage/presentation/widgets/motion_clip_thumb.dart';
import 'package:vivanaut/features/my_cage/presentation/widgets/webrtc_live_view.dart';

import 'camera_tab_fixtures.dart';
import 'card_home_fixtures.dart';
import 'control/schedule_sheet_fixtures.dart';
import 'home_card_fixtures.dart';

const _watching = '다른 기기에서 시청 중';
const _once = (camera: 'cam-a', takeover: false);

Finder _video(String id) => find.byKey(HomeCardView.videoKey(id));
Finder _box(String id) => find.byKey(HomeCardView.boxKey(id));
Finder _expand(String id) => find.byKey(HomeCardView.expandKey(id));
/// 안내 글에는 줄바꿈을 막는 글자가 끼어 있다.
Finder _says(String t) => find.byWidgetPredicate((w) =>
    w is Text && (w.data ?? '').replaceAll('\u2060', '').contains(t));
final _watchingText = _says(_watching);
final _takeover = find.widgetWithText(OutlinedButton, '여기서 시청하기');
final _blurred =
    find.byWidgetPredicate((w) => w is ImageFiltered && w.enabled);
final _modal = find.byKey(const Key('viva_modal_confirm'));

/// 지금 라이브 뷰가 붙은 카메라들.
List<String> _views(WidgetTester tester) => [
      for (final v
          in tester.widgetList<WebRtcLiveView>(find.byType(WebRtcLiveView)))
        v.cameraUuid
    ];

/// A(카메라) B C(카메라) D E, 그 뒤 크레캠.
CardHome _world() {
  final h = CardHome()
    ..paired['a'] = cardCamera('cam-a', day: 1)
    ..paired['c'] = cardCamera('cam-c', day: 2)
    ..alone.add(cardCamera('cam', day: 3, name: '거실'));
  for (final id in ['cam-a', 'cam-c', 'cam']) {
    h.photos[id] = MotionClip(
        id: 'clip-$id',
        cameraId: id,
        startedAt: DateTime(2026, 12, 23),
        durationSec: 10);
  }
  return h;
}

Future<void> _tap(WidgetTester tester, Finder f, {int wait = 600}) async {
  await tester.tap(f);
  await waitFor(tester, wait);
}

/// [id] 카드의 영상이 가운데 오도록 밀고 손을 뗀다.
Future<void> _scrollTo(WidgetTester tester, String id) =>
    slide(tester, 330 - tester.getCenter(_video(id)).dy);

Future<void> _lifecycle(
    WidgetTester tester, List<AppLifecycleState> states) async {
  for (final s in states) {
    tester.binding.handleAppLifecycleStateChanged(s);
    await tester.pump();
  }
}

const _toBack = [
  AppLifecycleState.inactive,
  AppLifecycleState.hidden,
  AppLifecycleState.paused
];
const _toFront = [
  AppLifecycleState.hidden,
  AppLifecycleState.inactive,
  AppLifecycleState.resumed
];

void main() {
  setUpAll(() async {
    dotenv.testLoad(
        fileInput: 'BACKEND_URL=http://localhost:1\n'
            'TERRA_SERVER_URL=http://localhost:1');
    await loadKo();
  });

  /// 열고 A가 나오는 상태까지.
  Future<CardHome> watching(WidgetTester tester, [CardHome? world]) async {
    final h = world ?? _world();
    await pumpCardHome(tester, h);
    await waitFor(tester, 4000);
    return h;
  }

  void onlyOne(CardHome h) => expect(h.live.maxOpen, lessThanOrEqualTo(1),
      reason: '연결이 겹쳤다: ${h.live.offered}');

  group('어느 카드인가', () {
    scheduleTest('열고 1초가 지나야 가운데 카드 하나만 붙는다', (tester) async {
      final h = _world();
      await pumpCardHome(tester, h); // 0.5초
      await waitFor(tester, 400);
      expect(find.byType(WebRtcLiveView), findsNothing);
      expect(h.live.peers, isEmpty);
      await waitFor(tester, 3000);
      expect(_views(tester), ['cam-a']);
      expect(h.live.offers, [_once]);
      expect(h.live.openCameras, ['cam-a']);
    });

    scheduleTest('B에서 멈추면 1초 뒤 앞의 것을 내리고 바꾼다', (tester) async {
      final h = await watching(tester);
      await _scrollTo(tester, 'c');
      await waitFor(tester, 800);
      expect(h.live.offers, hasLength(1));
      expect(h.live.openCameras, ['cam-a']);
      await waitFor(tester, 3000);
      expect(_views(tester), ['cam-c']);
      expect(h.live.offered, ['cam-a', 'cam-c']);
      expect(h.live.openCameras, ['cam-c']);
      expect(h.live.closedSessions, ['s1']);
      onlyOne(h);
    });

    scheduleTest('1초 안에 지나친 카드와 손을 대고 있는 동안은 붙지 않는다', (tester) async {
      final h = await watching(tester);
      await _scrollTo(tester, 'c');
      await waitFor(tester, 500);
      final g = await tester.startGesture(const Offset(196, 400));
      await g.moveBy(const Offset(0, -20));
      await tester.pump(const Duration(milliseconds: 50));
      await g.moveBy(const Offset(0, -20));
      await waitFor(tester, 4000);
      expect(h.live.offers, hasLength(1));
      await g.moveBy(const Offset(0, -1),
          timeStamp: const Duration(seconds: 4));
      await g.up(timeStamp: const Duration(seconds: 4));
      await tester.pump();
      await _scrollTo(tester, 'cam');
      await waitFor(tester, 4000);
      expect(h.live.offered, ['cam-a', 'cam']);
      onlyOne(h);
    });

    scheduleTest('같은 카드에 머물면 다시 붙지 않는다', (tester) async {
      final h = await watching(tester);
      await slide(tester, -30);
      await waitFor(tester, 4000);
      expect(h.live.offers, hasLength(1));
      expect(_views(tester), ['cam-a']);
    });

    scheduleTest('필터가 바뀌면 다시 정한다', (tester) async {
      final h = await watching(tester);
      await tester.ensureVisible(find.byKey(HomeFilterChips.chipKey('cam')));
      await waitFor(tester, 300);
      await _tap(tester, find.byKey(HomeFilterChips.chipKey('cam')), wait: 200);
      expect(find.byType(WebRtcLiveView), findsNothing);
      expect(h.live.open, 0, reason: '사라진 카드의 연결은 바로 내린다');
      await waitFor(tester, 4000);
      expect(h.live.offered, ['cam-a', 'cam']);
      onlyOne(h);
    });

    scheduleTest('시트를 접어 가운데가 달라지면 다시 정한다', (tester) async {
      final h = _world()..order.values['u'] = ['cam', 'a', 'b', 'c', 'd', 'e'];
      await pumpCardHome(tester, h);
      await slide(tester, -30);
      await waitFor(tester, 4000);
      expect(h.live.offered, ['cam']);
      await _tap(tester, find.byKey(BulkDockSheet.toggleKey));
      await waitFor(tester, 4000);
      expect(h.live.offered, ['cam', 'cam-a']);
      expect(h.live.openCameras, ['cam-a']);
      onlyOne(h);
    });

    scheduleTest('카메라가 없는 사육장만 있으면 아무것도 붙지 않는다', (tester) async {
      final h = await watching(tester, CardHome());
      expect(h.live.offers, isEmpty);
      expect(h.photoReads, isEmpty);
    });
  });

  group('사진', () {
    scheduleTest('보이는 카드만 한 번 읽고, 첫 프레임 뒤에도 밑에 남는다', (tester) async {
      final h = _world();
      await pumpCardHome(tester, h);
      expect(h.photoReads, ['cam-a']);
      expect(
          tester
              .widget<MotionClipThumb>(find.descendant(
                  of: _video('a'), matching: find.byType(MotionClipThumb)))
              .clipId,
          'clip-cam-a');
      await waitFor(tester, 4000);
      expect(find.descendant(
              of: _video('a'), matching: find.byType(MotionClipThumb)),
          findsOneWidget);
      await _scrollTo(tester, 'c');
      await waitFor(tester, 500);
      expect(h.photoReads, ['cam-a', 'cam-c']);
    });
  });

  group('떠나고 돌아오기', () {
    scheduleTest('순서 화면에 가면 내리고, 돌아와 1초 뒤 다시 붙는다', (tester) async {
      final h = await watching(tester);
      await _tap(tester, find.byKey(HomeFilterChips.allKey), wait: 1000);
      expect(h.path, '/home/order');
      expect(h.live.open, 0);
      await waitFor(tester, 5000);
      expect(h.live.offers, hasLength(1));
      await tester.binding.handlePopRoute();
      await waitFor(tester, 600);
      expect(h.live.offers, hasLength(1));
      await waitFor(tester, 4000);
      expect(h.live.offers, [_once, _once]);
      expect(h.live.openCameras, ['cam-a']);
    });

    scheduleTest('같은 카메라의 기존 홈·확대 라이브는 연결을 이어받는다', (tester) async {
      final h = await watching(tester);
      await _tap(tester, _box('a'), wait: 2000);
      expect(h.path, '/home/cage');
      expect(h.live.openCameras, ['cam-a']);
      await tester.binding.handlePopRoute();
      await waitFor(tester, 3000);
      expect(_views(tester), ['cam-a']);
      await _tap(tester, _expand('a'), wait: 2000);
      expect(h.path, '/crecam/cameras/cam-a/live');
      await waitFor(tester, 40000);
      expect(h.live.openCameras, ['cam-a']);
      await tester.binding.handlePopRoute();
      await waitFor(tester, 3000);
      expect(h.live.offers, [_once]);
      expect(_views(tester), ['cam-a']);
    });

    scheduleTest('크레캠 카드를 누르면 카메라 탭이 그 카메라의 연결을 이어받는다', (tester) async {
      final h = _world();
      await pumpCardHome(tester, h, extra: cameraTabOverrides);
      await waitFor(tester, 4000);
      // 카메라 탭에서 다른 카메라를 보던 뒤다.
      h.container.read(selectedCrecamCameraProvider.notifier).state = 'cam-a';
      await _scrollTo(tester, 'cam');
      await waitFor(tester, 4000);
      expect(h.live.openCameras, ['cam']);
      await _tap(tester, _box('cam'), wait: 3000);
      expect(h.path, '/crecam');
      await waitFor(tester, 40000);
      expect(_views(tester), ['cam']);
      expect(h.live.openCameras, ['cam']);
      expect(h.live.offered.where((id) => id == 'cam'), hasLength(1));
      onlyOne(h);
    });

    scheduleTest('다른 카메라의 화면으로 가면 앞의 것을 먼저 내린다', (tester) async {
      final h = await watching(tester);
      await slide(tester, -480);
      await _tap(tester, _expand('c'), wait: 3000);
      expect(h.path, '/crecam/cameras/cam-c/live');
      expect(h.live.offered, ['cam-a', 'cam-c']);
      expect(h.live.openCameras, ['cam-c']);
      onlyOne(h);
      await tester.binding.handlePopRoute();
      await waitFor(tester, 1000);
    });

    scheduleTest('다른 사육장의 기존 홈으로 가도 보던 카메라가 다시 켜지지 않는다', (tester) async {
      final h = await watching(tester);
      await slide(tester, -480);
      await _tap(tester, _box('c'), wait: 3000);
      expect(h.path, '/home/cage');
      expect(h.live.offered, ['cam-a', 'cam-c']);
      expect(h.live.openCameras, ['cam-c']);
      onlyOne(h);
      // 이번엔 C를 보다가 A로.
      await tester.binding.handlePopRoute();
      await waitFor(tester, 3000);
      await slide(tester, 480);
      await tester.pump(const Duration(milliseconds: 100));
      await _tap(tester, _box('a'), wait: 3000);
      expect(h.live.offered, ['cam-a', 'cam-c', 'cam-a']);
      expect(h.live.openCameras, ['cam-a']);
      onlyOne(h);
    });

    scheduleTest('기존 홈에서 다른 사육장을 보다 돌아오면 그 카메라를 내리고 켠다', (tester) async {
      final h = await watching(tester);
      await _tap(tester, _box('a'), wait: 1000);
      h.container.read(selectedHomeDeviceIdProvider.notifier).state = 'c';
      await waitFor(tester, 3000);
      expect(h.live.openCameras, contains('cam-c'));
      await tester.binding.handlePopRoute();
      await waitFor(tester, 3000);
      expect(h.path, '/home');
      expect(h.live.openCameras, ['cam-a']);
    });

    scheduleTest('보던 사육장이 빠져 1대가 되면 앞 카메라를 내리고 남은 것만 켠다',
        (tester) async {
      final h = await watching(tester);
      h.w.bulk.ids.removeWhere((id) => id != 'c');
      h.container.invalidate(homeDeviceSetsProvider);
      await waitFor(tester, 3000);
      expect(find.byType(CageHomeView), findsOneWidget);
      expect(h.live.openCameras, ['cam-c']);
      onlyOne(h);
    });

    for (final (id, offered) in [
      ('c', ['cam-a', 'cam-c']),
      ('a', ['cam-a']),
    ]) {
      scheduleTest('알림이 $id 사육장을 열어도 두 개가 겹치지 않는다', (tester) async {
        final h = await watching(tester);
        // 알림을 누르면 화면을 거치지 않고 이렇게 옮긴다(LocalTapRouter).
        h.container.read(selectedHomeDeviceIdProvider.notifier).state = id;
        h.router.go('/home/cage');
        await waitFor(tester, 3000);
        expect(h.path, '/home/cage');
        expect(h.live.offered, offered);
        expect(h.live.openCameras, [offered.last]);
        onlyOne(h);
      });
    }

    scheduleTest('카메라 없는 사육장의 기존 홈으로 가면 내린다', (tester) async {
      final h = await watching(tester);
      await slide(tester, -250);
      await _tap(tester, _box('b'), wait: 1000);
      expect(h.path, '/home/cage');
      expect(h.live.open, 0);
      await waitFor(tester, 5000);
      expect(h.live.offers, hasLength(1));
    });

    scheduleTest('앱을 내리면 멈추고, 돌아오면 다시 붙는다', (tester) async {
      final h = _world();
      await pumpCardHome(tester, h);
      await _lifecycle(tester, _toBack);
      await waitFor(tester, 5000);
      expect(h.live.peers, isEmpty, reason: '내린 뒤에 새로 붙지 않는다');
      await _lifecycle(tester, _toFront);
      await waitFor(tester, 4000);
      expect(h.live.offers, [_once]);
      await _lifecycle(tester, _toBack);
      await waitFor(tester, 1000);
      expect(h.live.open, 0);
      await waitFor(tester, 5000);
      expect(h.live.offers, hasLength(1));
      await _lifecycle(tester, _toFront);
      await waitFor(tester, 4000);
      expect(h.live.offers, [_once, _once]);
      expect(h.live.openCameras, ['cam-a']);
      onlyOne(h);
    });

    scheduleTest('제어 시트가 떠 있는 동안은 그대로 이어진다', (tester) async {
      final h = await watching(tester);
      await _tap(tester,
          find.byKey(HomeCardView.iconKey('a', ScheduleDevice.fan)));
      expect(find.byType(ControlSheet), findsOneWidget);
      await waitFor(tester, 40000);
      expect(h.live.offers, [_once]);
      expect(h.live.openCameras, ['cam-a']);
    });
  });

  group('다른 기기 시청 중', () {
    Future<CardHome> limited(WidgetTester tester,
        {Object refuse = const LiveInUseException(), bool photo = true}) {
      final h = _world()..live.refuse['cam-a'] = refuse;
      if (!photo) h.photos.clear();
      return watching(tester, h);
    }

    scheduleTest('흐린 사진과 버튼만 있고, 묻지도 가져오지도 않는다', (tester) async {
      final h = await limited(tester);
      expect(_watchingText, findsOneWidget);
      expect(find.text('여기서 시청하기'), findsOneWidget);
      expect(
          find.ancestor(
              of: find.descendant(
                  of: _video('a'), matching: find.byType(MotionClipThumb)),
              matching: _blurred),
          findsOneWidget);
      expect(_modal, findsNothing);
      await tester.tapAt(tester.getTopLeft(_video('a')) + const Offset(40, 40));
      await waitFor(tester, 600);
      expect(h.path, '/home');
      h.live.network.add('mobile');
      h.publishCameras();
      await waitFor(tester, 90000);
      expect(h.live.offers, [_once]);
      expect(_modal, findsNothing);
    });

    scheduleTest('흐린 사진이 이름 자리로 번지지 않는다', (tester) async {
      const root = Key('root');
      final h = _world()..live.refuse['cam-a'] = const LiveInUseException();
      await pumpCardHome(tester, h,
          wrap: (app) => RepaintBoundary(key: root, child: app));
      await waitFor(tester, 2500);
      expect(_blurred, findsOneWidget);
      final video = tester.getRect(_video('a'));
      final boundary = tester
          .renderObject<RenderRepaintBoundary>(find.byKey(root));
      final color = await tester.runAsync(() async {
        final image = await boundary.toImage();
        final bytes = (await image.toByteData())!;
        // 영상 바로 아래, 글자가 없는 자리.
        final at = Offset(video.center.dx, video.bottom + 4);
        final i = (at.dy.floor() * image.width + at.dx.floor()) * 4;
        image.dispose();
        return bytes.getUint32(i);
      });
      expect(color, 0xFFFFFFFF);
    });

    scheduleTest('버튼은 묻지 않고 한 번 가져온다', (tester) async {
      final h = await limited(tester);
      await _tap(tester, _takeover, wait: 100);
      expect(_modal, findsNothing);
      await waitFor(tester, 4000);
      expect(h.live.offers, [_once, (camera: 'cam-a', takeover: true)]);
      expect(_watchingText, findsNothing);
      expect(h.live.openCameras, ['cam-a']);
      onlyOne(h);
    });

    scheduleTest('보다가 가져가져도 같은 화면이고 다시 뺏지 않는다', (tester) async {
      final h = await watching(tester);
      h.live.row(
          'cam-a',
          const CameraLiveSession(
              sessionId: 'other', viewerId: 'phone-2', endReason: 'taken_over'));
      await waitFor(tester, 60000);
      expect(_watchingText, findsOneWidget);
      expect(_takeover, findsOneWidget);
      expect(h.live.offers, [_once]);
      expect(h.live.open, 0);
      expect(_modal, findsNothing);
    });

    scheduleTest('사진이 없으면 빈 영상 면 위에 같은 안내다', (tester) async {
      await limited(tester, photo: false);
      expect(_watchingText, findsOneWidget);
      expect(_blurred, findsNothing);
    });

    scheduleTest('벗어났다 돌아와도, 앱을 내렸다 올려도 가져오지 않는다', (tester) async {
      final h = await limited(tester);
      await _scrollTo(tester, 'c');
      await waitFor(tester, 5000);
      await _scrollTo(tester, 'a');
      await waitFor(tester, 5000);
      expect(_watchingText, findsOneWidget);
      await _scrollTo(tester, 'c');
      await waitFor(tester, 45000);
      await _scrollTo(tester, 'a');
      await waitFor(tester, 5000);
      await _lifecycle(tester, _toBack);
      await waitFor(tester, 5000);
      await _lifecycle(tester, _toFront);
      await waitFor(tester, 5000);
      expect(h.live.offers.where((o) => o.takeover), isEmpty);
      expect(_watchingText, findsOneWidget);
      onlyOne(h);
    });

    for (final (name, refuse, title, wait) in [
      (
        '15분 뒤 쉬는 시간',
        const LiveCooldownException(Duration(seconds: 90)),
        '라이브 절전 모드',
        '뒤 다시 시청 가능'
      ),
      (
        '시도 과다',
        const LiveRateLimitedException(Duration(seconds: 90)),
        '연결 시도가 많아',
        '뒤 다시 연결할 수 있어요'
      ),
    ]) {
      scheduleTest('$name — 버튼 없이 지금 문구다', (tester) async {
        final h = await limited(tester, refuse: refuse);
        expect(_says(title), findsOneWidget);
        expect(_says(wait), findsOneWidget);
        expect(find.byType(OutlinedButton), findsNothing);
        expect(_takeover, findsNothing);
        await waitFor(tester, 120000);
        expect(find.byType(OutlinedButton), findsNothing);
        expect(h.live.offers, [_once]);
      });
    }
  });

  group('실패', () {
    scheduleTest('오프라인 — 사유만 보이고 누르면 한 번 시도한다', (tester) async {
      final h = _world()
        ..paired['a'] = cardCamera('cam-a', day: 1, online: false);
      await watching(tester, h);
      expect(find.textContaining('카메라가 꺼져 있거나'), findsOneWidget);
      expect(_expand('a'), findsNothing);
      expect(find.descendant(
              of: _video('a'), matching: find.byType(MotionClipThumb)),
          findsOneWidget);
      h.paired['a'] = cardCamera('cam-a', day: 1);
      h.publishCameras();
      await waitFor(tester, 70000);
      expect(h.live.offers, isEmpty, reason: '켜졌다고 저절로 붙지 않는다');
      await _tap(tester, _video('a'), wait: 4000);
      expect(h.path, '/home');
      expect(h.live.offers, [_once]);
      expect(find.textContaining('카메라가 꺼져 있거나'), findsNothing);
    });

    scheduleTest('연결 실패 — 집중 복구가 끝나면 더 시도하지 않는다', (tester) async {
      final h = _world()
        ..live.refuse['cam-a'] = const BackendException(500, 'x');
      await watching(tester, h);
      await waitFor(tester, 110000);
      expect(find.textContaining('라이브에 연결하지 못했어요'), findsOneWidget);
      final sent = h.live.offers.length;
      await waitFor(tester, 130000);
      expect(h.live.offers, hasLength(sent));
      expect(h.live.offers.where((o) => o.takeover), isEmpty);
      expect(_modal, findsNothing);
    });

    scheduleTest('나오는 중인 영상을 누르면 확대 라이브다', (tester) async {
      final h = await watching(tester);
      await _tap(tester, _video('a'), wait: 1000);
      expect(h.path, '/crecam/cameras/cam-a/live');
      await tester.binding.handlePopRoute();
      await waitFor(tester, 1000);
      expect(h.live.offers, [_once]);
    });
  });
}
