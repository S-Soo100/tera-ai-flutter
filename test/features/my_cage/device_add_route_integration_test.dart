import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vivanaut/core/theme/app_theme.dart';
import 'package:vivanaut/features/auth/presentation/auth_providers.dart';
import 'package:vivanaut/features/my_cage/data/device_add_registration_repository.dart';
import 'package:vivanaut/features/my_cage/data/redesign_group_repository.dart';
import 'package:vivanaut/features/my_cage/domain/device_add_flow.dart';
import 'package:vivanaut/features/my_cage/domain/network_manage.dart';
import 'package:vivanaut/features/my_cage/domain/pair_target_kind.dart';
import 'package:vivanaut/features/my_cage/domain/redesign_management.dart';
import 'package:vivanaut/features/my_cage/presentation/device_add_flow_controller.dart';
import 'package:vivanaut/features/my_cage/presentation/device_add_flow_route.dart';
import 'package:vivanaut/features/my_cage/presentation/device_add_flow_screen.dart';
import 'package:vivanaut/features/my_cage/presentation/device_management_controller.dart';
import 'package:vivanaut/features/my_cage/presentation/supabase_module_providers.dart';
import 'package:vivanaut/features/notification/data/push_messaging_service.dart';
import 'package:vivanaut/features/notification/domain/push_consent_flow.dart';
import 'package:vivanaut/features/notification/presentation/push_pre_popup.dart';
import '../../helpers/fake_lcd_name_sync.dart';
import '../notification/notification_repository_test.dart' show notificationUser;
import 'device_add_flow_screen_test.dart' show Translations;
import 'device_add_flow_test.dart' show Gateway, device, camera;

/// 실제 `DeviceAddFlowRoute`(안쪽 scope의 자동 묶기 override 포함) + 실제
/// 컨트롤러 + 실제 결과 화면을 그대로 두고, BLE·서버만 가짜로 바꿔 등록
/// 시나리오 전체를 돌린다(2026-09-22 — 컨트롤러를 통째로 갈아끼운 기존
/// 테스트는 scope 버그·합류 멤버 누락을 못 잡았다).
///
/// 가짜 서버는 `redesign_save_group_v1`의 검사(예상 구성 ≠ 실제 → PT409)와
/// 멤버 이동을 흉내 낸다.
class FakeServer {
  final enclosures = <Map<String, Object?>>[];
  final devices = <Map<String, Object?>>[];
  final cameras = <Map<String, Object?>>[];
  final pets = <Map<String, Object?>>[];
  final rpcCalls = <Map<String, Object?>>[];
  int failNext = 0;
  int _groups = 0;

  List<Map<String, Object?>> _table(String kind) => switch (kind) {
        'device' => devices,
        'camera' => cameras,
        _ => pets,
      };

  RedesignGroupRepository repository() => RedesignGroupRepository(
      loadRows: (table) async => switch (table) {
            'enclosures' => enclosures,
            'devices' => devices,
            'cameras' => cameras,
            'pets' => pets,
            _ => const [],
          },
      rpc: _rpc);

  Future<Object?> _rpc(String name, Map<String, Object?> params) async {
    rpcCalls.add({'name': name, ...params});
    if (failNext > 0) {
      failNext--;
      throw const PostgrestException(message: 'boom', code: 'XX000');
    }
    expect(name, 'redesign_save_group_v1');
    final expected = (params['p_expected_members']! as List)
        .cast<Map<String, Object?>>();
    var target = params['p_group_id'] as String?;
    if (target != null) {
      final actual = {
        for (final kind in ['device', 'camera', 'pet'])
          for (final row in _table(kind))
            if (row['enclosure_id'] == target) '$kind:${row['id']}'
      };
      final claimed = {
        for (final e in expected)
          if (e['group_id'] == target) '${e['kind']}:${e['id']}'
      };
      if (!_sameSet(actual, claimed)) {
        throw const PostgrestException(message: 'group changed', code: 'PT409');
      }
    }
    for (final e in expected) {
      final row = _table(e['kind']! as String)
          .firstWhere((r) => r['id'] == e['id']);
      if (row['enclosure_id'] != e['group_id']) {
        throw const PostgrestException(
            message: 'membership changed', code: 'PT409');
      }
    }
    if (target == null) {
      target = 'g-new-${++_groups}';
      enclosures.add({'id': target, 'name': '사육 환경 $_groups'});
    }
    final selected = {
      'device': params['p_device_id'],
      'camera': params['p_camera_id'],
      'pet': params['p_pet_id'],
    };
    for (final kind in selected.keys) {
      for (final row in _table(kind)) {
        if (row['enclosure_id'] == target && row['id'] != selected[kind]) {
          row['enclosure_id'] = null;
        }
        if (row['id'] == selected[kind]) row['enclosure_id'] = target;
      }
    }
    return {'group_id': target};
  }

