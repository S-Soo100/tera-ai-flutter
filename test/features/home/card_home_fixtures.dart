// 카드 홈을 앱 라우터째 띄운다. 기기·명령은 [ScheduleWorld], 라이브는 [LiveWorld]의
// 가짜이고 밖으로는 아무것도 나가지 않는다.
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vivanaut/core/router/app_router.dart';
import 'package:vivanaut/core/router/router_top_path.dart';
import 'package:vivanaut/core/supabase/supabase_provider.dart';
import 'package:vivanaut/core/theme/app_text_scaler.dart';
import 'package:vivanaut/core/theme/app_theme.dart';
import 'package:vivanaut/features/auth/presentation/auth_providers.dart';
import 'package:vivanaut/features/home/domain/enclosure_set.dart';
import 'package:vivanaut/features/home/domain/env_realtime_values.dart';
import 'package:vivanaut/features/home/presentation/device_run_providers.dart';
import 'package:vivanaut/features/home/presentation/env_live_providers.dart';
import 'package:vivanaut/features/home/presentation/home_card_providers.dart';
import 'package:vivanaut/features/home/presentation/home_set_providers.dart';
import 'package:vivanaut/features/my_cage/domain/device.dart';
import 'package:vivanaut/features/my_cage/domain/enclosure.dart';
import 'package:vivanaut/features/my_cage/domain/motion_clip.dart';
import 'package:vivanaut/features/my_cage/domain/terra_camera.dart';
import 'package:vivanaut/features/my_cage/presentation/my_cage_providers.dart';
import 'package:vivanaut/features/my_cage/presentation/supabase_module_providers.dart';
import 'package:vivanaut/features/my_cage/presentation/thumbnail_cache_providers.dart';

import '../../helpers/fake_live_world.dart';
import '../notification/notification_repository_test.dart'
    show notificationUser;
import 'control/schedule_sheet_fixtures.dart';
import 'home_card_fixtures.dart';

const kCardNames = {
  'a': '크랑이네 사육장',
  'b': '레오파드 사육장',
  'c': '3번 사육장',
  'd': '4번 사육장',
  'e': '5번 사육장',
};

class CardHome {
  final w = ScheduleWorld(['a', 'b', 'c', 'd', 'e']);
  final live = LiveWorld();
  late final GoRouter router;

  /// 기기 id → 그 사육장의 카메라.
  final paired = <String, TerraCamera>{};

  /// 사육장에 들지 않은 카메라.
  final alone = <TerraCamera>[];
  final order = MemoryOrderStore();
  final env = <String, EnvLiveView>{};

  /// 켜짐 신호(LCD 이름 맞추기가 본다).
  final linkStatus = <String, StreamController<DeviceLinkStatus>>{};

  /// 최근 영상을 물어본 카메라(순서대로)와 그 답.
  final photoReads = <String>[];
  final photos = <String, MotionClip>{};
  final photoFiles = <String, File>{};

  /// `commands`를 읽은 요청.
  final commandReads = <String>[];
  final _cameras = StreamController<List<TerraCamera>>.broadcast();

  String get path => routerTopPath(router);
  ProviderContainer get container => w.container;

  List<TerraCamera> get _all => [...paired.values, ...alone];

  static EnvLiveView envOf(double? t, double? h,
          {EnvFreshness freshness = EnvFreshness.fresh,
          Duration age = Duration.zero,
          DateTime? at}) =>
      (
        temperature: t,
        humidity: h,
        freshness: freshness,
        age: age,
        measuredAt: at,
        sensorError: false,
      );

  Device _device(String id) => Device(
      id: id,
      ownerId: null,
      enclosureId: 'e-$id',
      name: w.bulk.nameOf(id),
      isOnline: true,
      lastSeenAt: null,
      capabilities: w.bulk.caps[id] ??
          const {
            'hub': true,
            'fan2_timer_max_ms': 43200000,
            'led_dimmable': true,
            'led_timer_max_ms': 10800000,
          });

