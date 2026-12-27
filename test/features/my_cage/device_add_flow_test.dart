import 'dart:async';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vivanaut/features/my_cage/domain/device_add_flow.dart';
import 'package:vivanaut/features/my_cage/domain/network_manage.dart';
import 'package:vivanaut/features/my_cage/domain/pair_target_kind.dart';
import 'package:vivanaut/features/my_cage/domain/wifi_access_point.dart';
import 'package:vivanaut/features/my_cage/presentation/device_add_flow_controller.dart';

const device = DeviceAddCandidate(
    physicalId: 'physical-a',
    kind: PairTargetKind.device,
    name: 'terra-iot',
    rssi: -40);
const camera = DeviceAddCandidate(
    physicalId: 'physical-b',
    kind: PairTargetKind.camera,
    name: 'FB2_P4_CAM',
    rssi: -42);

class Gateway implements DeviceAddGateway {
  final events = StreamController<List<DeviceAddCandidate>>.broadcast();
  final sent = <String>[];
  final wifiOnly = <bool>[];
  final receipts = <String, DeviceProvisionReceipt>{};
  final jwts = <String>[];
  final networkCalls = <String>[];
  final networkFails = <String>{};

  /// BLE 연결 자체가 예외로 끝나는 기기(광고가 사라짐 등).
  final provisionFails = <String>{};
  Completer<void>? pending;
  @override
  Stream<List<DeviceAddCandidate>> get scanResults => events.stream;
  @override
  Future<void> startScan() async {}
  @override
  Future<void> stopScan() async {}
  @override
  Future<List<WifiAccessPoint>> networks(DeviceAddCandidate candidate) async {
    networkCalls.add(candidate.physicalId);
    if (networkFails.contains(candidate.physicalId)) {
      throw StateError('ble failed');
    }
    return [];
  }

  @override
  Future<DeviceProvisionReceipt> provision(DeviceAddCandidate candidate,
      {required String ssid,
      required String password,
      required String name,
      required String jwt,
      required Future<void> Function() onWifiConnected,
      required bool Function() isCurrent,
      bool wifiOnly = false}) async {
    sent.add(candidate.physicalId);
    if (provisionFails.contains(candidate.physicalId)) {
      throw StateError('Physical device unavailable');
    }
    this.wifiOnly.add(wifiOnly);
    jwts.add(jwt);
    await pending?.future;
    final receipt = receipts[candidate.physicalId] ??
        const DeviceProvisionReceipt(wifiConnected: true, hardwareId: 'mqtt');
    if (receipt.wifiConnected) await onWifiConnected();
    return receipt;
  }

  @override
  Future<void> dispose() => events.close();
}