  static bool _sameSet(Set<String> a, Set<String> b) =>
      a.length == b.length && a.containsAll(b);

  String? groupOf(String kind, String id) =>
      _table(kind).firstWhere((r) => r['id'] == id)['enclosure_id'] as String?;
}

/// 펌웨어가 PAIR_OK로 알려 준 하드웨어 id를 서버 행으로 확인한다. 확인하는
/// 순간 행이 생긴다(기기가 스스로 /pair 한 결과를 흉내).
/// LCD 맞추기 요청을 적을 때 그 순간까지의 그룹 저장 횟수도 함께 적는다
/// — "저장 먼저, 요청은 그 뒤"를 확인한다.
class RecordingLcdSync extends FakeLcdNameSync {
  RecordingLcdSync(this.savesSoFar);
  final int Function() savesSoFar;
  final savesAtRequest = <int>[];

  @override
  Future<void> request(String deviceRowId, LcdNameOwner owner) {
    savesAtRequest.add(savesSoFar());
    return super.request(deviceRowId, owner);
  }
}

class FakeRegistration implements DeviceAddRegistrationRepository {
  FakeRegistration(this.server);
  final FakeServer server;
  static const ids = {'hw-d': 'D-new', 'hw-c': 'C-new', 'hw-d2': 'D-2'};

  @override
  SupabaseClient get client => throw UnimplementedError();

  @override
  Future<List<String>> names(String account) async => [
        for (final row in [...server.devices, ...server.cameras])
          row['name']! as String
      ];

  @override
  Future<String?> confirm(
      String account, PairTargetKind kind, String hardwareId) async {
    final id = ids[hardwareId];
    if (id == null) return null;
    final table = kind == PairTargetKind.device ? server.devices : server.cameras;
    if (!table.any((r) => r['id'] == id)) {
      table.add({'id': id, 'name': '새 ${kind.name}', 'enclosure_id': null});
    }
    return id;
  }

  @override
  Future<OwnedDeviceRow?> owned(
          String account, PairTargetKind kind, String id) async =>
      null;

  @override
  Future<List<OwnedNetworkDevice>> networkDevices(String account) async =>
      const [];