  List<Override> get overrides => [
        ...w.overrides,
        ...live.overrides,
        currentUserProvider.overrideWithValue(notificationUser('u')),
        supabaseClientProvider.overrideWithValue(SupabaseClient(
            'http://localhost:54321', 'anon',
            httpClient: MockClient((r) async {
              if (r.url.path.contains('commands')) {
                commandReads.add('${r.url}');
              }
              return http.Response('[]', 200, request: r,
                  headers: {'content-type': 'application/json'});
            }),
            authOptions: const AuthClientOptions(autoRefreshToken: false))),
        deviceActivitiesProvider.overrideWith((ref, id) async {
          commandReads.add('activities/$id');
          return const {};
        }),
        homeSelectionStoreProvider.overrideWithValue(MemorySelectionStore()),
        homeCardOrderStoreProvider.overrideWithValue(order),
        homeDeviceSetsProvider.overrideWith((ref) async => [
              for (final id in w.bulk.ids)
                EnclosureSet(
                    enclosure: Enclosure(
                        id: 'e-$id',
                        name: w.bulk.nameOf(id),
                        createdAt: DateTime.utc(2026)),
                    device: _device(id),
                    camera: paired[id],
                    pet: null),
            ]),
        enclosureSetsProvider.overrideWith((ref) async => const []),
        camerasProvider.overrideWith((ref) async* {
          yield _all;
          yield* _cameras.stream;
        }),
        deviceLinkStatusProvider.overrideWith((ref, id) async* {
          yield const DeviceLinkStatus(isOnline: true, lastSeenAt: null);
          yield* linkStatus
              .putIfAbsent(id, StreamController<DeviceLinkStatus>.broadcast)
              .stream;
        }),
        envLiveViewProvider
            .overrideWith((ref, id) => env[id] ?? envOf(32.1, 60)),
        latestMotionClipProvider.overrideWith((ref, id) async {
          photoReads.add(id);
          return photos[id];
        }),
        motionThumbnailFileProvider
            .overrideWith((ref, r) async => photoFiles[r.clipId]),
      ];

  void publishCameras() => _cameras.add(_all);
}

/// 카드 홈을 띄운다. 일괄 제어 시트는 펼친 채 시작한다. 앱의 처음 상태로 보려면 [dockExpanded]를
/// null로 준다.
Future<void> pumpCardHome(
  WidgetTester tester,
  CardHome h, {
  String location = '/home',
  Size size = const Size(393, 852),
  double scale = 1,
  bool dark = false,
  double bottom = 0,
  bool? dockExpanded = true,
  List<Override> extra = const [],
  Widget Function(Widget child)? wrap,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  h.w.bulk.names
    ..clear()
    ..addAll(kCardNames);
  h.router = buildAppRouter(isAuthenticated: () => true)..go(location);
  addTearDown(h.router.dispose);
  final app = MaterialApp.router(
      debugShowCheckedModeBanner: false,
      theme: dark ? AppTheme.dark : AppTheme.light,
      routerConfig: h.router,
      builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
              padding: EdgeInsets.only(top: 62, bottom: bottom),
              textScaler: AppTextScaler(TextScaler.linear(scale))),
          child: child!));
  await tester.pumpWidget(ProviderScope(
      overrides: [
        ...h.overrides,
        if (dockExpanded case final open?)
          bulkDockExpandedProvider.overrideWith((_) => open),
        ...extra,
      ],
      child: wrap == null ? app : wrap(app)));
  h.w.bulk.container =
      ProviderScope.containerOf(tester.element(find.byType(Router<Object>)));
  await waitFor(tester, 500);
}

/// [ms]만큼 100ms씩 흘린다.
Future<void> waitFor(WidgetTester tester, int ms) async {
  for (var i = 0; i < ms ~/ 100; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// 손가락으로 [dy]만큼 밀고 멈췄다 뗀다(튕기지 않는다).
Future<void> slide(WidgetTester tester, double dy,
    {Offset from = const Offset(196, 400), bool release = true}) async {
  // 끌기로 알아보기까지의 거리는 화면이 움직이지 않는다.
  final steps = [dy.sign * 20, for (var i = 0; i < 10; i++) dy / 10];
  final g = await tester.startGesture(from);
  var at = Duration.zero;
  for (final step in steps) {
    at += const Duration(milliseconds: 30);
    await tester.pump(const Duration(milliseconds: 30));
    await g.moveBy(Offset(0, step), timeStamp: at);
  }
  await tester.pump(const Duration(milliseconds: 300));
  await g.moveBy(Offset.zero, timeStamp: at + const Duration(milliseconds: 300));
  if (release) {
    await g.up(timeStamp: at + const Duration(milliseconds: 310));
    await tester.pump();
  } else {
    addTearDown(g.removePointer);
  }
}

/// 칩을 '전체'에 가리지 않는 가운데로 옮긴다.
Future<void> revealChip(WidgetTester tester, Finder chip) async {
  await Scrollable.ensureVisible(tester.element(chip), alignment: .5);
  await waitFor(tester, 200);
}