void main() {
  late Gateway gateway;
  late DeviceAddFlowController controller;
  var active = true;
  var storageFails = false;
  late List<String> saved;
  late List<Map<PairTargetKind, String>> groups;
  setUp(() {
    gateway = Gateway();
    active = true;
    storageFails = false;
    saved = [];
    groups = [];
    controller = DeviceAddFlowController(
        gateway: gateway,
        accountId: 'owner',
        isCurrent: () => active,
        token: () => 'jwt',
        namePrefix: (c) => c.kind == PairTargetKind.device ? '사육장' : '카메라',
        names: () async => [],
        confirm: (kind, id) async => '${kind.name}-uuid',
        saveCredentials: (ssid, password) async {
          if (storageFails) throw StateError('secure store unavailable');
          saved.add(ssid);
        },
        readCredentials: () async => {},
        autoGroup: (owner, ids) async {
          groups.add(ids);
          return 'group';
        });
  });
  tearDown(() => controller.dispose());
  test(
      'one physical device per kind, preserves successful device on partial retry',
      () async {
    controller.select(device);
    controller.select(camera);
    gateway.receipts[camera.physicalId] =
        const DeviceProvisionReceipt(wifiConnected: false, retrySafe: true);
    await controller.connect('home', 'password');
    expect(controller.state.resultOf(PairTargetKind.device)?.registeredId,
        'device-uuid');
    expect(groups, isEmpty);
    gateway.receipts.clear();
    await controller.connect('home', 'password');
    // 카메라부터 보낸다 — 켜진 뒤 3분만 검색된다(2026-09-25).
    expect(gateway.sent,
        [camera.physicalId, device.physicalId, camera.physicalId]);
    expect(groups.single.values.toSet(), {'device-uuid', 'camera-uuid'});
  });
  test('camera ambiguous receipt never claims registration or resends',
      () async {
    controller.select(camera);
    gateway.receipts[camera.physicalId] =
        const DeviceProvisionReceipt(wifiConnected: true);
    await controller.connect('home', 'password');
    expect(controller.state.results.values.single.outcome,
        DeviceAddOutcome.registrationPending);
    expect(controller.state.results.values.single.canRetry, isFalse);
    await controller.connect('home', 'password');
    expect(gateway.sent, [camera.physicalId]);
    expect(saved, isEmpty);
  });
  // 사육장은 등록 대기면 다시 보낼 수 있다(2026-09-21, 기기가 pair를 안 한
  // 사고). ⚠️ 다시 보내면 서버가 새 device_id로 새 행을 만든다(2026-09-25 운영
  // 확인) — "같은 행으로 잡힌다"던 옛 주석은 틀렸다.
  test('device registration pending keeps issue and can be re-provisioned',
      () async {
    controller.select(device);
    gateway.receipts[device.physicalId] = const DeviceProvisionReceipt(
        wifiConnected: true,
        issue: DeviceRegistrationIssue.pairFailed,
        issueDetail: '401');
    await controller.connect('home', 'password');
    final result = controller.state.results.values.single;
    expect(result.outcome, DeviceAddOutcome.registrationPending);
    expect(result.issue, DeviceRegistrationIssue.pairFailed);
    expect(result.issueDetail, '401');
    expect(result.canRetry, isTrue);
    gateway.receipts.clear();
    await controller.connect('home', 'password');
    expect(gateway.sent, [device.physicalId, device.physicalId]);
    expect(controller.state.results.values.single.outcome,
        DeviceAddOutcome.registered);
  });
  test(
      'account change during WIFI_OK blocks storage, confirmation and next device',
      () async {
    controller.select(device);
    controller.select(camera);
    controller.remember(true);
    gateway.pending = Completer<void>();
    final work = controller.connect('home', 'password');
    await Future<void>.delayed(Duration.zero);
    active = false;
    gateway.pending!.complete();
    await work;
    expect(saved, isEmpty);
    expect(groups, isEmpty);
    expect(gateway.sent.length, 1);
    expect(controller.state.results, isEmpty);
  });
  test('remember requires explicit opt-in and WIFI_OK', () async {
    controller.select(device);
    controller.remember(true);
    await controller.connect('home', 'password');
    expect(saved, ['home']);
  });
  test('optional secure storage failure preserves registration confirmation',
      () async {
    storageFails = true;
    controller.select(device);
    controller.remember(true);
    await controller.connect('home', 'password');
    expect(controller.state.results.values.single.outcome,
        DeviceAddOutcome.registered);
    expect(saved, isEmpty);
  });
  test('continued addition groups only current flow confirmed IDs', () async {
    controller.select(device);
    await controller.connect('home', 'password');
    await controller.continueAdding();
    controller.select(camera);
    await controller.connect('home', 'password');
    expect(gateway.sent, [device.physicalId, camera.physicalId]);
    expect(groups.single.length, 2);
  });

  // 선택·결과 키가 BLE 주소로 바뀌어도(2026-11-19) 기기 추가는 종류별 1대다.
  const otherCamera = DeviceAddCandidate(
      physicalId: 'physical-c',
      kind: PairTargetKind.camera,
      name: 'FB2_P4_CAM',
      rssi: -50);
  test('기기 추가는 같은 종류를 바꿔 고른다', () {
    controller.select(camera);
    controller.select(otherCamera);
    expect(controller.state.selected.keys, {otherCamera.physicalId});
    expect(controller.state.selectedOf(PairTargetKind.camera), otherCamera);
  });
  test('등록 끝난 종류는 이어 추가에서 다시 못 고른다', () async {
    controller.select(camera);
    await controller.connect('home', 'password');
    expect(controller.state.resultOf(PairTargetKind.camera)?.outcome,
        DeviceAddOutcome.registered);
    await controller.continueAdding();
    controller.select(otherCamera);
    expect(controller.state.selected, isEmpty);
  });

  /// 이미 등록된 카메라는 Wi-Fi만 바꾼다(2026-09-21). 카메라 펌웨어는 JWT가
  /// 오면 매번 새 camera_id로 등록해 cameras에 행이 하나씩 늘어났다. JWT를
  /// 빼면 pair를 호출하지 않고 NVS의 기존 camera_id로 재접속한다.
  group('이미 등록된 카메라', () {
    late Map<String, String> known;
    late List<String> forgotten;
    late DateTime? lastSeen;
    DeviceAddFlowController build() => DeviceAddFlowController(
        gateway: gateway,
        accountId: 'owner',
        isCurrent: () => active,
        token: () => 'jwt',
        namePrefix: (c) => c.kind == PairTargetKind.device ? '사육장' : '카메라',
        names: () async => [],
        confirm: (kind, id) async => '${kind.name}-uuid',
        saveCredentials: (ssid, password) async {},
        readCredentials: () async => {},
        autoGroup: (owner, ids) async {
          groups.add(ids);
          return 'group';
        },
        knownId: (c) async => known[c.physicalId],
        registered: (c) async => known.containsKey(c.physicalId),
        rememberId: (c, id) async => known[c.physicalId] = id,
        forgetId: (c) async {
          forgotten.add(c.physicalId);
          known.remove(c.physicalId);
        },
        owned: (kind, id) async =>
            (lastSeen: lastSeen, hardwareId: null, isOnline: false),
        reconnectPoll: const Duration(milliseconds: 5),
        reconnectTimeout: const Duration(milliseconds: 40));
    setUp(() {
      controller.dispose();
      known = {};
      forgotten = [];
      lastSeen = null;
      controller = build();
    });

    test('새로 등록한 기기는 둘 다 기억하고 목록에 등록됨으로 표시한다', () async {
      controller.select(device);
      controller.select(camera);
      await controller.connect('home', 'password');
      expect(known,
          {device.physicalId: 'device-uuid', camera.physicalId: 'camera-uuid'});
      expect(gateway.wifiOnly, [false, false]);
      expect(
          controller.state.registered, {device.physicalId, camera.physicalId});
    });

    // 2026-09-28: 사육장도 저장된 자격증명이 있으면 pair를 건너뛴다 — 기억한
    // 사육장은 UNPAIR 없이 Wi-Fi만 보낸다(kWifiChangeDeviceEnabled로 끌 수 있다).
    test('기억한 사육장은 Wi-Fi 바꾸기가 켜져 있으면 Wi-Fi만 보낸다', () async {
      known[device.physicalId] = 'existing-device';
      controller.select(device);
      await controller.connect('home', 'password');
      expect(gateway.wifiOnly, [kWifiChangeDeviceEnabled]);
      if (kWifiChangeDeviceEnabled) {
        final result = controller.state.resultOf(PairTargetKind.device)!;
        expect(result.outcome, DeviceAddOutcome.wifiUpdated);
        expect(result.registeredId, 'existing-device');
      }
    });

    test('스캔된 기기 중 계정에 남아 있는 기억한 기기만 등록됨으로 표시한다', () async {
      known[camera.physicalId] = 'existing-camera';
      // setUp의 dispose가 이전 게이트웨이 스트림을 닫았다 — 새로 붙인다.
      controller.dispose();
      gateway = Gateway();
      controller = build();
      gateway.events.add([device, camera]);
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(controller.state.registered, {camera.physicalId});
    });

    test('기억한 카메라는 JWT 없이 Wi-Fi만 보내고 기존 id를 쓴다', () async {
      known[camera.physicalId] = 'existing-camera';
      controller.select(camera);
      await controller.connect('home', 'password');
      final result = controller.state.resultOf(PairTargetKind.camera)!;
      expect(gateway.wifiOnly, [true]);
      expect(result.outcome, DeviceAddOutcome.wifiUpdated);
      expect(result.registeredId, 'existing-camera');
    });

    test('Wi-Fi만 바꾼 카메라는 새 사육장과 자동으로 묶지 않는다', () async {
      known[camera.physicalId] = 'existing-camera';
      controller.select(device);
      controller.select(camera);
      await controller.connect('home', 'password');
      expect(groups, isEmpty);
    });

    // BLE 회신은 힌트일 뿐(2026-09-24): 카메라는 Wi-Fi에 붙으면 재부팅하며
    // BLE를 끊어 WIFI_OK가 유실된다 — 실제론 붙은 카메라를 실패로 표시했다.
    // CONNECT 뒤 BLE가 끊긴 영수증(카메라 재부팅으로 WIFI_OK 유실).
    const droppedAfterConnect = DeviceProvisionReceipt(
        wifiConnected: false, retrySafe: true, connectSent: true);

    test('CONNECT 뒤 BLE가 끊겨도 last_seen_at이 새로 갱신되면 연결 완료다', () async {
      known[camera.physicalId] = 'existing-camera';
      gateway.receipts[camera.physicalId] = droppedAfterConnect;
      controller.select(camera);
      await controller.connect('home', 'password');
      final result = controller.state.resultOf(PairTargetKind.camera)!;
      expect(result.outcome, DeviceAddOutcome.wifiUpdated);
      expect(result.wifiConnected, isFalse);
      expect(result.reconnect, CameraReconnect.waiting);
      expect(result.canRetry, isFalse); // 확인 중엔 다시 연결 버튼 없음
      lastSeen = DateTime.now().add(const Duration(seconds: 1));
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(controller.state.resultOf(PairTargetKind.camera)!.reconnect,
          CameraReconnect.online);
    });

    // 리뷰 지적(2026-09-24): 옛 Wi-Fi로 계속 오던 하트비트가 새 접속으로 읽히면
    // 안 된다 — 영수증 뒤 읽은 기준값보다 '새로운' last_seen_at만 접속이다.
    // 폰 시계로 미래(서버 시계 앞섬)인 값이어도 기준값과 같으면 아니다.
    test('영수증 전부터 있던 last_seen_at(시계 오차로 미래여도)은 접속이 아니다', () async {
      known[camera.physicalId] = 'existing-camera';
      lastSeen = DateTime.now().add(const Duration(minutes: 5));
      gateway.receipts[camera.physicalId] = droppedAfterConnect;
      controller.select(camera);
      await controller.connect('home', 'password');
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(controller.state.resultOf(PairTargetKind.camera)!.reconnect,
          CameraReconnect.missing);
    });

    test('기준값보다 새 하트비트가 오면 그때 접속이다', () async {
      known[camera.physicalId] = 'existing-camera';
      final stale = DateTime.now().add(const Duration(minutes: 5));
      lastSeen = stale;
      gateway.receipts[camera.physicalId] = droppedAfterConnect;
      controller.select(camera);
      await controller.connect('home', 'password');
      lastSeen = stale.add(const Duration(seconds: 15));
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(controller.state.resultOf(PairTargetKind.camera)!.reconnect,
          CameraReconnect.online);
    });

    test('기기가 WIFI_FAIL로 실패를 확정하면 서버를 보지 않고 즉시 실패다', () async {
      known[camera.physicalId] = 'existing-camera';
      lastSeen = DateTime.now(); // 옛 Wi-Fi 하트비트가 살아 있어도
      gateway.receipts[camera.physicalId] = const DeviceProvisionReceipt(
          wifiConnected: false,
          retrySafe: true,
          connectSent: true,
          wifiRejected: true);
      controller.select(camera);
      await controller.connect('home', 'password');
      final result = controller.state.resultOf(PairTargetKind.camera)!;
      expect(result.outcome, DeviceAddOutcome.wifiFailed);
      expect(result.canRetry, isTrue);
    });

    test('CONNECT를 보내기 전에 끊겼으면 기기는 시도조차 안 했다 — 즉시 실패', () async {
      known[camera.physicalId] = 'existing-camera';
      lastSeen = DateTime.now();
      gateway.receipts[camera.physicalId] =
          const DeviceProvisionReceipt(wifiConnected: false, retrySafe: true);
      controller.select(camera);
      await controller.connect('home', 'password');
      expect(controller.state.resultOf(PairTargetKind.camera)!.outcome,
          DeviceAddOutcome.wifiFailed);
    });

    test('BLE 끊김 뒤 끝내 안 붙으면 실패로 다시 연결할 수 있다', () async {
      known[camera.physicalId] = 'existing-camera';
      lastSeen = DateTime(2020);
      gateway.receipts[camera.physicalId] = droppedAfterConnect;
      controller.select(camera);
      await controller.connect('home', 'password');
      await Future<void>.delayed(const Duration(milliseconds: 80));
      final result = controller.state.resultOf(PairTargetKind.camera)!;
      expect(result.reconnect, CameraReconnect.missing);
      expect(result.unconfirmedFailed, isTrue);
      expect(result.canRetry, isTrue);
      // 다시 연결하면 Wi-Fi만 다시 보낸다(새 등록 아님).
      gateway.receipts[camera.physicalId] =
          const DeviceProvisionReceipt(wifiConnected: true);
      await controller.connect('home', 'password');
      expect(gateway.wifiOnly, [true, true]);
      expect(controller.state.resultOf(PairTargetKind.camera)!.wifiConnected,
          isTrue);
    });

    test('다시 접속하면 재연결 확인으로 바뀐다', () async {
      known[camera.physicalId] = 'existing-camera';
      controller.select(camera);
      await controller.connect('home', 'password');
      expect(controller.state.resultOf(PairTargetKind.camera)!.reconnect,
          CameraReconnect.waiting);
      lastSeen = DateTime.now().add(const Duration(seconds: 1));
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(controller.state.resultOf(PairTargetKind.camera)!.reconnect,
          CameraReconnect.online);
    });

    test('끝내 접속하지 않으면 새 카메라로 등록할 수 있다', () async {
      known[camera.physicalId] = 'existing-camera';
      lastSeen = DateTime(2020);
      controller.select(camera);
      await controller.connect('home', 'password');
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(controller.state.resultOf(PairTargetKind.camera)!.reconnect,
          CameraReconnect.missing);

      await controller.registerAsNew(camera.physicalId);
      expect(forgotten, [camera.physicalId]);
      expect(controller.state.results, isEmpty);
      await controller.connect('home', 'password');
      expect(gateway.wifiOnly, [true, false]);
      expect(controller.state.resultOf(PairTargetKind.camera)!.outcome,
          DeviceAddOutcome.registered);
    });
  });

  // ── 2026-09-25 흐름 점검 ─────────────────────────────────────────────

  test('CONNECT 전 블루투스 실패는 비밀번호 오류(wifiFailed)가 아니라 연결 실패', () async {
    controller.select(camera);
    gateway.receipts[camera.physicalId] = const DeviceProvisionReceipt(
        wifiConnected: false,
        retrySafe: true,
        failure: DeviceProvisionFailure.ble);
    await controller.connect('home', 'password');
    final result = controller.state.results.values.single;
    expect(result.outcome, DeviceAddOutcome.failed);
    expect(result.failure, DeviceProvisionFailure.ble);
    expect(result.canRetry, isTrue);
  });

  test('기기가 WIFI_FAIL로 거절하면 여전히 Wi-Fi 실패', () async {
    controller.select(camera);
    gateway.receipts[camera.physicalId] = const DeviceProvisionReceipt(
        wifiConnected: false,
        retrySafe: true,
        connectSent: true,
        wifiRejected: true);
    await controller.connect('home', 'password');
    expect(controller.state.results.values.single.outcome,
        DeviceAddOutcome.wifiFailed);
  });

  test('등록 확인할 것이 없으면 다시 확인은 false — 화면이 알린다', () async {
    controller.select(device);
    gateway.receipts[device.physicalId] = const DeviceProvisionReceipt(
        wifiConnected: true,
        connectSent: true,
        issue: DeviceRegistrationIssue.noPairReply);
    await controller.connect('home', 'password');
    expect(controller.state.results.values.single.outcome,
        DeviceAddOutcome.registrationPending);
    expect(await controller.recheckRegistration(), isFalse);
  });

  test('새 카메라로 등록 — 새 등록이 성공한 뒤에만 옛 카메라 행을 해제한다', () async {
    final unlinked = <String>[];
    final known = <String, String>{};
    final c = DeviceAddFlowController(
        gateway: gateway,
        accountId: 'owner',
        isCurrent: () => true,
        token: () => 'jwt',
        namePrefix: (_) => '카메라',
        names: () async => [],
        confirm: (kind, id) async => 'camera-new',
        saveCredentials: (_, __) async {},
        readCredentials: () async => {},
        autoGroup: (_, __) async => 'group',
        knownId: (candidate) async => known[candidate.physicalId],
        forgetId: (candidate) async => known.remove(candidate.physicalId),
        rememberId: (candidate, id) async => known[candidate.physicalId] = id,
        owned: (kind, id) async =>
            (lastSeen: null, hardwareId: null, isOnline: false),
        unlink: (kind, id) async => unlinked.add(id),
        reconnectPoll: const Duration(milliseconds: 1),
        reconnectTimeout: Duration.zero);
    addTearDown(c.dispose);
    known[camera.physicalId] = 'camera-old';
    c.select(camera);
    // Wi-Fi만 변경 → 끝내 안 붙음(missing).
    gateway.receipts[camera.physicalId] = const DeviceProvisionReceipt(
        wifiConnected: false, retrySafe: true, connectSent: true);
    await c.connect('home', 'password');
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(c.state.resultOf(PairTargetKind.camera)?.reconnect,
        CameraReconnect.missing);
    await c.registerAsNew(camera.physicalId);
    expect(unlinked, isEmpty, reason: '새 등록 전에 지우면 실패 시 카메라가 사라진다');
    gateway.receipts[camera.physicalId] =
        const DeviceProvisionReceipt(wifiConnected: true, hardwareId: 'mqtt');
    await c.connect('home', 'password');
    expect(c.state.resultOf(PairTargetKind.camera)?.registeredId, 'camera-new');
    expect(unlinked, ['camera-old']);
  });

  test('새 카메라 등록이 다시 확인으로 늦게 확인돼도 옛 행을 해제한다', () async {
    final unlinked = <String>[];
    final known = <String, String>{'physical-b': 'camera-old'};
    var confirmCalls = 0;
    final c = DeviceAddFlowController(
        gateway: gateway,
        accountId: 'owner',
        isCurrent: () => true,
        token: () => 'jwt',
        namePrefix: (_) => '카메라',
        names: () async => [],
        // 첫 확인은 아직 행이 없고, 다시 확인에서 보인다.
        confirm: (kind, id) async => confirmCalls++ == 0 ? null : 'camera-new',
        saveCredentials: (_, __) async {},
        readCredentials: () async => {},
        autoGroup: (_, __) async => 'group',
        knownId: (candidate) async => known[candidate.physicalId],
        forgetId: (candidate) async => known.remove(candidate.physicalId),
        rememberId: (candidate, id) async => known[candidate.physicalId] = id,
        owned: (kind, id) async =>
            (lastSeen: null, hardwareId: null, isOnline: false),
        unlink: (kind, id) async => unlinked.add(id),
        reconnectPoll: const Duration(milliseconds: 1),
        reconnectTimeout: Duration.zero);
    addTearDown(c.dispose);
    c.select(camera);
    gateway.receipts[camera.physicalId] = const DeviceProvisionReceipt(
        wifiConnected: false, retrySafe: true, connectSent: true);
    await c.connect('home', 'password');
    await Future<void>.delayed(const Duration(milliseconds: 20));
    await c.registerAsNew(camera.physicalId);
    gateway.receipts[camera.physicalId] =
        const DeviceProvisionReceipt(wifiConnected: true, hardwareId: 'mqtt');
    await c.connect('home', 'password');
    expect(c.state.resultOf(PairTargetKind.camera)?.outcome,
        DeviceAddOutcome.registrationPending);
    expect(unlinked, isEmpty);
    expect(await c.recheckRegistration(), isTrue);
    expect(unlinked, ['camera-old']);
  });

  /// 기기 상세·라이브 오프라인의 [Wi-Fi 바꾸기](2026-09-28). 대상 행으로 Wi-Fi만
  /// 보내고 그 행의 last_seen_at으로 판정한다 — 이 폰이 등록하지 않은 기기도
  /// 목록에서 골라 진행할 수 있다(사용자 결정).
  group('Wi-Fi 바꾸기 대상', () {
    const target = WifiChangeTarget(
        kind: PairTargetKind.device, id: 'row-3', name: '사육장 3');
    const androidCage = DeviceAddCandidate(
        physicalId: '28:84:85:6F:25:4A',
        kind: PairTargetKind.device,
        name: 'terra-iot',
        rssi: -50);
    late Map<String, String> known;
    late List<String> unlinked;
    late DateTime? lastSeen;
    late OwnedDeviceRow? row;
    late List<(PairTargetKind, String)> ownedCalls;
    late Map<String, String> wifiNames;
    DeviceAddFlowController build() => DeviceAddFlowController(
        gateway: gateway,
        accountId: 'owner',
        isCurrent: () => active,
        token: () => 'jwt',
        namePrefix: (c) => c.kind == PairTargetKind.device ? '사육장' : '카메라',
        names: () async => [],
        confirm: (kind, id) async => '${kind.name}-uuid',
        saveCredentials: (ssid, password) async {},
        readCredentials: () async => {},
        autoGroup: (owner, ids) async => 'group',
        target: target,
        knownId: (c) async => known[c.physicalId],
        rememberId: (c, id) async => known[c.physicalId] = id,
        forgetId: (c) async => known.remove(c.physicalId),
        owned: (kind, id) async {
          ownedCalls.add((kind, id));
          return row == null
              ? null
              : (
                  lastSeen: lastSeen,
                  hardwareId: row!.hardwareId,
                  isOnline: row!.isOnline
                );
        },
        unlink: (kind, id) async => unlinked.add('${kind.name}:$id'),
        rememberWifi: (kind, id, ssid) async => wifiNames[id] = ssid,
        reconnectPoll: const Duration(milliseconds: 5),
        reconnectTimeout: const Duration(milliseconds: 40));
    setUp(() {
      controller.dispose();
      gateway = Gateway();
      known = {};
      unlinked = [];
      lastSeen = null;
      // 기본은 공유기를 바꿔 꺼진 대상 — 새 신호를 믿을 수 있다.
      row = (lastSeen: null, hardwareId: '2884856F2548', isOnline: false);
      ownedCalls = [];
      wifiNames = {};
      controller = build();
    });
    Future<void> settle() =>
        Future<void>.delayed(const Duration(milliseconds: 10));

    test('대상과 같은 종류만 보이고, hw_id로 알아본 기기를 골라 둔다', () async {
      await controller.scan();
      gateway.events.add([camera, device, androidCage]);
      await settle();
      expect(controller.state.candidates.map((c) => c.physicalId),
          [device.physicalId, androidCage.physicalId]);
      expect(controller.state.matched, {androidCage.physicalId});
      expect(controller.state.selectedOf(PairTargetKind.device), androidCage);
    });

    test('이 폰이 기억한 기기도 대상으로 알아본다', () async {
      known[device.physicalId] = 'row-3';
      await controller.scan();
      gateway.events.add([device]);
      await settle();
      expect(controller.state.matched, {device.physicalId});
      expect(controller.state.selectedOf(PairTargetKind.device), device);
    });

    test('못 알아본 기기를 골라도 등록 없이 대상 행으로 Wi-Fi만 보낸다', () async {
      await controller.scan();
      gateway.events.add([device]);
      await settle();
      expect(controller.state.matched, isEmpty);
      controller.select(device);
      await controller.connect('home', 'password');
      expect(gateway.wifiOnly, [true]);
      final result = controller.state.resultOf(PairTargetKind.device)!;
      expect(result.outcome, DeviceAddOutcome.wifiUpdated);
      expect(result.registeredId, 'row-3');
      expect(ownedCalls.last, (PairTargetKind.device, 'row-3'));
    });

    test('대상 신호가 새로 오면 연결 완료로 보고 그 BLE 주소를 기억한다', () async {
      controller.select(device);
      await controller.connect('home', 'password');
      expect(controller.state.resultOf(PairTargetKind.device)!.reconnect,
          CameraReconnect.waiting);
      lastSeen = DateTime.now().add(const Duration(seconds: 1));
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(controller.state.resultOf(PairTargetKind.device)!.reconnect,
          CameraReconnect.online);
      expect(known[device.physicalId], 'row-3');
      expect(wifiNames, {'row-3': 'home'}, reason: '기기 상세에 보일 Wi-Fi 이름');
    });

    test('BLE가 WIFI_OK여도 대상 신호가 안 오면 다른 기기였을 수 있다 — 다시 시도 가능', () async {
      controller.select(device);
      await controller.connect('home', 'password');
      await Future<void>.delayed(const Duration(milliseconds: 80));
      final result = controller.state.resultOf(PairTargetKind.device)!;
      expect(result.wifiConnected, isTrue);
      expect(result.reconnect, CameraReconnect.missing);
      expect(result.canRetry, isTrue);
      expect(known, isEmpty, reason: '서버가 확인하지 않은 기기는 기억하지 않는다');
      expect(wifiNames, isEmpty, reason: '다른 기기였을 수 있어 Wi-Fi 이름도 안 남긴다');
    });

    // 리뷰(2026-09-28): 대상이 원래 Wi-Fi로 온라인이면 새 하트비트가 옛 접속에서도
    // 온다 — 못 알아본 기기를 골랐으면 성공으로 단정하지도, 기억하지도 않는다.
    test('대상이 온라인인데 못 알아본 기기를 골랐으면 확인 불가 — 기억하지 않는다', () async {
      row = (lastSeen: null, hardwareId: '2884856F2548', isOnline: true);
      controller.select(device);
      await controller.connect('home', 'password');
      lastSeen = DateTime.now().add(const Duration(seconds: 1));
      await Future<void>.delayed(const Duration(milliseconds: 20));
      final result = controller.state.resultOf(PairTargetKind.device)!;
      expect(result.reconnect, CameraReconnect.online);
      expect(result.unverified, isTrue);
      expect(known, isEmpty);
      expect(wifiNames, isEmpty);
    });

    test('대상이 온라인이어도 알아본 기기를 골랐으면 믿는다', () async {
      row = (lastSeen: null, hardwareId: '2884856F2548', isOnline: true);
      await controller.scan();
      gateway.events.add([androidCage]);
      await settle();
      expect(controller.state.selectedOf(PairTargetKind.device), androidCage);
      await controller.connect('home', 'password');
      lastSeen = DateTime.now().add(const Duration(seconds: 1));
      await Future<void>.delayed(const Duration(milliseconds: 20));
      final result = controller.state.resultOf(PairTargetKind.device)!;
      expect(result.unverified, isFalse);
      expect(known[androidCage.physicalId], 'row-3');
      expect(wifiNames, {'row-3': 'home'});
    });

    test('[다시 찾기]는 알아본 대상 기기를 다시 골라 둔다', () async {
      await controller.scan();
      gateway.events.add([androidCage]);
      await settle();
      await controller.connect('home', 'password');
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(controller.state.resultOf(PairTargetKind.device)!.reconnect,
          CameraReconnect.missing);
      await controller.continueAdding();
      expect(controller.state.step, DeviceAddStep.scan);
      expect(controller.state.selectedOf(PairTargetKind.device), androidCage);
    });

    test('대상 행이 해제됐으면 진행하지 않는다', () async {
      row = null;
      await controller.scan();
      await settle();
      expect(controller.state.targetGone, isTrue);
      gateway.events.add([androidCage]);
      await settle();
      expect(controller.state.selected, isEmpty);
      controller.select(androidCage);
      await controller.connect('home', 'password');
      expect(gateway.sent, isEmpty);
    });

    test('"새 기기로 등록"은 등록한 뒤 대상 행을 해제한다', () async {
      controller.select(device);
      await controller.connect('home', 'password');
      await Future<void>.delayed(const Duration(milliseconds: 80));
      await controller.registerAsNew(device.physicalId);
      await controller.connect('home', 'password');
      expect(gateway.wifiOnly, [true, false]);
      expect(controller.state.resultOf(PairTargetKind.device)!.outcome,
          DeviceAddOutcome.registered);
      expect(unlinked, ['device:row-3']);
      expect(wifiNames, {'device-uuid': 'home'}, reason: '새로 등록한 행에 이름을 남긴다');
    });
  });

  group('bleMatchesHardware', () {
    DeviceAddCandidate ble(String id, [String name = 'terra-iot']) =>
        DeviceAddCandidate(
            physicalId: id, kind: PairTargetKind.device, name: name, rssi: 0);
    test('Android MAC이 hw_id와 같거나 +2면 같은 기기로 본다', () {
      expect(
          bleMatchesHardware(ble('28:84:85:6F:25:48'), '2884856F2548'), isTrue);
      expect(
          bleMatchesHardware(ble('28:84:85:6F:25:4A'), '2884856F2548'), isTrue);
      expect(bleMatchesHardware(ble('28:84:85:6F:25:49'), '2884856F2548'),
          isFalse);
      expect(
          bleMatchesHardware(ble('28:84:85:6F:25:4C'), '2884856F2548'), isFalse,
          reason: '다음 기기(+4)와 겹치면 안 된다');
      expect(
          bleMatchesHardware(ble('28:84:85:6F:26:00'), '2884856F25FE'), isTrue,
          reason: '바이트 경계를 넘는 +2');
    });
    test('iOS는 광고 이름 끝 MAC 하위 2바이트로만 본다', () {
      const uuid = '6F9619FF-8B86-D011-B42D-00C04FC964FF';
      expect(bleMatchesHardware(ble(uuid, 'FB2_P4_CAM_254A'), '2884856F2548'),
          isTrue);
      expect(bleMatchesHardware(ble(uuid, 'FB2_P4_CAM_2550'), '2884856F2548'),
          isFalse);
      expect(
          bleMatchesHardware(ble(uuid, 'terra-iot'), '2884856F2548'), isFalse);
    });
    test('hw_id가 없거나 형식이 다르면 알아보지 않는다', () {
      expect(bleMatchesHardware(ble('28:84:85:6F:25:48'), null), isFalse);
      expect(bleMatchesHardware(ble('28:84:85:6F:25:48'), 'terra-9e3f0f4a'),
          isFalse);
    });
  });

  group('비밀번호 기억하기 선택 유지', () {
    DeviceAddFlowController build(
            {required Future<bool> Function() read,
            required List<bool> writes}) =>
        DeviceAddFlowController(
            gateway: Gateway(),
            accountId: 'owner',
            isCurrent: () => true,
            token: () => 'jwt',
            namePrefix: (_) => '사육장',
            names: () async => [],
            confirm: (kind, id) async => null,
            saveCredentials: (_, __) async {},
            readCredentials: () async => {},
            autoGroup: (_, __) async => 'group',
            readRemember: read,
            saveRemember: (v) async => writes.add(v));

    test('지난번 체크를 다음 화면에서 그대로 연다', () async {
      final writes = <bool>[];
      final c = build(read: () async => true, writes: writes);
      await Future<void>.delayed(Duration.zero);
      expect(c.state.remember, isTrue);
      c.remember(false);
      expect(writes, [false]);
      c.dispose();
    });

    test('사용자가 먼저 바꾸면 늦게 온 저장값으로 덮지 않는다', () async {
      final gate = Completer<bool>();
      final writes = <bool>[];
      final c = build(read: () => gate.future, writes: writes);
      c.remember(true);
      gate.complete(false);
      await Future<void>.delayed(Duration.zero);
      expect(c.state.remember, isTrue);
      expect(writes, [true]);
      c.dispose();
    });
  });

  /// 네트워크 관리(2026-11-19, Figma 1913:6462) — 근처의 이 계정 기기를 같은
  /// 종류도 여러 대 골라 등록 없이 Wi-Fi만 바꾼다. 판정은 그 행의 서버 값.
  group('네트워크 관리 모드', () {
    // hw_id 차이 2로 알아보는 사육장 두 대, 못 알아보는 사육장 하나.
    const cageA = DeviceAddCandidate(
        physicalId: '28:84:85:6F:25:4A',
        kind: PairTargetKind.device,
        name: 'terra-iot',
        rssi: -50);
    const cageB = DeviceAddCandidate(
        physicalId: 'AA:BB:CC:DD:EE:12',
        kind: PairTargetKind.device,
        name: 'terra-iot',
        rssi: -40);
    const cageStranger = DeviceAddCandidate(
        physicalId: '11:22:33:44:55:66',
        kind: PairTargetKind.device,
        name: 'terra-iot',
        rssi: -45);
    // 이 폰이 기억한 카메라, hw_id로만 알아보는 카메라.
    const camMemory = DeviceAddCandidate(
        physicalId: 'physical-cam',
        kind: PairTargetKind.camera,
        name: 'FB2_P4_CAM',
        rssi: -60);
    const camHw = DeviceAddCandidate(
        physicalId: 'AA:BB:CC:00:11:22',
        kind: PairTargetKind.camera,
        name: 'FB2_P4_CAM',
        rssi: -55);
    final t0 = DateTime.utc(2026, 11, 19, 10);
    OwnedNetworkDevice row(PairTargetKind kind, String id,
            {String? hw, bool online = false, DateTime? seen, int? up}) =>
        OwnedNetworkDevice(
            kind: kind,
            id: id,
            name: id,
            hardwareId: hw,
            isOnline: online,
            lastSeen: seen ?? t0,
            uptimeSeconds: up);
    OwnedNetworkDevice d1({bool online = false, DateTime? seen}) =>
        row(PairTargetKind.device, 'd1',
            hw: '2884856F2548', online: online, seen: seen);
    OwnedNetworkDevice d2({bool online = false, DateTime? seen}) =>
        row(PairTargetKind.device, 'd2',
            hw: 'AABBCCDDEE10', online: online, seen: seen);
    OwnedNetworkDevice c1({bool online = false, DateTime? seen}) =>
        row(PairTargetKind.camera, 'c1', online: online, seen: seen);
    OwnedNetworkDevice c2({bool online = true, DateTime? seen, int? up}) =>
        row(PairTargetKind.camera, 'c2',
            hw: 'AABBCC001120', online: online, seen: seen, up: up);

    late List<OwnedNetworkDevice> rows;
    late Future<List<OwnedNetworkDevice>> Function() loadRows;
    late int rowLoads;
    late int rowLookups;
    late Map<String, String> remembered;
    late Map<String, String> rememberedSaved;
    late List<String> forgotten;
    DeviceAddFlowController build(
            {Set<String> preferred = const {}, DeviceAddGateway? via}) =>
        DeviceAddFlowController(
            gateway: via ?? gateway,
            accountId: 'owner',
            isCurrent: () => active,
            token: () => 'jwt',
            namePrefix: (c) => c.kind == PairTargetKind.device ? '사육장' : '카메라',
            names: () async => [],
            confirm: (kind, id) async => '${kind.name}-uuid',
            saveCredentials: (ssid, password) async {},
            readCredentials: () async => {},
            autoGroup: (owner, ids) async {
              groups.add(ids);
              return 'group';
            },
            networkManage: NetworkManageRequest(preferredIds: preferred),
            networkDevices: () {
              rowLoads++;
              return loadRows();
            },
            networkDevice: (kind, id) async {
              rowLookups++;
              final all = await loadRows();
              return all.where((r) => r.kind == kind && r.id == id).firstOrNull;
            },
            rememberedId: (c) => remembered[c.physicalId],
            rememberId: (c, id) async => rememberedSaved[c.physicalId] = id,
            forgetId: (c) async => forgotten.add(c.physicalId),
            reconnectPoll: const Duration(milliseconds: 5),
            reconnectTimeout: const Duration(milliseconds: 40));
    setUp(() {
      controller.dispose();
      gateway = Gateway();
      rows = [d1(), d2(), c1()];
      loadRows = () async => rows;
      rowLoads = 0;
      rowLookups = 0;
      remembered = {camMemory.physicalId: 'c1'};
      rememberedSaved = {};
      forgotten = [];
      controller = build();
    });
    Future<void> settle() =>
        Future<void>.delayed(const Duration(milliseconds: 10));
    Future<void> found(List<DeviceAddCandidate> all,
        [DeviceAddFlowController? c]) async {
      await (c ?? controller).scan();
      gateway.events.add(all);
      await settle();
    }

    test('알아본 이 계정 기기만 보인다', () async {
      await found([cageA, cageStranger, camMemory]);
      final state = controller.state;
      expect(state.networkManage, isTrue);
      expect(state.candidates.map((c) => c.physicalId),
          [cageA.physicalId, camMemory.physicalId]);
      expect(state.owned[cageA.physicalId]!.device.id, 'd1');
      expect(state.owned[cageA.physicalId]!.via, NetworkMatchVia.hardware);
      expect(state.owned[camMemory.physicalId]!.device.id, 'c1');
      expect(state.owned[camMemory.physicalId]!.via, NetworkMatchVia.memory);
      expect(state.owned.containsKey(cageStranger.physicalId), isFalse);
      controller.select(cageStranger);
      expect(controller.state.selected, isEmpty, reason: '알아보지 못한 기기는 고를 수 없다');
    });

    test('같은 종류 여러 대를 고른다', () async {
      await found([cageA, cageB]);
      controller.select(cageA);
      controller.select(cageB);
      expect(
          controller.state.selected.keys, {cageA.physicalId, cageB.physicalId});
      controller.select(cageA);
      expect(controller.state.selected.keys, {cageB.physicalId});
    });

    test('같은 종류 2대의 결과가 둘 다 남는다', () async {
      await found([cageA, cageB]);
      controller.select(cageA);
      controller.select(cageB);
      await controller.connect('home', 'password');
      final results = controller.state.results;
      expect(results.keys, {cageA.physicalId, cageB.physicalId});
      expect(results[cageA.physicalId]!.registeredId, 'd1');
      expect(results[cageB.physicalId]!.registeredId, 'd2');
      expect(results.values.map((r) => r.outcome),
          everyElement(DeviceAddOutcome.wifiUpdated));
    });

    // 리뷰(2026-12-03): 네트워크 관리도 결과 단계에서 묶기 판정을 끝낸다
    // (묶을 새 기기가 없으니 바로). 결과 화면 후처리는 이 값을 기다린다.
    test('결과 단계에서 묶기 판정이 끝난다', () async {
      await found([cageA]);
      controller.select(cageA);
      await controller.connect('home', 'password');
      expect(controller.state.step, DeviceAddStep.results);
      expect(controller.state.groupSettled, isTrue);
      expect(groups, isEmpty);
    });

    test('행 로드 뒤 이미 잡힌 후보를 다시 맞춘다', () async {
      final late = Completer<List<OwnedNetworkDevice>>();
      loadRows = () => late.future;
      await found([cageA]);
      expect(controller.state.candidates, isEmpty);
      late.complete(rows);
      await settle();
      expect(controller.state.candidates.single, cageA);
      expect(controller.state.owned[cageA.physicalId]!.device.id, 'd1');
    });

    test('미리 체크는 scan 단계에서 한 번만', () async {
      controller.dispose();
      gateway = Gateway();
      controller = build(preferred: {'d1'});
      await found([cageA]);
      expect(controller.state.selected.keys, {cageA.physicalId});
      controller.select(cageA); // 유저가 푼다
      gateway.events.add([cageA]);
      await settle();
      expect(controller.state.selected, isEmpty, reason: '푼 것은 다시 고르지 않는다');

      controller.dispose();
      gateway = Gateway();
      controller = build(preferred: {'d2'});
      await found([cageA]);
      controller.select(cageA);
      await controller.loadNetworks();
      gateway.events.add([cageA, cageB]);
      await settle();
      expect(controller.state.selected.keys, {cageA.physicalId},
          reason: '네트워크 단계 뒤 늦은 매칭은 고르지 않는다');
    });

    test('미리 체크는 행마다 한 번 — 늦게 잡힌 기기도 고른다', () async {
      controller.dispose();
      gateway = Gateway();
      controller = build(preferred: {'d1', 'd2'});
      await found([cageA]);
      expect(controller.state.selected.keys, {cageA.physicalId});
      gateway.events.add([cageA, cageB]);
      await settle();
      expect(
          controller.state.selected.keys, {cageA.physicalId, cageB.physicalId});
    });

    test('Wi-Fi만 보낸다, 카메라 먼저', () async {
      await found([cageA, cageB, camMemory]);
      controller.select(cageA);
      controller.select(cageB);
      controller.select(camMemory);
      await controller.connect('home', 'password');
      expect(gateway.sent,
          [camMemory.physicalId, cageA.physicalId, cageB.physicalId]);
      expect(gateway.wifiOnly, [true, true, true]);
      expect(gateway.jwts, ['', '', '']);
      final results = controller.state.results;
      expect(results.values.map((r) => r.outcome),
          everyElement(DeviceAddOutcome.wifiUpdated));
      expect(results[camMemory.physicalId]!.registeredId, 'c1');
      expect(results[cageA.physicalId]!.registeredId, 'd1');
      expect(results[cageB.physicalId]!.registeredId, 'd2');
      expect(controller.state.step, DeviceAddStep.results);
      expect(controller.state.connectingIndex, 0);
    });

    test('연결 중 n/N을 기기마다 갱신한다', () async {
      await found([cageA, cageB]);
      controller.select(cageA);
      controller.select(cageB);
      gateway.pending = Completer<void>();
      final work = controller.connect('home', 'password');
      await settle();
      expect(controller.state.connectingTotal, 2);
      expect(controller.state.connectingIndex, 1);
      gateway.pending!.complete();
      await work;
      expect(controller.state.connectingIndex, 0);
    });

    test('보내기 직전 행이 사라지면 그 기기만 실패하고 다음 기기는 보낸다', () async {
      await found([cageA, cageB]);
      controller.select(cageA);
      controller.select(cageB);
      rows = [d2(), c1()]; // d1이 해제됐다
      await controller.connect('home', 'password');
      final gone = controller.state.results[cageA.physicalId]!;
      expect(gone.outcome, DeviceAddOutcome.failed);
      expect(gone.failure, DeviceProvisionFailure.notOwned);
      expect(gateway.sent, [cageB.physicalId]);
      expect(controller.state.results[cageB.physicalId]!.outcome,
          DeviceAddOutcome.wifiUpdated);
    });

    test('재확인 예외면 그 기기만 notChecked, 다음 기기는 보낸다', () async {
      await found([cageA, cageB]);
      controller.select(cageA);
      controller.select(cageB);
      var first = true;
      loadRows = () async {
        if (first) {
          first = false;
          throw StateError('network');
        }
        return rows;
      };
      await controller.connect('home', 'password');
      final failed = controller.state.results[cageA.physicalId]!;
      expect(failed.outcome, DeviceAddOutcome.failed);
      expect(failed.failure, DeviceProvisionFailure.notChecked);
      expect(gateway.sent, [cageB.physicalId]);
    });

    test('hardware로만 알아본 온라인 기기는 unverified / memory면 online', () async {
      remembered[cageB.physicalId] = 'd2';
      rows = [d1(online: true), d2(online: true)];
      await found([cageA, cageB]);
      expect(controller.state.owned[cageB.physicalId]!.via,
          NetworkMatchVia.memory);
      controller.select(cageA);
      controller.select(cageB);
      await controller.connect('home', 'password');
      final later = t0.add(const Duration(seconds: 30));
      rows = [d1(online: true, seen: later), d2(online: true, seen: later)];
      await Future<void>.delayed(const Duration(milliseconds: 20));
      final a = controller.state.results[cageA.physicalId]!;
      final b = controller.state.results[cageB.physicalId]!;
      expect(a.reconnect, CameraReconnect.online);
      expect(a.unverified, isTrue);
      expect(b.reconnect, CameraReconnect.online);
      expect(b.unverified, isFalse);
      expect(rememberedSaved, {cageB.physicalId: 'd2'},
          reason: '확인 못 한 기기는 기억하지 않는다');
    });

    test('networkResults — 확인 중 / 전부 연결 / 하나 실패', () async {
      await found([cageA, cageB]);
      controller.select(cageA);
      controller.select(cageB);
      await controller.connect('home', 'password');
      expect(controller.state.networkResults, NetworkResultsState.checking);
      final later = t0.add(const Duration(seconds: 30));
      rows = [d1(seen: later), d2(seen: later)];
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(controller.state.networkResults, NetworkResultsState.allConnected);

      controller.dispose();
      gateway = Gateway();
      rows = [d1(), d2(), c1()];
      controller = build();
      await found([cageA, cageB]);
      controller.select(cageA);
      controller.select(cageB);
      await controller.connect('home', 'password');
      rows = [d1(seen: later), d2()];
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(controller.state.results[cageB.physicalId]!.reconnect,
          CameraReconnect.missing);
      expect(controller.state.networkResults, NetworkResultsState.someFailed);
    });

    test('카메라는 재부팅 흔적이면 원래 온라인이어도 연결됨', () async {
      rows = [c2(up: 5000)];
      await found([camHw]);
      expect(controller.state.owned[camHw.physicalId]!.via,
          NetworkMatchVia.hardware);
      controller.select(camHw);
      await controller.connect('home', 'password');
      // 리셋 사유는 보지 않는다 — BLE 재설정은 SW:ble_reprov다.
      rows = [c2(seen: t0.add(const Duration(seconds: 30)), up: 12)];
      await Future<void>.delayed(const Duration(milliseconds: 20));
      final result = controller.state.results[camHw.physicalId]!;
      expect(result.reconnect, CameraReconnect.online);
      expect(result.unverified, isFalse);
      expect(rememberedSaved, {camHw.physicalId: 'c2'});
    });

    test('카메라 가동 시간이 줄지 않았으면 원래 온라인이면 확인 못 함', () async {
      rows = [c2(up: 5000)];
      await found([camHw]);
      controller.select(camHw);
      await controller.connect('home', 'password');
      rows = [c2(seen: t0.add(const Duration(seconds: 30)), up: 5030)];
      await Future<void>.delayed(const Duration(milliseconds: 20));
      final result = controller.state.results[camHw.physicalId]!;
      expect(result.reconnect, CameraReconnect.online);
      expect(result.unverified, isTrue);
      expect(rememberedSaved, isEmpty);
    });

    test('카메라 가동 시간을 모르면 재부팅 증거가 아니다', () async {
      rows = [c2()];
      await found([camHw]);
      controller.select(camHw);
      await controller.connect('home', 'password');
      rows = [c2(seen: t0.add(const Duration(seconds: 30)), up: 3)];
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(controller.state.results[camHw.physicalId]!.unverified, isTrue);
    });

    test('기준값은 기기마다 — 앞 기기를 기다리는 동안의 갱신은 접속이 아니다', () async {
      await found([camMemory, cageA]);
      controller.select(camMemory);
      controller.select(cageA);
      gateway.pending = Completer<void>();
      final work = controller.connect('home', 'password');
      await settle();
      expect(gateway.sent, [camMemory.physicalId]);
      // 카메라를 기다리는 동안 사육장이 옛 Wi-Fi로 보고했다.
      final during = t0.add(const Duration(seconds: 10));
      rows = [d1(seen: during), d2(), c1()];
      gateway.pending!.complete();
      await work;
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(controller.state.results[cageA.physicalId]!.reconnect,
          CameraReconnect.missing);
    });

    test('늦은 목록 응답은 버린다', () {
      fakeAsync((async) {
        final gw = Gateway();
        final first = Completer<List<OwnedNetworkDevice>>();
        final second = Completer<List<OwnedNetworkDevice>>();
        final queue = [first, second];
        loadRows = () => queue.removeAt(0).future;
        final c = build(via: gw);
        unawaited(c.scan());
        async.flushMicrotasks();
        gw.events.add([cageA, cageB]);
        async.elapse(const Duration(seconds: 16)); // 검색 끝 — 다시 스캔 가능
        unawaited(c.scan());
        async.flushMicrotasks();
        second.complete([d2()]);
        async.flushMicrotasks();
        first.complete([d1()]);
        async.flushMicrotasks();
        expect(c.state.owned.keys, {cageB.physicalId});
        c.dispose();
      });
    });

    test('목록 조회 실패는 유지 플래그, 다시 스캔하면 재조회', () {
      fakeAsync((async) {
        final gw = Gateway();
        var fail = true;
        loadRows = () async {
          if (fail) throw StateError('offline');
          return rows;
        };
        final c = build(via: gw);
        unawaited(c.scan());
        async.flushMicrotasks();
        gw.events.add([cageA]);
        async.flushMicrotasks();
        expect(c.state.ownedLoadFailed, isTrue);
        expect(c.state.candidates, isEmpty);
        async.elapse(const Duration(seconds: 16));
        expect(c.state.ownedLoadFailed, isTrue, reason: '다른 갱신에 지워지지 않는다');
        fail = false;
        unawaited(c.scan());
        async.flushMicrotasks();
        expect(rowLoads, 2);
        expect(c.state.ownedLoadFailed, isFalse);
        expect(c.state.candidates.single, cageA);
        c.dispose();
      });
    });

    test('Wi-Fi 목록은 신호가 가장 센 선택 기기로, 실패하면 다음 기기', () async {
      await found([cageA, cageB]);
      controller.select(cageA); // -50
      controller.select(cageB); // -40
      gateway.networkFails.add(cageB.physicalId);
      await controller.loadNetworks();
      expect(gateway.networkCalls, [cageB.physicalId, cageA.physicalId]);
      expect(controller.state.errorKey, isNull);

      gateway.networkCalls.clear();
      gateway.networkFails.add(cageA.physicalId);
      await controller.loadNetworks();
      expect(gateway.networkCalls, [cageB.physicalId, cageA.physicalId]);
      expect(controller.state.errorKey, 'device_add_network_error');
    });

    test('registerAsNew는 아무것도 안 한다, 자동 그룹을 부르지 않는다', () async {
      await found([cageA, camMemory]);
      controller.select(cageA);
      controller.select(camMemory);
      await controller.connect('home', 'password');
      await Future<void>.delayed(const Duration(milliseconds: 80));
      final before = controller.state.results;
      await controller.registerAsNew(cageA.physicalId);
      await controller.groupConfirmed();
      expect(controller.state.results, same(before));
      expect(forgotten, isEmpty);
      expect(groups, isEmpty);
      expect(gateway.wifiOnly, everyElement(isTrue));
    });

    test('[다시 찾기]는 실패·미확인 결과를 지우고 그 기기만 다시 체크', () async {
      await found([cageA, cageB]);
      controller.select(cageA);
      controller.select(cageB);
      await controller.connect('home', 'password');
      rows = [d1(seen: t0.add(const Duration(seconds: 30))), d2()];
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(controller.state.results[cageB.physicalId]!.reconnect,
          CameraReconnect.missing);
      await controller.continueAdding();
      expect(controller.state.step, DeviceAddStep.scan);
      expect(controller.state.results.keys, {cageA.physicalId});
      expect(controller.state.selected.keys, {cageB.physicalId});
      controller.select(cageA);
      expect(controller.state.selected.keys, {cageB.physicalId},
          reason: '연결된 기기는 다시 고르지 않는다');
    });

    test('[다시 찾기] 뒤 목록에서 사라졌다 다시 잡힌 실패 기기도 다시 체크', () async {
      await found([cageA, cageB]);
      controller.select(cageA);
      controller.select(cageB);
      await controller.connect('home', 'password');
      rows = [d1(seen: t0.add(const Duration(seconds: 30))), d2()];
      await Future<void>.delayed(const Duration(milliseconds: 80));
      await controller.continueAdding();
      // 재검색 첫 결과엔 사육장 B가 없다(아직 광고 전).
      gateway.events.add([cageA]);
      await settle();
      expect(controller.state.selected, isEmpty);
      gateway.events.add([cageA, cageB]);
      await settle();
      expect(controller.state.selected.keys, {cageB.physicalId});
    });

    // 리뷰 1: 실제 BLE 어댑터는 다시 검색할 때 빈 목록을 먼저 낸다.
    test('Wi-Fi 목록에서 뒤로 가 다시 검색해도 직접 고른 기기는 다시 체크', () async {
      await found([cageA, cageB]);
      controller.select(cageA);
      controller.select(cageB);
      controller.select(cageB); // 직접 푼 기기는 다시 체크하지 않는다.
      await controller.loadNetworks();
      await controller.scan();
      gateway.events.add(const []);
      await settle();
      gateway.events.add([cageA, cageB]);
      await settle();
      expect(controller.state.selected.keys, {cageA.physicalId});
    });

    // 리뷰 2: 한 기기의 BLE 예외가 나머지 기기를 막지 않는다.
    test('한 기기가 BLE 예외면 그 기기만 실패하고 다음 기기는 보낸다', () async {
      await found([cageA, cageB]);
      controller.select(cageA);
      controller.select(cageB);
      gateway.provisionFails.add(cageA.physicalId);
      await controller.connect('home', 'password');
      await settle();
      expect(controller.state.step, DeviceAddStep.results);
      expect(controller.state.results[cageA.physicalId]!.outcome,
          DeviceAddOutcome.failed);
      expect(gateway.sent, [cageA.physicalId, cageB.physicalId]);
      expect(controller.state.results[cageB.physicalId]!.outcome,
          DeviceAddOutcome.wifiUpdated);
    });

    // 리뷰 3: 보내기 직전 재확인·확인 중 폴링은 그 행만 조회한다.
    test('재확인·폴링은 목록 전체가 아니라 그 행만 읽는다', () async {
      await found([cageA]);
      controller.select(cageA);
      final before = rowLoads;
      await controller.connect('home', 'password');
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(rowLoads, before, reason: '전체 목록을 다시 읽지 않는다');
      expect(rowLookups, greaterThan(1));
    });

    test('dispose 뒤 응답 무시', () async {
      final late = Completer<List<OwnedNetworkDevice>>();
      loadRows = () => late.future;
      final gw = Gateway();
      final c = build(via: gw);
      await c.scan();
      c.dispose();
      late.complete(rows);
      await settle(); // 해제 뒤 state= 이면 여기서 예외
    });
  });

  // 허브(2026-11-30): BLE 등록 결과가 카메라 1개뿐이어도 자동 묶기를 부른다 —
  // 짝 사육장 행을 찾아 함께 묶는 판단은 Route가 한다.
  group('허브 자동 묶기', () {
    late List<Map<PairTargetKind, String>> calls;
    DeviceAddFlowController build(
            Future<String?> Function(Map<PairTargetKind, String>) group) =>
        DeviceAddFlowController(
            gateway: gateway,
            accountId: 'owner',
            isCurrent: () => active,
            token: () => 'jwt',
            namePrefix: (c) => c.kind == PairTargetKind.device ? '사육장' : '카메라',
            names: () async => [],
            confirm: (kind, id) async => '${kind.name}-uuid',
            saveCredentials: (ssid, password) async {},
            readCredentials: () async => {},
            autoGroup: (owner, ids) async {
              calls.add(ids);
              return group(ids);
            });
    setUp(() {
      controller.dispose();
      calls = [];
    });

    test('single camera auto group sets groupId', () async {
      controller = build((_) async => 'hub-group');
      expect(controller.state.groupSettled, isFalse);
      controller.select(camera);
      await controller.connect('home', 'password');
      expect(calls, [
        {PairTargetKind.camera: 'camera-uuid'}
      ]);
      expect(controller.state.groupId, 'hub-group');
      expect(controller.state.groupError, isFalse);
      expect(controller.state.groupSettled, isTrue);
      expect(controller.state.busy, isFalse);
    });

    test('single camera null keeps no error', () async {
      controller = build((_) async => null);
      controller.select(camera);
      await controller.connect('home', 'password');
      expect(calls, hasLength(1));
      expect(controller.state.groupId, isNull);
      expect(controller.state.groupError, isFalse);
      expect(controller.state.groupSettled, isTrue);
      controller.dispose();

      // 예외가 나도 카메라 1개 경로는 '다시 묶기'를 띄우지 않는다.
      controller = build((_) async => throw StateError('load failed'));
      controller.select(camera);
      await controller.connect('home', 'password');
      expect(controller.state.groupId, isNull);
      expect(controller.state.groupError, isFalse);
      expect(controller.state.groupSettled, isTrue);
      expect(controller.state.busy, isFalse);
    });

    // 통합 모듈(BLE 이름으로 확실한 허브)은 못 묶으면 도마뱀 연결 후보에서
    // 빠진다 — 조용히 넘기지 않고 다시 묶을 수 있게 한다(2026-12-27 리뷰).
    test('통합 모듈을 못 묶으면 groupError, 다시 묶으면 풀린다', () async {
      const hub = DeviceAddCandidate(
          physicalId: 'physical-h',
          kind: PairTargetKind.camera,
          name: 'FB2_P4_CAM_HUB_ab12',
          rssi: -41);
      for (final withDevice in [false, true]) {
        for (final throws in [false, true]) {
          final reason = 'withDevice=$withDevice throws=$throws';
          var fail = true;
          controller = build((_) async {
            if (!fail) return 'hub-group';
            if (throws) throw StateError('save failed');
            return null;
          });
          controller.select(hub);
          if (withDevice) controller.select(device);
          await controller.connect('home', 'password');
          expect(controller.state.groupId, isNull, reason: reason);
          expect(controller.state.groupError, isTrue, reason: reason);
          expect(controller.state.groupSettled, isTrue, reason: reason);
          expect(controller.state.busy, isFalse, reason: reason);

          fail = false;
          await controller.groupConfirmed();
          expect(controller.state.groupId, 'hub-group', reason: reason);
          expect(controller.state.groupError, isFalse, reason: reason);
          if (!(withDevice && throws)) controller.dispose();
        }
      }
    });

    test('single device skips auto group', () async {
      controller = build((_) async => 'unexpected');
      controller.select(device);
      await controller.connect('home', 'password');
      expect(calls, isEmpty);
      expect(controller.state.groupId, isNull);
      expect(controller.state.groupError, isFalse);
      expect(controller.state.groupSettled, isTrue);
    });

    // LCD를 기기 이름에 맞추기(2026-12-18 결정 4): 사육장 하나만 새로
    // 등록되면 Route가 넘긴 콜백을 한 번 부른다. 묶기 판정은 그대로다.
    test('single device reports registration to route once', () async {
      final reported = <(String, String)>[];
      DeviceAddFlowController withReport() => DeviceAddFlowController(
          gateway: gateway,
          accountId: 'owner',
          isCurrent: () => active,
          token: () => 'jwt',
          namePrefix: (c) => c.kind == PairTargetKind.device ? '사육장' : '카메라',
          names: () async => [],
          confirm: (kind, id) async => '${kind.name}-uuid',
          saveCredentials: (ssid, password) async {},
          readCredentials: () async => {},
          autoGroup: (owner, ids) async {
            calls.add(ids);
            return 'group';
          },
          singleDeviceRegistered: (owner, id) => reported.add((owner, id)));
      controller = withReport();
      controller.select(device);
      await controller.connect('home', 'password');
      expect(reported, [('owner', 'device-uuid')]);
      expect(calls, isEmpty);
      expect(controller.state.groupSettled, isTrue);
      // 새로 확인된 기기 없이 다시 판정해도 또 부르지 않는다.
      await controller.recheckRegistration();
      expect(reported, hasLength(1));
      controller.dispose();

      // 카메라만, 두 기기는 부르지 않는다.
      controller = withReport();
      controller.select(camera);
      await controller.connect('home', 'password');
      controller.dispose();
      controller = withReport();
      controller.select(device);
      controller.select(camera);
      await controller.connect('home', 'password');
      expect(reported, hasLength(1));
    });

    test('두 기기 묶기 실패는 지금처럼 groupError, 판정은 끝난다', () async {
      controller = build((_) async => throw StateError('save failed'));
      controller.select(device);
      controller.select(camera);
      await controller.connect('home', 'password');
      expect(calls.single.length, 2);
      expect(controller.state.groupError, isTrue);
      expect(controller.state.groupSettled, isTrue);
    });
  });

  /// 허브(카메라+사육장 한 몸)는 BLE 광고 이름 `FB2_P4_CAM_HUB`(등록 뒤
  /// `_HUB_R_`)로 가린다. 종류는 카메라 그대로 두고 표시·기본 이름만 바꾼다.
  group('허브모듈 판별·기본 이름', () {
    DeviceAddCandidate named(String name) => DeviceAddCandidate(
        physicalId: 'physical-$name',
        kind: PairTargetKind.camera,
        name: name,
        rssi: -41);

    test('광고 이름 접두로 허브를 가리고, 종류는 카메라 그대로다', () {
      for (final name in ['FB2_P4_CAM_HUB_ab12', 'FB2_P4_CAM_HUB_R_ab12']) {
        expect(isHubAdvName(name), isTrue, reason: name);
        expect(named(name).isHub, isTrue, reason: name);
      }
      expect(isHubAdvName('FB2_P4_CAM_ab12'), isFalse);
      expect(named('FB2_P4_CAM_ab12').isHub, isFalse);
      expect(isHubAdvName(null), isFalse);
      expect(isHubAdvName('terra-iot'), isFalse);
      expect(device.isHub, isFalse);
      for (final name in [
        'FB2_P4_CAM_HUB_ab12',
        'FB2_P4_CAM_HUB_R_ab12',
        'FB2_P4_CAM_ab12'
      ]) {
        expect(PairTargetKind.camera.matchesAdvName(name), isTrue,
            reason: name);
        expect(PairTargetKind.device.matchesAdvName(name), isFalse,
            reason: name);
      }
    });

    test('기본 이름 접두 키는 사육장·카메라·허브모듈 셋이다', () {
      expect(deviceAddNamePrefixKey(device), 'device_add_device');
      expect(deviceAddNamePrefixKey(camera), 'device_add_camera');
      expect(deviceAddNamePrefixKey(named('FB2_P4_CAM_ab12')),
          'device_add_camera');
      expect(deviceAddNamePrefixKey(named('FB2_P4_CAM_HUB_ab12')),
          'management_kind_hub');
    });

    test('허브 후보는 주입한 허브모듈 접두 + 다음 번호로 등록한다', () async {
      controller.dispose();
      const prefixes = {
        'device_add_device': '사육장',
        'device_add_camera': '카메라',
        'management_kind_hub': '허브모듈',
      };
      final hub = named('FB2_P4_CAM_HUB_ab12');
      controller = DeviceAddFlowController(
          gateway: gateway,
          accountId: 'owner',
          isCurrent: () => active,
          token: () => 'jwt',
          namePrefix: (c) => prefixes[deviceAddNamePrefixKey(c)]!,
          names: () async => ['허브모듈 1', '카메라 1'],
          confirm: (kind, id) async => '${kind.name}-uuid',
          saveCredentials: (ssid, password) async {},
          readCredentials: () async => {},
          autoGroup: (owner, ids) async => 'group');
      controller.select(hub);
      await controller.connect('home', 'password');
      expect(controller.state.resultOf(PairTargetKind.camera)?.registeredName,
          '허브모듈 2');
    });
  });
}