  @override
  Future<OwnedNetworkDevice?> networkDevice(
          String account, PairTargetKind kind, String id) async =>
      null;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await EasyLocalization.ensureInitialized();
  });

  late FakeServer server;
  late Gateway gateway;
  late int refreshes;
  late RecordingLcdSync lcdSync;
  const flowKey = 'integration';

  setUp(() {
    server = FakeServer();
    gateway = Gateway()
      ..receipts['physical-a'] =
          const DeviceProvisionReceipt(wifiConnected: true, hardwareId: 'hw-d')
      ..receipts['physical-b'] =
          const DeviceProvisionReceipt(wifiConnected: true, hardwareId: 'hw-c');
    refreshes = 0;
    lcdSync = RecordingLcdSync(() => server.rpcCalls
        .where((c) => c['name'] == 'redesign_save_group_v1')
        .length);
  });

  Future<DeviceAddFlowController> pumpRoute(WidgetTester tester) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(EasyLocalization(
        supportedLocales: const [Locale('ko')],
        startLocale: const Locale('ko'),
        path: 'assets/l10n',
        assetLoader: const Translations(),
        child: Builder(
            builder: (context) => ProviderScope(
                    overrides: [
                      currentUserProvider
                          .overrideWithValue(notificationUser('a')),
                      deviceAddSessionUserProvider.overrideWithValue(() => 'a'),
                      deviceAddGatewayFactoryProvider
                          .overrideWithValue(() => gateway),
                      deviceAddRegistrationProvider
                          .overrideWithValue(FakeRegistration(server)),
                      freshAccessTokenProvider
                          .overrideWithValue(() async => 'jwt'),
                      redesignGroupRepositoryProvider
                          .overrideWith((ref) => server.repository()),
                      managementMutationCompletedProvider
                          .overrideWithValue(() => refreshes++),
                      fakeLcdNameSyncOverride(lcdSync),
                      // 알림 권한은 이미 허용 — 팝업 없이 결과 화면만 본다.
                      pushConsentFlowProvider.overrideWithValue(PushConsentFlow(
                        currentPermission: () async => PushPermission.authorized,
                        requestPermission: ({bool retry = false}) async {},
                        setTopic: (_, __) async {},
                        isAsked: (_) => true,
                        markAsked: (_) async {},
                      )),
                    ],
                    child: MaterialApp(
                        theme: AppTheme.light,
                        locale: context.locale,
                        supportedLocales: context.supportedLocales,
                        localizationsDelegates: context.localizationDelegates,
                        home: const DeviceAddFlowRoute(flowKey: flowKey))))));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    final container = ProviderScope.containerOf(
        tester.element(find.byType(DeviceAddFlowScreen)));
    return container.read(deviceAddFlowProvider(flowKey).notifier);
  }

  /// 스캔 목록에 기기를 띄우고 골라 Wi-Fi를 보낸 뒤 결과 화면까지 간다.
  Future<void> addDevices(WidgetTester tester, DeviceAddFlowController c,
      List<DeviceAddCandidate> picks) async {
    gateway.events.add(picks);
    await tester.pump();
    for (final pick in picks) {
      c.select(pick);
    }
    c.chooseNetwork('home');
    await c.connect('home', 'password');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
  }

  DeviceAddState stateOf(WidgetTester tester) {
    final container = ProviderScope.containerOf(
        tester.element(find.byType(DeviceAddFlowScreen)));
    return container.read(deviceAddFlowProvider(flowKey));
  }

  List<Map<String, Object?>> saves() => server.rpcCalls
      .where((c) => c['name'] == 'redesign_save_group_v1')
      .toList();

  testWidgets('사육장+카메라 동시 등록 → Route의 자동 묶기로 새 사육 환경', (tester) async {
    final c = await pumpRoute(tester);
    await addDevices(tester, c, [device, camera]);

    expect(saves(), hasLength(1));
    expect(saves().single['p_group_id'], isNull);
    expect(saves().single['p_device_id'], 'D-new');
    expect(saves().single['p_camera_id'], 'C-new');
    expect(server.groupOf('device', 'D-new'), 'g-new-1');
    expect(server.groupOf('camera', 'C-new'), 'g-new-1');
    expect(stateOf(tester).groupError, isFalse);
    expect(stateOf(tester).groupId, 'g-new-1');
    expect(find.text('device_add_group_error'.tr()), findsNothing);
    expect(find.byKey(const Key('device_add_pet')), findsOneWidget);
    // 등록 2건 + 묶기 1건 모두 홈 갱신 신호를 보낸다.
    expect(refreshes, greaterThanOrEqualTo(3));
    expect(tester.takeException(), isNull);
  });

  testWidgets('자동 묶기 실패 → "사육 환경 다시 묶기"로 성공', (tester) async {
    server.failNext = 1;
    final c = await pumpRoute(tester);
    await addDevices(tester, c, [device, camera]);

    expect(stateOf(tester).groupError, isTrue);
    expect(find.text('device_add_group_error'.tr()), findsOneWidget);
    expect(find.text('device_add_done_subtitle'.tr()), findsNothing);
    await tester.tap(find.text('device_add_retry_group'.tr()));
    await tester.pumpAndSettle();

    expect(saves(), hasLength(2));
    expect(stateOf(tester).groupError, isFalse);
    expect(server.groupOf('device', 'D-new'), 'g-new-1');
    expect(find.text('device_add_group_error'.tr()), findsNothing);
    expect(find.byKey(const Key('device_add_pet')), findsOneWidget);
  });

  testWidgets('사육장만 등록 → 카메라+도마뱀 환경에 합류해도 도마뱀 유지', (tester) async {
    server.enclosures.add({'id': 'g1', 'name': '마뱀이네 집'});
    server.cameras
        .add({'id': 'C-old', 'name': '카메라 1', 'enclosure_id': 'g1'});
    server.pets.add({'id': 'P1', 'name': '꼬꼬', 'enclosure_id': 'g1'});
    final c = await pumpRoute(tester);
    await addDevices(tester, c, [device]);

    // 합류 카드 — 새 기기는 등록 이름으로 보인다.
    expect(find.byKey(const Key('device_add_join')), findsOneWidget);
    expect(find.text('사육장 1'), findsOneWidget);
    await tester.tap(find.byKey(const Key('device_add_join')));
    await tester.pumpAndSettle();

    expect(saves(), hasLength(1));
    expect(saves().single['p_group_id'], 'g1');
    expect(saves().single['p_pet_id'], 'P1');
    expect(server.groupOf('device', 'D-new'), 'g1');
    expect(server.groupOf('camera', 'C-old'), 'g1');
    expect(server.groupOf('pet', 'P1'), 'g1');
    // 이미 도마뱀이 있는 환경이면 도마뱀 등록을 권하지 않는다(2026-09-25).
    expect(find.byKey(const Key('device_add_pet')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('카메라만 등록 → 따로 사용 → 사육장 이어 추가 → 둘이 새 환경으로 묶임',
      (tester) async {
    server.enclosures.add({'id': 'g1', 'name': '마뱀이네 집'});
    server.devices.add({'id': 'D-old', 'name': '사육장 1', 'enclosure_id': 'g1'});
    final c = await pumpRoute(tester);
    await addDevices(tester, c, [camera]);

    expect(find.byKey(const Key('device_add_join')), findsOneWidget);
    await tester.tap(find.byKey(const Key('device_add_separate')));
    await tester.pumpAndSettle();
    expect(saves(), isEmpty);
    expect(server.groupOf('camera', 'C-new'), isNull);

    await tester.tap(find.byKey(const Key('device_add_continue_kind')));
    await tester.pump();
    await addDevices(tester, c, [device]);

    expect(saves(), hasLength(1));
    expect(saves().single['p_group_id'], isNull);
    expect(server.groupOf('device', 'D-new'), 'g-new-1');
    expect(server.groupOf('camera', 'C-new'), 'g-new-1');
    // 기존 환경은 건드리지 않는다.
    expect(server.groupOf('device', 'D-old'), 'g1');
    expect(find.byKey(const Key('device_add_pet')), findsOneWidget);
  });

  testWidgets('사육장만 등록 + 합류 후보 없음 → 묶기 없이 이어 추가·기존 연결 안내',
      (tester) async {
    final c = await pumpRoute(tester);
    await addDevices(tester, c, [device]);

    expect(find.byKey(const Key('device_add_join')), findsNothing);
    expect(saves(), isEmpty);
    expect(stateOf(tester).groupError, isFalse);
    expect(find.byKey(const Key('device_add_continue_kind')), findsOneWidget);
    expect(find.byKey(const Key('device_add_link_existing')), findsOneWidget);
    expect(find.text('device_add_group_error'.tr()), findsNothing);
  });

  testWidgets('허브 이름 + 짝 연결이 아직 안 보여도 nano 그룹 합류를 권하지 않는다',
      (tester) async {
    server.enclosures.add({'id': 'g1', 'name': '마뱀이네 집'});
    server.devices.add({'id': 'D-old', 'name': '사육장 1', 'enclosure_id': 'g1'});
    final c = await pumpRoute(tester);
    await addDevices(tester, c, [
      const DeviceAddCandidate(
          physicalId: 'physical-b',
          kind: PairTargetKind.camera,
          name: 'FB2_P4_CAM_HUB_ab12',
          rssi: -42)
    ]);

    expect(find.byKey(const Key('device_add_join')), findsNothing);
    expect(saves(), isEmpty);
    expect(server.groupOf('camera', 'C-new'), isNull);
    // 아직 못 묶었으니 완료가 아니다 — 서버가 짝을 이은 뒤 다시 묶는다.
    expect(find.text('기기 추가 완료'), findsNothing);
    expect(find.text('device_add_group_error'.tr()), findsOneWidget);
    expect(find.byKey(const Key('device_add_pet')), findsNothing);
    server.devices
        .add({'id': 'D-hub', 'name': '허브 1', 'enclosure_id': null});
    server.cameras.firstWhere((r) => r['id'] == 'C-new')['device_id'] = 'D-hub';
    await tester.tap(find.text('device_add_retry_group'.tr()));
    await tester.pumpAndSettle();
    expect(server.groupOf('device', 'D-hub'), 'g-new-1');
    expect(server.groupOf('camera', 'C-new'), 'g-new-1');
    expect(find.text('기기 추가 완료'), findsOneWidget);
    expect(find.byKey(const Key('device_add_pet')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });


  // 허브(2026-11-30): 카메라 행 1 + 사육장 행 1, cameras.device_id로 잇는다.
  // BLE 등록 결과는 카메라 하나뿐이라 Route가 짝을 찾아 함께 묶는다.
  void hubRows({String? deviceGroup, String? cameraGroup}) {
    server.devices
        .add({'id': 'D-hub', 'name': '허브 1', 'enclosure_id': deviceGroup});
    server.cameras.add({
      'id': 'C-new',
      'name': '허브 1',
      'enclosure_id': cameraGroup,
      'device_id': 'D-hub'
    });
  }

  testWidgets('hub pair creates group with both keys', (tester) async {
    hubRows();
    final c = await pumpRoute(tester);
    await addDevices(tester, c, [camera]);

    expect(saves(), hasLength(1));
    final save = saves().single;
    expect(save['p_group_id'], isNull);
    expect(save['p_name'], isNull, reason: '서버 기본 이름');
    expect(save['p_device_id'], 'D-hub');
    expect(save['p_camera_id'], 'C-new');
    expect(
        save['p_expected_members'],
        unorderedEquals([
          {'kind': 'device', 'id': 'D-hub', 'group_id': null},
          {'kind': 'camera', 'id': 'C-new', 'group_id': null},
        ]));
    expect(server.groupOf('device', 'D-hub'), 'g-new-1');
    expect(server.groupOf('camera', 'C-new'), 'g-new-1');
    expect(stateOf(tester).groupId, 'g-new-1');
    expect(stateOf(tester).groupError, isFalse);
    expect(stateOf(tester).groupSettled, isTrue);
    // 허브는 합류 카드를 띄우지 않고 결과 화면에 도마뱀 등록을 권한다.
    expect(find.byKey(const Key('device_add_join')), findsNothing);
    expect(find.text('기기 추가 완료'), findsOneWidget);
    expect(find.byKey(const Key('device_add_pet')), findsOneWidget);
    expect(find.byKey(const Key('device_add_continue_kind')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('hub pair one side grouped joins that group', (tester) async {
    server.enclosures.add({'id': 'g1', 'name': '마뱀이네 집'});
    server.pets.add({'id': 'P1', 'name': '꼬꼬', 'enclosure_id': 'g1'});
    hubRows(deviceGroup: 'g1');
    final c = await pumpRoute(tester);
    await addDevices(tester, c, [camera]);

    expect(saves(), hasLength(1));
    final save = saves().single;
    expect(save['p_group_id'], 'g1');
    expect(save['p_device_id'], 'D-hub');
    expect(save['p_camera_id'], 'C-new');
    expect(save['p_pet_id'], 'P1', reason: '그 그룹의 도마뱀은 그대로');
    expect(
        save['p_expected_members'],
        unorderedEquals([
          {'kind': 'device', 'id': 'D-hub', 'group_id': 'g1'},
          {'kind': 'pet', 'id': 'P1', 'group_id': 'g1'},
          {'kind': 'camera', 'id': 'C-new', 'group_id': null},
        ]));
    expect(server.groupOf('device', 'D-hub'), 'g1');
    expect(server.groupOf('camera', 'C-new'), 'g1');
    expect(server.groupOf('pet', 'P1'), 'g1');
    expect(stateOf(tester).groupId, 'g1');
    expect(stateOf(tester).groupError, isFalse);
    expect(find.byKey(const Key('device_add_join')), findsNothing);
  });

  testWidgets('hub pair in different groups stays as is', (tester) async {
    server.enclosures
      ..add({'id': 'g1', 'name': '마뱀이네 집'})
      ..add({'id': 'g2', 'name': '둘째네 집'});
    hubRows(deviceGroup: 'g1', cameraGroup: 'g2');
    final c = await pumpRoute(tester);
    await addDevices(tester, c, [camera]);

    expect(saves(), isEmpty);
    expect(stateOf(tester).groupId, isNull);
    expect(stateOf(tester).groupError, isFalse);
  });

  // 리뷰(2026-12-03): 허브와 nano 사육장을 함께 등록하면 두 기기 경로가
  // {허브 카메라, nano 사육장}을 묶어 서버 트리거와 사육장 자리가 겹쳤다.
  testWidgets('hub with nano device groups only the hub pair', (tester) async {
    hubRows();
    final c = await pumpRoute(tester);
    await addDevices(tester, c, [device, camera]);

    expect(saves(), hasLength(1));
    final save = saves().single;
    expect(save['p_device_id'], 'D-hub');
    expect(save['p_camera_id'], 'C-new');
    expect(server.groupOf('device', 'D-hub'), 'g-new-1');
    expect(server.groupOf('camera', 'C-new'), 'g-new-1');
    expect(server.groupOf('device', 'D-new'), isNull,
        reason: 'nano 사육장은 허브 그룹에 넣지 않는다');
    expect(stateOf(tester).groupId, 'g-new-1');
    expect(stateOf(tester).groupError, isFalse);
    expect(tester.takeException(), isNull);
  });

  // 리뷰(2026-12-03): 같은 구성을 다시 보낼 때만 같은 request_id를 쓴다.
  testWidgets('hub save retried after continue reuses request id',
      (tester) async {
    hubRows();
    server.failNext = 1;
    final c = await pumpRoute(tester);
    await addDevices(tester, c, [camera]);

    // 허브 묶기 실패는 조용히 끝나고 단독 카메라 결과가 남는다.
    expect(saves(), hasLength(1));
    expect(stateOf(tester).groupId, isNull);
    expect(stateOf(tester).groupError, isFalse);
    await tester.tap(find.byKey(const Key('device_add_continue_kind')));
    await tester.pump();
    await addDevices(tester, c, [device]);

    expect(saves(), hasLength(2));
    expect(saves()[1]['p_device_id'], 'D-hub');
    expect(saves()[1]['p_camera_id'], 'C-new');
    expect(saves()[1]['p_request_id'], saves()[0]['p_request_id']);
    expect(server.groupOf('device', 'D-new'), isNull);
    expect(server.groupOf('device', 'D-hub'), 'g-new-1');
    expect(stateOf(tester).groupError, isFalse);
  });

  testWidgets('single camera without pair returns null', (tester) async {
    final c = await pumpRoute(tester);
    await addDevices(tester, c, [camera]);

    expect(server.rpcCalls, isEmpty);
    expect(stateOf(tester).groupId, isNull);
    expect(stateOf(tester).groupError, isFalse);
    expect(stateOf(tester).groupSettled, isTrue);
    expect(find.text('device_add_group_error'.tr()), findsNothing);
    expect(find.byKey(const Key('device_add_continue_kind')), findsOneWidget);
    expect(find.byKey(const Key('device_add_link_existing')), findsOneWidget);
  });

  // LCD를 이름에 맞추기(2026-12-18 결정 4): 묶기·등록은 그대로 하고, 저장이
  // 끝난 뒤 LCD 맞추기를 요청한다. 요청은 기다리지 않는다.
  testWidgets('auto group saves then queues group owner', (tester) async {
    // 1) 사육장+카메라 동시 등록 — 새 그룹의 사육장 행.
    var c = await pumpRoute(tester);
    await addDevices(tester, c, [device, camera]);

    expect(saves(), hasLength(1));
    expect(lcdSync.requests, [('D-new', const GroupOwner('g-new-1'))]);
    expect(lcdSync.savesAtRequest, [1], reason: '저장이 끝난 뒤 요청한다');
    await tester.pumpWidget(const SizedBox());
    await tester.pump();

    // 2) 허브 + nano 사육장 — 그룹에 든 건 허브 사육장 행(D-hub)이다. 카메라
    // 행(C-new)이나 함께 등록한 nano(D-new)로 요청하면 LCD가 안 맞는다.
    server = FakeServer();
    gateway = Gateway()
      ..receipts['physical-a'] =
          const DeviceProvisionReceipt(wifiConnected: true, hardwareId: 'hw-d')
      ..receipts['physical-b'] =
          const DeviceProvisionReceipt(wifiConnected: true, hardwareId: 'hw-c');
    lcdSync.requests.clear();
    lcdSync.savesAtRequest.clear();
    hubRows();
    c = await pumpRoute(tester);
    await addDevices(tester, c, [device, camera]);

    expect(saves(), hasLength(1));
    expect(server.groupOf('device', 'D-hub'), 'g-new-1');
    expect(lcdSync.requests, [('D-hub', const GroupOwner('g-new-1'))]);
    expect(lcdSync.savesAtRequest, [1]);
    await tester.pumpWidget(const SizedBox());
    await tester.pump();

    // 3) 허브 하나만 — 짝 사육장 행.
    server = FakeServer();
    gateway = Gateway()
      ..receipts['physical-b'] =
          const DeviceProvisionReceipt(wifiConnected: true, hardwareId: 'hw-c');
    lcdSync.requests.clear();
    lcdSync.savesAtRequest.clear();
    hubRows();
    c = await pumpRoute(tester);
    await addDevices(tester, c, [camera]);

    expect(lcdSync.requests, [('D-hub', const GroupOwner('g-new-1'))]);
    expect(lcdSync.savesAtRequest, [1]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('auto group save failure does not queue', (tester) async {
    server.failNext = 1;
    final c = await pumpRoute(tester);
    await addDevices(tester, c, [device, camera]);

    expect(saves(), hasLength(1));
    expect(stateOf(tester).groupError, isTrue);
    expect(lcdSync.requests, isEmpty, reason: '묶기가 실패하면 요청하지 않는다');

    // 다시 묶기가 성공하면 그때 요청한다.
    await tester.tap(find.text('device_add_retry_group'.tr()));
    await tester.pumpAndSettle();
    expect(saves(), hasLength(2));
    expect(lcdSync.requests, [('D-new', const GroupOwner('g-new-1'))]);
    expect(lcdSync.savesAtRequest, [2]);
  });

  testWidgets('single nano registration queues device owner', (tester) async {
    final c = await pumpRoute(tester);
    await addDevices(tester, c, [device]);

    expect(saves(), isEmpty, reason: '사육장 하나는 묶지 않는다(nano 흐름 그대로)');
    expect(stateOf(tester).groupSettled, isTrue);
    expect(lcdSync.requests, [
      (
        'D-new',
        const ItemOwner(ManagementKey(kind: ManagementKind.device, id: 'D-new'))
      )
    ]);
    // 결과 화면은 그대로다.
    expect(find.byKey(const Key('device_add_continue_kind')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
