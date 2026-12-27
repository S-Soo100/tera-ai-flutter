import 'device_management_controller.dart';
import 'package:uuid/uuid.dart';
import 'dart:async';
import 'dart:convert';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter/foundation.dart';
import '../../../core/supabase/supabase_provider.dart';
import '../../auth/presentation/auth_providers.dart';
import '../data/device_add_ble_adapter.dart';
import '../data/device_add_registration_repository.dart';
import '../data/device_wifi_name_store.dart';
import '../data/known_device_store.dart';
import '../data/wifi_credentials_store.dart';
import '../domain/device_add_flow.dart';
import '../domain/network_manage.dart';
import '../domain/pair_target_kind.dart';
import '../domain/redesign_management.dart';
import '../domain/wifi_access_point.dart';
import 'supabase_module_providers.dart';

final deviceAddAccountProvider = Provider<String?>(
    (ref) => ref.watch(currentUserProvider.select((u) => u?.id)));
final deviceAddGatewayFactoryProvider =
    Provider<DeviceAddGateway Function()>((ref) => DeviceAddBleAdapter.new);

/// 자동 묶기·완료 콜백은 `DeviceAddFlowRoute`의 안쪽 `ProviderScope`에서 바꿔
/// 끼운다. 그래서 둘 다 scope 대상(`dependencies`)으로 선언하고, 이를 읽는
/// [deviceAddFlowProvider]도 `dependencies`에 적는다 — 안 적으면 flow가 최상위
/// 컨테이너에 만들어져 아래 기본값(항상 실패)을 읽는다(2026-09-22 사고).
/// 블루투스 권한이 영구 거부됐을 때 — 화면이 [설정 열기]를 붙인다.
const kDeviceAddPermissionError = 'device_add_permission_denied';

final deviceAddAutoGroupProvider = Provider<DeviceAddAutoGroup>(
    (ref) =>
        (account, ids) async => throw StateError('Atomic grouping unavailable'),
    dependencies: const []);

/// 사육장(사육 모듈) 하나만 새로 등록됐을 때 부른다 — `DeviceAddFlowRoute`가
/// 안쪽 scope에서 바꿔 끼워 LCD를 그 기기 이름에 맞추라고 요청한다
/// (2026-12-18 결정 4). 등록 흐름은 이 결과를 기다리지 않는다. 기본값은
/// 아무것도 하지 않는다.
typedef DeviceAddSingleDeviceRegistered = void Function(
    String accountId, String deviceId);
final deviceAddSingleDeviceRegisteredProvider =
    Provider<DeviceAddSingleDeviceRegistered>((ref) => (account, id) {},
        dependencies: const []);
final knownDeviceStoreProvider =
    Provider<KnownDeviceStore>((ref) => const HiveKnownDeviceStore());
final deviceWifiNameStoreProvider =
    Provider<DeviceWifiNameStore>((ref) => const HiveDeviceWifiNameStore());

/// 기기 상세에 보일 Wi-Fi 이름 — 이 폰이 마지막에 붙인 이름, 모르면 null.
final deviceWifiNameProvider = StreamProvider.autoDispose
    .family<String?, (PairTargetKind, String)>((ref, key) {
  final account = ref.watch(deviceAddAccountProvider);
  if (account == null) return Stream.value(null);
  return ref.watch(deviceWifiNameStoreProvider).watch(account, key.$1, key.$2);
});
final deviceAddCompletedProvider =
    Provider<void Function()>((ref) => () {}, dependencies: const []);

/// [Wi-Fi 바꾸기]로 열었을 때의 대상 — `DeviceAddFlowRoute`가 안쪽 scope에서
/// 넣는다. null이면 일반 기기 추가다(2026-09-28).
final deviceAddWifiTargetProvider =
    Provider<WifiChangeTarget?>((ref) => null, dependencies: const []);

/// 네트워크 관리로 열었을 때의 요청 — `DeviceAddFlowRoute`가 안쪽 scope에서
/// 넣는다. null이면 네트워크 관리가 아니다(2026-11-19).
final deviceAddNetworkManageProvider =
    Provider<NetworkManageRequest?>((ref) => null, dependencies: const []);

/// 등록 확인(읽기 전용)·세션 계정 확인. 통합 테스트가 실제 Route·컨트롤러를
/// 그대로 두고 서버만 바꿔 끼울 수 있게 provider로 뺐다.
final deviceAddRegistrationProvider = Provider<DeviceAddRegistrationRepository>(
    (ref) =>
        DeviceAddRegistrationRepository(ref.watch(supabaseClientProvider)));
final deviceAddSessionUserProvider = Provider<String? Function()>((ref) {
  final auth = ref.watch(supabaseClientProvider).auth;
  return () => auth.currentUser?.id;
});
final deviceAddFlowProvider = StateNotifierProvider.autoDispose
    .family<DeviceAddFlowController, DeviceAddState, Object>((ref, key) {
  final account = ref.watch(deviceAddAccountProvider);
  final sessionUser = ref.watch(deviceAddSessionUserProvider);
  final registration = ref.watch(deviceAddRegistrationProvider);
  final credentials = WifiCredentialsStore();
  final group = ref.watch(deviceAddAutoGroupProvider);
  final completed = ref.watch(deviceAddCompletedProvider);
  final singleDevice = ref.watch(deviceAddSingleDeviceRegisteredProvider);
  final gatewayFactory = ref.watch(deviceAddGatewayFactoryProvider);
  final freshToken = ref.watch(freshAccessTokenProvider);
  final known = ref.watch(knownDeviceStoreProvider);
  final target = ref.watch(deviceAddWifiTargetProvider);
  final networkManage = ref.watch(deviceAddNetworkManageProvider);
  final wifiNames = ref.watch(deviceWifiNameStoreProvider);
  var active = true;
  ref.onDispose(() => active = false);
  return DeviceAddFlowController(
      gateway: gatewayFactory(),
      accountId: account ?? '',
      isCurrent: () => active && account != null && sessionUser() == account,
      // 등록 직전에 갱신한 토큰 — 만료 토큰이면 기기의 /devices/pair가 401.
      token: () async => await freshToken() ?? '',
      namePrefix: (candidate) => deviceAddNamePrefixKey(candidate).tr(),
      names: () => registration.names(account!),
      confirm: (kind, id) => registration.confirm(account!, kind, id),
      saveCredentials: (ssid, password) =>
          credentials.save(ssid, password, accountId: account!),
      readCredentials: () => credentials.readAll(accountId: account!),
      readRemember: () => credentials.readRemember(accountId: account!),
      saveRemember: (value) =>
          credentials.saveRemember(value, accountId: account!),
      autoGroup: group,
      completed: completed,
      singleDeviceRegistered: singleDevice,
      target: target,
      networkManage: networkManage,
      networkDevices: () => registration.networkDevices(account!),
      networkDevice: (kind, id) =>
          registration.networkDevice(account!, kind, id),
      rememberedId: (candidate) => known.load(account!, candidate),
      // 기억한 기기라도 이 계정에 행이 남아 있어야 Wi-Fi만 바꾼다.
      knownId: (candidate) async {
        final id = known.load(account!, candidate);
        if (id == null) return null;
        return await registration.owned(account, candidate.kind, id) == null
            ? null
            : id;
      },
      // 목록 '이미 등록됨' — 기억한 행이 이 계정에 해제 없이 남아 있을 때만.
      registered: (candidate) async {
        final id = known.load(account!, candidate);
        if (id == null) return false;
        return await registration.owned(account, candidate.kind, id) != null;
      },
      rememberId: (candidate, id) => known.save(account!, candidate, id),
      forgetId: (candidate) => known.forget(account!, candidate),
      owned: (kind, id) => registration.owned(account!, kind, id),
      rememberWifi: (kind, id, ssid) =>
          wifiNames.save(account!, kind, id, ssid),
      // "새 기기로 등록"이 대체한 옛 행 해제 — 서버 소프트 해제(REST).
      unlink: (kind, id) async {
        final repo = ref.read(redesignGroupRepositoryProvider);
        if (repo == null) return;
        await repo.unlink(
            ManagementKey(
                kind: kind == PairTargetKind.device
                    ? ManagementKind.device
                    : ManagementKind.camera,
                id: id),
            requestId: const Uuid().v4());
      });
}, dependencies: [
  deviceAddAutoGroupProvider,
  deviceAddCompletedProvider,
  deviceAddSingleDeviceRegisteredProvider,
  deviceAddWifiTargetProvider,
  deviceAddNetworkManageProvider
]);

class DeviceAddFlowController extends StateNotifier<DeviceAddState> {
  DeviceAddFlowController(
      {required DeviceAddGateway gateway,
      required String accountId,
      required bool Function() isCurrent,
      required FutureOr<String> Function() token,
      required String Function(DeviceAddCandidate) namePrefix,
      required Future<List<String>> Function() names,
      required Future<String?> Function(PairTargetKind, String) confirm,
      required Future<void> Function(String, String) saveCredentials,
      required Future<Map<String, String>> Function() readCredentials,
      required DeviceAddAutoGroup autoGroup,
      void Function()? completed,
      DeviceAddSingleDeviceRegistered? singleDeviceRegistered,
      WifiChangeTarget? target,
      NetworkManageRequest? networkManage,
      Future<List<OwnedNetworkDevice>> Function()? networkDevices,
      Future<OwnedNetworkDevice?> Function(PairTargetKind, String)?
          networkDevice,
      String? Function(DeviceAddCandidate)? rememberedId,
      Future<String?> Function(DeviceAddCandidate)? knownId,
      Future<bool> Function(DeviceAddCandidate)? registered,
      Future<void> Function(DeviceAddCandidate, String)? rememberId,
      Future<void> Function(DeviceAddCandidate)? forgetId,
      Future<OwnedDeviceRow?> Function(PairTargetKind, String)? owned,
      Future<void> Function(PairTargetKind, String)? unlink,
      Future<void> Function(PairTargetKind, String, String)? rememberWifi,
      Future<bool> Function()? readRemember,
      Future<void> Function(bool)? saveRemember,
      this.reconnectPoll = const Duration(seconds: 5),
      this.reconnectTimeout = const Duration(seconds: 90)})
      : assert(target == null || networkManage == null,
            'Wi-Fi 바꾸기 대상과 네트워크 관리는 함께 쓰지 않는다'),
        _target = target,
        _network = networkManage,
        _networkDevices = networkDevices,
        _networkDevice = networkDevice,
        _rememberedId = rememberedId,
        _known = knownId,
        _registered = registered,
        _rememberId = rememberId,
        _forgetId = forgetId,
        _owned = owned,
        _unlink = unlink,
        _rememberWifi = rememberWifi,
        _saveRemember = saveRemember,
        _gateway = gateway,
        _account = accountId,
        _isCurrent = isCurrent,
        _token = token,
        _names = names,
        _namePrefix = namePrefix,
        _confirm = confirm,
        _save = saveCredentials,
        _read = readCredentials,
        _group = autoGroup,
        _completed = completed,
        _singleDevice = singleDeviceRegistered,
        super(DeviceAddState(networkManage: networkManage != null)) {
    if (readRemember != null) unawaited(_loadRemember(readRemember));
    _scan = gateway.scanResults.listen((all) {
      if (!_active) return;
      if (_network != null) {
        _raw = List.unmodifiable(all);
        _rematch();
        return;
      }
      // Wi-Fi 바꾸기는 대상과 같은 종류만 보인다.
      final rows = [
        for (final c in all)
          if (_target == null || c.kind == _target.kind) c
      ];
      state = state.copyWith(candidates: List.unmodifiable(rows));
      for (final candidate in rows) {
        if (_checked.add(candidate.physicalId)) {
          unawaited(_checkRegistered(candidate));
        }
      }
    }, onError: (Object _) {
      if (_active) {
        state = state.copyWith(busy: false, errorKey: 'device_add_scan_error');
      }
    });
  }
  final DeviceAddGateway _gateway;
  final String _account;
  final bool Function() _isCurrent;
  final FutureOr<String> Function() _token;
  final String Function(DeviceAddCandidate) _namePrefix;
  final Future<List<String>> Function() _names;
  final Future<String?> Function(PairTargetKind, String) _confirm;
  final Future<void> Function(String, String) _save;
  final Future<Map<String, String>> Function() _read;
  final DeviceAddAutoGroup _group;
  final void Function()? _completed;
  final DeviceAddSingleDeviceRegistered? _singleDevice;

  @visibleForTesting
  DeviceAddAutoGroup get debugAutoGroup => _group;
  @visibleForTesting
  void Function()? get debugCompleted => _completed;

  /// [Wi-Fi 바꾸기]로 열었으면 그 대상 — 고른 기기에 등록 없이 Wi-Fi만 보내고
  /// 이 행의 last_seen_at으로 판정한다(2026-09-28).
  final WifiChangeTarget? _target;

  /// 대상의 서버 `hw_id` — 근처 기기 중 대상을 알아보는 힌트([bleMatchesHardware]).
  String? _targetHardware;

  /// 네트워크 관리로 열었으면 그 요청 — 같은 종류 여러 대, 등록 없이 Wi-Fi만
  /// 보내고 그 행의 서버 값으로 판정한다(2026-11-19).
  final NetworkManageRequest? _network;
  final Future<List<OwnedNetworkDevice>> Function()? _networkDevices;

  /// 행 하나만 다시 읽는다(보내기 직전 재확인·확인 중 폴링) — 목록 전체를
  /// 5초마다 기기 수만큼 읽지 않게(2026-11-19 리뷰). 없으면 목록에서 찾는다.
  final Future<OwnedNetworkDevice?> Function(PairTargetKind, String)?
      _networkDevice;

  /// 이 폰의 기억(`KnownDeviceStore`) — BLE 주소 → 행 id.
  final String? Function(DeviceAddCandidate)? _rememberedId;

  /// 네트워크 관리: 걸러지기 전 스캔 목록과 마지막으로 읽은 이 계정 기기 행.
  List<DeviceAddCandidate> _raw = const [];
  List<OwnedNetworkDevice>? _rows;

  /// 기기 목록 조회 세대 — [다시 스캔] 연타 때 늦게 온 앞 응답을 버린다.
  int _loadGen = 0;

  /// 미리 체크를 이미 한 행 id — 유저가 풀면 다시 고르지 않는다.
  final Set<String> _autoPicked = {};

  /// [다시 찾기]로 다시 고를 실패·미확인 기기의 행 id — 미리 체크 대상에 더한다.
  final Set<String> _retryRowIds = {};

  /// 유저가 직접 체크한 행 id — 다시 검색(빈 목록부터 다시 온다)으로 목록에서
  /// 잠깐 빠졌다 돌아와도 다시 체크한다. 직접 풀면 뺀다(2026-11-19 리뷰).
  final Set<String> _userPickedRowIds = {};

  /// 마지막으로 남긴 매칭 로그(BLE 주소 → `row|via`) — 바뀔 때만 찍는다.
  final Map<String, String> _matchLog = {};

  /// 이 폰이 등록해 둔 기기인지(BLE 주소 → 행 id). 있으면 JWT 없이
  /// Wi-Fi만 바꾼다 — 펌웨어는 JWT를 받을 때마다 새 행으로 등록한다
  /// (카메라 2026-09-21, 사육장 2026-09-28 [kWifiChangeDeviceEnabled]).
  final Future<String?> Function(DeviceAddCandidate)? _known;
  final Future<bool> Function(DeviceAddCandidate)? _registered;

  /// 등록 여부를 이미 물어본 BLE 주소 — 스캔 갱신마다 다시 묻지 않는다.
  final Set<String> _checked = {};
  final Future<void> Function(DeviceAddCandidate, String)? _rememberId;
  final Future<void> Function(DeviceAddCandidate)? _forgetId;
  final Future<OwnedDeviceRow?> Function(PairTargetKind, String)? _owned;
  final Future<void> Function(PairTargetKind, String)? _unlink;

  /// 붙인 Wi-Fi 이름을 기기별로 기억한다 — 기기 상세에 보인다. 서버는 모른다.
  final Future<void> Function(PairTargetKind, String, String)? _rememberWifi;

  Future<void> _saveWifi(PairTargetKind kind, String id, String ssid) async {
    try {
      await _rememberWifi?.call(kind, id, ssid);
    } catch (_) {/* 표시용일 뿐이다. */}
  }

  /// 카메라는 Wi-Fi를 받으면 재부팅한 뒤 서버에 붙는다(~20초). 사육장은
  /// 재부팅 없이 붙어 몇 초 안에 신호가 온다.
  final Duration reconnectPoll, reconnectTimeout;
  late final StreamSubscription<List<DeviceAddCandidate>> _scan;
  Timer? _scanTimer;
  bool get _active => mounted && _isCurrent();
  Future<void> scan() async {
    if (!_active || state.busy) return;
    state = state.copyWith(step: DeviceAddStep.scan, busy: true);
    if (_target != null && !_targetLoaded) {
      _targetLoaded = true;
      unawaited(_loadTarget());
    }
    if (_network != null) unawaited(_loadOwned());
    try {
      await _gateway.startScan();
      if (!_active) return;
      _scanTimer?.cancel();
      _scanTimer = Timer(const Duration(seconds: 15), () {
        if (_active && state.step == DeviceAddStep.scan) {
          state = state.copyWith(busy: false);
        }
      });
    } on DeviceAddScanException catch (e) {
      if (_active) {
        state = state.copyWith(
            busy: false,
            errorKey: switch (e.problem) {
              DeviceAddScanProblem.permission => kDeviceAddPermissionError,
              DeviceAddScanProblem.bluetoothOff => 'device_add_bluetooth_off',
            });
      }
    } catch (_) {
      if (_active) {
        state = state.copyWith(busy: false, errorKey: 'device_add_scan_error');
      }
    }
  }

  bool _targetLoaded = false;

  /// 대상 행이 아직 이 계정에 있는지 확인하고 `hw_id`를 읽는다. 해제됐으면
  /// Wi-Fi만 붙여도 목록에 안 보이니 막는다. 읽기 실패는 힌트만 잃는다.
  Future<void> _loadTarget() async {
    final target = _target!;
    final owned = _owned;
    if (owned == null) return;
    OwnedDeviceRow? row;
    try {
      row = await owned(target.kind, target.id);
    } catch (_) {
      _targetLoaded = false; // 다음 검색 때 다시 읽는다.
      return;
    }
    if (!_active) return;
    if (row == null) {
      state = state.copyWith(targetGone: true, selected: const {});
      return;
    }
    _targetHardware = row.hardwareId;
    for (final candidate in state.candidates) {
      _match(candidate);
    }
  }

  /// 대상 기기로 보이면 표시하고, 아직 아무것도 안 골랐으면 골라 둔다.
  void _match(DeviceAddCandidate candidate, {bool remembered = false}) {
    final target = _target;
    if (target == null ||
        !_active ||
        state.targetGone ||
        candidate.kind != target.kind) {
      return;
    }
    final hint = bleMatchesHardware(candidate, _targetHardware);
    // 실기기로 hw_id ↔ 블루투스 주소 관계를 확인하려는 기록(2026-09-28).
    // 릴리스 logcat에도 남으니 끝 4자리만 — 차이(0·2·…)를 보기엔 충분하다.
    debugPrint('[device-add] wifi-target ble=…${_tail(candidate.physicalId)} '
        'name=${candidate.name} hw=…${_tail(_targetHardware)} match=$hint '
        'remembered=$remembered');
    if (!hint && !remembered) return;
    if (state.matched.contains(candidate.physicalId)) return;
    state = state.copyWith(
        matched: Set.unmodifiable({...state.matched, candidate.physicalId}),
        selected: state.selected.isEmpty && state.step == DeviceAddStep.scan
            ? Map.unmodifiable({candidate.physicalId: candidate})
            : null);
  }

  static String _tail(String? value) {
    final hex = (value ?? '').replaceAll(':', '');
    return hex.length <= 4 ? hex : hex.substring(hex.length - 4);
  }

  void select(DeviceAddCandidate candidate) {
    if (_network != null) {
      _selectNetwork(candidate);
      return;
    }
    if (!_active ||
        state.targetGone ||
        state.resultOf(candidate.kind)?.canRetry == false) {
      return;
    }
    if (state.selected.containsKey(candidate.physicalId)) {
      state = state.copyWith(
          selected: Map.unmodifiable(
              {...state.selected}..remove(candidate.physicalId)));
    } else {
      state = state.copyWith(selected: _withSelected(candidate));
    }
  }

  Future<void> loadNetworks() async {
    if (!_active || state.selected.isEmpty) return;
    _scanTimer?.cancel();
    state = state.copyWith(step: DeviceAddStep.networks, busy: true);
    try {
      await _gateway.stopScan();
      if (!_active) return;
      final networks = _network != null
          ? await _networksFromStrongest()
          : await _gateway.networks(state.selected.values.first);
      if (_active) {
        state =
            state.copyWith(networks: List.unmodifiable(networks), busy: false);
      }
    } catch (_) {
      if (_active) {
        state =
            state.copyWith(busy: false, errorKey: 'device_add_network_error');
      }
    }
  }

  void chooseNetwork(String ssid) {
    if (_active) {
      state = state.copyWith(
          step: DeviceAddStep.credentials, ssid: ssid, busy: false);
    }
  }

  /// '비밀번호 기억하기' 마지막 선택 — 사용자가 직접 바꿨으면 늦게 온 값으로 덮지 않는다.
  final Future<void> Function(bool)? _saveRemember;
  bool _rememberTouched = false;

  Future<void> _loadRemember(Future<bool> Function() read) async {
    try {
      final value = await read();
      if (_active && !_rememberTouched) {
        state = state.copyWith(remember: value);
      }
    } catch (_) {/* 기본값(꺼짐) 유지 */}
  }

  void remember(bool value) {
    if (!_active) return;
    _rememberTouched = true;
    state = state.copyWith(remember: value);
    if (_saveRemember case final save?) unawaited(save(value));
  }

  void togglePassword() {
    if (_active) state = state.copyWith(showPassword: !state.showPassword);
  }

  Future<String?> savedPassword(String ssid) async {
    if (!_active) return null;
    final all = await _read();
    return _active ? all[ssid] : null;
  }

  Future<void> connect(String ssid, String password) async {
    if (!_active ||
        state.targetGone ||
        state.busy && state.step != DeviceAddStep.scan) {
      return;
    }
    if (ssid.isEmpty ||
        utf8.encode(ssid).length > 32 ||
        utf8.encode(password).length > 64 ||
        ssid.contains('\n') ||
        ssid.contains('\r') ||
        password.contains('\n') ||
        password.contains('\r')) {
      state = state.copyWith(errorKey: 'device_add_credentials_invalid');
      return;
    }
    if (_network != null) {
      await _connectNetwork(ssid, password);
      return;
    }
    final pending = state.selected.values
        .where((c) => state.resultOf(c.kind)?.canRetry != false)
        .toList()
      // 카메라부터 — 카메라는 켜진 뒤 3분만 검색·연결된다. 사육장(최대 약
      // 100초)을 먼저 하면 카메라 차례에 광고가 끝나 있기 쉬웠다(2026-09-25).
      ..sort((a, b) => a.kind == b.kind
          ? 0
          : a.kind == PairTargetKind.camera
              ? -1
              : 1);
    if (pending.isEmpty) return;
    final remember = state.remember;
    // 이번 연결의 묶기 판정을 새로 한다 — 합류 카드는 판정이 끝난 뒤에 뜬다.
    state = state.copyWith(
        step: DeviceAddStep.connecting,
        busy: true,
        ssid: ssid,
        groupSettled: false);
    try {
      final names = await _names();
      if (!_active) return;
      for (final candidate in pending) {
        if (!_active) return;
        state = state.copyWith(activePhysicalId: candidate.physicalId);
        final existing = await _existingId(candidate);
        if (!_active) return;
        if (existing != null) {
          await _updateWifi(candidate, existing, ssid, password, remember);
          continue;
        }
        final prefix = _namePrefix(candidate);
        final name = nextManagementName(prefix, names);
        names.add(name);
        final receipt = await _gateway.provision(candidate,
            ssid: ssid,
            password: password,
            name: name,
            jwt: await _token(),
            isCurrent: () => _active,
            onWifiConnected: () async {
              if (_active && remember) {
                try {
                  await _save(ssid, password);
                } catch (_) {
                  // Remembering is optional; do not discard a firmware ACK.
                }
              }
            });
        if (!_active) return;
        String? id;
        if (receipt.hardwareId case final hardware?) {
          try {
            id = await _confirm(candidate.kind, hardware);
          } catch (_) {/* Keep pending. */}
        }
        if (!_active) return;
        final result = DeviceAddResult(
            candidate: candidate,
            wifiConnected: receipt.wifiConnected,
            hardwareId: receipt.hardwareId,
            registeredId: id,
            registeredName: name,
            issue: id != null ? null : receipt.issue,
            issueDetail: id != null ? null : receipt.issueDetail,
            failure: id != null ? null : receipt.failure,
            outcome: id != null
                ? DeviceAddOutcome.registered
                : receipt.retrySafe
                    // CONNECT 전에 끝난 실패는 비밀번호 문제가 아니다 — 블루투스·
                    // 세션·기기 거절로 따로 밝힌다(2026-09-25).
                    ? (receipt.failure != null
                        ? DeviceAddOutcome.failed
                        : DeviceAddOutcome.wifiFailed)
                    : DeviceAddOutcome.registrationPending);
        state = state.copyWith(results: _withResult(result));
        if (id != null) {
          await _remember(candidate, id);
          await _saveWifi(candidate.kind, id, ssid);
          await _unlinkReplaced(candidate.kind, id);
          _completed?.call();
        }
      }
      if (!_active) return;
      state = state.copyWith(step: DeviceAddStep.results, busy: false);
      await groupConfirmed();
    } catch (_) {
      if (_active) {
        state = state.copyWith(
            step: DeviceAddStep.credentials,
            busy: false,
            errorKey: 'device_add_connection_error');
      }
    }
  }

  /// 반환값: 새로 등록이 확인된 기기가 있는가 — 없으면 화면이 "아직 확인되지
  /// 않았어요"를 알린다(전엔 눌러도 아무 반응이 없었다, 2026-09-25).
  Future<bool> recheckRegistration() async {
    if (!_active || state.busy) return false;
    var confirmed = false;
    state = state.copyWith(busy: true);
    final results = {...state.results};
    for (final entry in results.entries.toList()) {
      final result = entry.value;
      if (result.outcome != DeviceAddOutcome.registrationPending ||
          result.hardwareId == null) {
        continue;
      }
      try {
        final kind = result.candidate.kind;
        final id = await _confirm(kind, result.hardwareId!);
        if (!_active) return confirmed;
        if (id != null) {
          results[entry.key] = DeviceAddResult(
              candidate: result.candidate,
              outcome: DeviceAddOutcome.registered,
              registeredId: id,
              registeredName: result.registeredName,
              hardwareId: result.hardwareId,
              wifiConnected: result.wifiConnected);
          await _remember(result.candidate, id);
          await _saveWifi(kind, id, state.ssid);
          // "새 카메라로 등록"이 늦게 확인돼도 옛 행을 해제한다.
          await _unlinkReplaced(kind, id);
          _completed?.call();
          confirmed = true;
        }
      } catch (_) {/* Read failure cannot turn into a re-pair. */}
    }
    if (!_active) return confirmed;
    // 새로 확인된 기기가 있으면 묶기를 다시 판정한다(합류 카드도 그 뒤).
    state = state.copyWith(
        results: Map.unmodifiable(results),
        busy: false,
        groupSettled: confirmed ? false : null);
    await groupConfirmed();
    return confirmed;
  }

  /// 새로 등록한 기기를 묶는다. 어느 길로 끝나든 [DeviceAddState.groupSettled]를
  /// 참으로 둔다 — 합류 카드가 그 뒤에 판정한다.
  Future<void> groupConfirmed() async {
    if (!_active) return;
    // 네트워크 관리는 등록하지 않는다 — 묶을 새 기기가 없다.
    if (state.groupId != null || _network != null) {
      _settleGroup();
      return;
    }
    // 새로 등록한 기기끼리만 묶는다. Wi-Fi만 바꾼 카메라는 이미 제 사육
    // 환경이 있을 수 있어 자동으로 옮기지 않는다.
    final ids = <PairTargetKind, String>{
      for (final e in state.results.entries)
        if (e.value.outcome == DeviceAddOutcome.registered)
          if (e.value.registeredId case final id?) e.value.candidate.kind: id
    };
    // 카메라 하나뿐이면 허브일 수 있다 — 짝 사육장 행과 묶을지는 Route가
    // 판단하고, 짝이 없으면 null이 온다(2026-11-30). 사육장 하나는 부르지
    // 않는다(nano 흐름 그대로).
    final singleCamera =
        ids.length == 1 && ids.containsKey(PairTargetKind.camera);
    if (ids.length != 2 && !singleCamera) {
      // 사육장 하나뿐이면 묶지 않고, LCD를 그 기기 이름에 맞추라고 Route에
      // 알린다(2026-12-18). 판정 한 번에 한 번만 — 새로 확인된 기기 없이
      // 다시 판정할 때(groupSettled가 이미 참) 또 부르지 않는다.
      if (!state.groupSettled && ids.length == 1) {
        if (ids[PairTargetKind.device] case final id?) {
          try {
            _singleDevice?.call(_account, id);
          } catch (_) {/* LCD 맞추기는 등록 결과를 바꾸지 않는다. */}
        }
      }
      _settleGroup();
      return;
    }
    // BLE 이름으로 확실한 통합 모듈은 서버가 PAIR_OK 전에 짝을 이어 두므로 못
    // 묶으면 실패다. 그룹이 없으면 도마뱀 연결 후보에서 빠지니 조용히 넘기지
    // 않고 [다시 묶기]를 띄운다(2026-12-27).
    final hub = state.results.values.any((r) =>
        r.outcome == DeviceAddOutcome.registered && r.candidate.isHub);
    state = state.copyWith(busy: true, groupError: false);
    try {
      final groupId = await _group(_account, Map.unmodifiable(ids));
      if (_active) {
        state = state.copyWith(
            groupId: groupId,
            busy: false,
            groupError: hub && groupId == null,
            groupSettled: true);
      }
    } catch (_) {
      // 통합 모듈이 아닌 카메라 하나의 실패는 '다시 묶기'를 띄우지 않는다 —
      // 단독 카메라 결과 화면(이어 추가·기존 연결)이 그대로 남는다.
      if (_active) {
        state = state.copyWith(
            busy: false, groupError: hub || !singleCamera, groupSettled: true);
      }
    }
  }

  void _settleGroup() {
    if (_active && !state.groupSettled) {
      state = state.copyWith(groupSettled: true);
    }
  }

  /// 등록한 기기를 기억한다 — 다음 연결은 Wi-Fi 변경이 된다(사육장은
  /// [kWifiChangeDeviceEnabled]일 때만, 아니면 목록 '이미 등록됨' 표시에만).
  Future<void> _remember(DeviceAddCandidate candidate, String id) async {
    if (_active) {
      state = state.copyWith(
          registered:
              Set.unmodifiable({...state.registered, candidate.physicalId}));
    }
    try {
      await _rememberId?.call(candidate, id);
    } catch (_) {/* 못 기억하면 다음에 한 번 더 등록될 뿐이다. */}
  }

  Future<void> _checkRegistered(DeviceAddCandidate candidate) async {
    if (_target case final target?) {
      _match(candidate);
      try {
        if (await _known?.call(candidate) == target.id) {
          _match(candidate, remembered: true);
        }
      } catch (_) {/* 못 알아보면 유저가 고른다. */}
      return;
    }
    final check = _registered;
    if (check == null) return;
    bool yes;
    try {
      yes = await check(candidate);
    } catch (_) {
      _checked.remove(candidate.physicalId); // 다음 스캔 때 다시 묻는다.
      return;
    }
    if (!yes || !_active) return;
    state = state.copyWith(
        registered:
            Set.unmodifiable({...state.registered, candidate.physicalId}));
  }

  /// 등록된 기기면 그 행 id — 새 등록 없이 Wi-Fi만 보낸다. "새 기기로 등록"을
  /// 고른 종류([_replacing])는 등록한다.
  Future<String?> _existingId(DeviceAddCandidate candidate) async {
    if (_network != null) return state.owned[candidate.physicalId]?.device.id;
    if (_replacing.containsKey(candidate.kind)) return null;
    if (_target case final target? when target.kind == candidate.kind) {
      return target.id;
    }
    if (!supportsWifiChange(candidate.kind)) return null;
    try {
      return await _known?.call(candidate);
    } catch (_) {
      return null; // 판별 불가 → 지금까지처럼 등록한다.
    }
  }

  /// [network]: 네트워크 관리에서 보내기 직전 재확인한 그 행의 기준값과
  /// 알아본 방법. 있으면 `owned()` 대신 `networkDevices()`로 판정한다.
  Future<void> _updateWifi(DeviceAddCandidate candidate, String id, String ssid,
      String password, bool remember,
      {_NetworkBaseline? network}) async {
    final receipt = await _gateway.provision(candidate,
        ssid: ssid,
        password: password,
        name: '',
        jwt: '',
        wifiOnly: true,
        isCurrent: () => _active,
        onWifiConnected: () async {
          if (_active && remember) {
            try {
              await _save(ssid, password);
            } catch (_) {/* optional */}
          }
        });
    if (!_active) return;
    // BLE 회신은 힌트일 뿐, 최종 판정은 서버 last_seen_at이다(2026-09-24):
    // 카메라는 Wi-Fi에 붙으면 재부팅하며 BLE를 끊어 WIFI_OK가 유실되기 쉬웠고,
    // 실제론 붙은 카메라를 '연결 실패'로 표시했다(사육장+카메라 동시 등록 사고).
    // 단 기기가 WIFI_FAIL로 실패를 확정했거나 CONNECT가 가기도 전에 끊겼으면
    // 서버 감시가 오히려 오판한다(옛 Wi-Fi 하트비트가 계속 온다) — 즉시 실패.
    // last_seen_at을 볼 수 없을 때도 예전처럼 즉시 실패.
    final owned = _owned;
    final probe = (network != null ? _networkDevices != null : owned != null) &&
        receipt.worthWatching;
    final result = receipt.wifiConnected || probe
        ? DeviceAddResult(
            candidate: candidate,
            outcome: DeviceAddOutcome.wifiUpdated,
            registeredId: id,
            wifiConnected: receipt.wifiConnected,
            reconnect: probe ? CameraReconnect.waiting : null)
        : DeviceAddResult(
            candidate: candidate,
            outcome: receipt.failure != null
                ? DeviceAddOutcome.failed
                : DeviceAddOutcome.wifiFailed,
            failure: receipt.failure);
    state = state.copyWith(
        results: network != null ? _putResult(result) : _withResult(result));
    if (receipt.wifiConnected) _completed?.call();
    // 서버로 확인할 수 없으면 BLE 성공으로 기억한다. 확인할 수 있으면 그 행
    // 신호가 온 뒤에 — 다른 기기를 골랐을 수 있다(Wi-Fi 바꾸기).
    if (receipt.wifiConnected && !probe) {
      await _saveWifi(candidate.kind, id, ssid);
    }
    if (result.reconnect == CameraReconnect.waiting) {
      // 기준값은 영수증 '뒤'에 읽는다 — BLE 세션 중 옛 Wi-Fi로 보낸 하트비트가
      // 새 Wi-Fi 접속으로 읽히면 안 된다. 폰 시계와 서버 시계가 어긋나도
      // '기준값보다 새로운 last_seen_at'은 흔들리지 않는다. 기준값을 못 읽으면
      // 영수증 시각(폰 시계)으로 대신한다.
      final since = DateTime.now();
      DateTime? baseline;
      var baselineKnown = false;
      var wasOnline = true; // 모르면 온라인으로 본다(보수적으로).
      if (network != null) {
        // 온라인·가동 시간은 보내기 직전 값(재부팅 전), 마지막 접속 기준만 여기서.
        wasOnline = network.wasOnline;
        try {
          baseline = (await _networkRow(candidate.kind, id))?.lastSeen;
          baselineKnown = true;
        } catch (_) {/* 아래 폴백 */}
      } else {
        try {
          final row = await owned!(candidate.kind, id);
          baseline = row?.lastSeen;
          wasOnline = row?.isOnline != false;
          baselineKnown = true;
        } catch (_) {/* 아래 폴백 */}
      }
      if (!_active) return;
      // 대상이 원래 Wi-Fi로 온라인이면 새 하트비트는 옛 접속에서도 온다 —
      // 목록에서 알아본 기기(이 폰의 기억·hw_id)를 골랐을 때만 그 신호를 이
      // 기기의 새 접속으로 믿는다. 일반 기기 추가의 Wi-Fi 변경은 기억한 기기다.
      // 네트워크 관리(사용자 결정 6): 기억으로 알아봤거나 원래 오프라인이면 믿는다.
      // 카메라는 폴링에서 가동 시간이 줄었으면(재부팅) 추가로 믿는다.
      final trusted = network != null
          ? network.via == NetworkMatchVia.memory || !wasOnline
          : _target == null ||
              state.matched.contains(candidate.physicalId) ||
              !wasOnline;
      unawaited(_watchReconnect(candidate, id,
          ssid: ssid,
          trusted: trusted,
          since: since,
          baseline: baseline,
          baselineKnown: baselineKnown,
          network: network));
    }
  }

  /// Wi-Fi를 바꾼 기기가 기존 행으로 다시 붙는지 last_seen_at으로 본다.
  /// [baselineKnown]이면 [baseline]보다 새로운 값만, 아니면 [since] 이후 값을 접속으로.
  Future<void> _watchReconnect(DeviceAddCandidate candidate, String id,
      {required String ssid,
      required bool trusted,
      required DateTime since,
      required DateTime? baseline,
      required bool baselineKnown,
      _NetworkBaseline? network}) async {
    final owned = _owned;
    final networkDevices = _networkDevices;
    if (network != null ? networkDevices == null : owned == null) return;
    final kind = candidate.kind;
    final key = candidate.physicalId;
    bool isNew(DateTime seen) => baselineKnown
        ? (baseline == null || seen.isAfter(baseline))
        : seen.isAfter(since);
    final deadline = DateTime.now().add(reconnectTimeout);
    while (true) {
      await Future<void>.delayed(reconnectPoll);
      if (!_active) return;
      final current = state.results[key];
      if (current?.registeredId != id ||
          current?.reconnect != CameraReconnect.waiting) {
        return;
      }
      DateTime? seen;
      var rebooted = false;
      try {
        if (network != null) {
          final row = await _networkRow(kind, id);
          seen = row?.lastSeen;
          rebooted = kind == PairTargetKind.camera &&
              _uptimeDropped(network.uptimeBefore, row?.uptimeSeconds);
        } else {
          seen = (await owned!(kind, id))?.lastSeen;
        }
      } catch (_) {/* 다음 주기에 다시 본다. */}
      if (!_active) return;
      final online = seen != null && isNew(seen);
      final believed = trusted || (online && rebooted);
      final expired = !DateTime.now().isBefore(deadline);
      if (!online && !expired) continue;
      final latest = state.results[key];
      if (latest?.registeredId != id) return;
      state = state.copyWith(
          results: Map.unmodifiable({
        ...state.results,
        key: latest!.withReconnect(
            online ? CameraReconnect.online : CameraReconnect.missing,
            unverified: online && !believed)
      }));
      // BLE 성공 없이 서버로만 확인된 경우 — 지금이 연결 완료 시점이다.
      if (online && !latest.wifiConnected) _completed?.call();
      // 서버가 그 행으로 확인했으니 이 BLE 주소는 그 기기다 — 다음부턴 목록에서
      // 바로 알아본다(다른 폰에서 등록한 기기를 Wi-Fi 바꾸기로 고른 경우).
      // 확인할 수 없으면 기억하지 않는다 — 다른 기기를 대상으로 기억하면 그
      // 기기의 다음 등록이 Wi-Fi 변경으로 새어 영영 등록되지 않는다.
      if (online && believed) {
        await _remember(candidate, id);
        await _saveWifi(kind, id, ssid);
      }
      return;
    }
  }

  /// 고른다 — 기기 추가는 종류별 1대라 같은 종류의 다른 선택을 그 자리에서
  /// 바꾼다. 키가 종류이던 때와 같은 순서다(Wi-Fi 목록은 첫 선택 기기로 받는다).
  Map<String, DeviceAddCandidate> _withSelected(DeviceAddCandidate candidate) {
    final next = <String, DeviceAddCandidate>{};
    var placed = false;
    for (final e in state.selected.entries) {
      if (e.value.kind != candidate.kind) {
        next[e.key] = e.value;
      } else if (!placed) {
        next[candidate.physicalId] = candidate;
        placed = true;
      }
    }
    if (!placed) next[candidate.physicalId] = candidate;
    return Map.unmodifiable(next);
  }

  /// 결과를 넣는다 — 기기 추가는 종류별 1개라 같은 종류의 앞 결과(다시 시도 전
  /// 실패 등)를 그 자리에서 바꾼다. 키가 종류이던 때(~2026-11-19)와 같은 동작·
  /// 같은 순서다(결과 목록은 이 순서로 그린다).
  Map<String, DeviceAddResult> _withResult(DeviceAddResult result) {
    final kind = result.candidate.kind;
    final next = <String, DeviceAddResult>{};
    var placed = false;
    for (final e in state.results.entries) {
      if (e.value.candidate.kind != kind) {
        next[e.key] = e.value;
      } else if (!placed) {
        next[result.candidate.physicalId] = result;
        placed = true;
      }
    }
    if (!placed) next[result.candidate.physicalId] = result;
    return Map.unmodifiable(next);
  }

  /// "새 카메라로 등록"이 대체하는 옛 카메라 행 — 새 등록이 **성공한 뒤** 해제한다.
  /// 전엔 해제하지 않아 옛 행이 그룹·영상을 쥔 채 오프라인 유령으로 남고, 새
  /// 카메라는 그룹 밖에 생겼다(2026-09-25 점검). 먼저 해제하면 새 등록이 실패할
  /// 때 카메라가 아예 사라진다.
  final Map<PairTargetKind, String> _replacing = {};

  Future<void> _unlinkReplaced(PairTargetKind kind, String newId) async {
    final old = _replacing.remove(kind);
    final unlink = _unlink;
    if (old == null || old == newId || unlink == null) return;
    try {
      await unlink(kind, old);
    } catch (_) {
      // 못 풀면 기기 관리에서 지울 수 있다 — 새 등록을 되돌리지 않는다.
    }
  }

  /// 저장값이 지워진 카메라처럼 Wi-Fi 변경으로는 안 붙는 경우 — 기억을 지우고
  /// 다음 연결에서 새로 등록한다. 옛 행은 새 등록 성공 뒤 해제한다.
  Future<void> registerAsNew(String physicalId) async {
    // 네트워크 관리는 등록하지 않는다(Global Constraints) — 버튼도 없다.
    if (_network != null) return;
    final result = state.results[physicalId];
    if (!_active || state.busy || result == null) return;
    final kind = result.candidate.kind;
    if (result.registeredId case final old?) _replacing[kind] = old;
    try {
      await _forgetId?.call(result.candidate);
    } catch (_) {/* 기억이 남으면 다시 Wi-Fi만 바꾸게 된다. */}
    if (!_active) return;
    final results = {...state.results}..remove(physicalId);
    state = state.copyWith(
        registered: Set.unmodifiable(
            {...state.registered}..remove(result.candidate.physicalId)),
        results: Map.unmodifiable(results),
        selected: _withSelected(result.candidate));
  }

  Future<void> continueAdding() async {
    if (!_active || state.busy) return;
    if (_network != null) {
      await _retryNetwork();
      return;
    }
    // Wi-Fi 바꾸기의 [다시 찾기] — 알아본 대상 기기는 처음처럼 골라 둔다.
    final matched = _target == null
        ? null
        : state.candidates
            .where((c) => state.matched.contains(c.physicalId))
            .firstOrNull;
    state = state.copyWith(
        selected: matched == null
            ? const {}
            : Map.unmodifiable({matched.physicalId: matched}),
        step: DeviceAddStep.scan,
        networks: const []);
    await scan();
  }

  // ── 네트워크 관리 모드(2026-11-19) ─────────────────────────────────────

  /// 이 계정 기기 목록을 다시 읽는다 — 최신 세대 응답만 반영한다.
  Future<void> _loadOwned() async {
    final load = _networkDevices;
    if (load == null) return;
    final gen = ++_loadGen;
    try {
      final rows = await load();
      if (!_active || gen != _loadGen) return;
      _rows = List.unmodifiable(rows);
      state = state.copyWith(ownedLoadFailed: false);
      _rematch();
    } catch (_) {
      if (_active && gen == _loadGen) {
        state = state.copyWith(ownedLoadFailed: true);
      }
    }
  }

  /// 스캔 목록을 이 계정 기기 행에 다시 맞추고, 빠진 후보는 선택에서 빼고,
  /// scan 단계면 미리 체크할 행을 고른다.
  void _rematch() {
    if (!_active) return;
    final rows = _rows ?? const <OwnedNetworkDevice>[];
    final remembered = <String, String>{};
    for (final c in _raw) {
      try {
        if (_rememberedId?.call(c) case final id?) {
          remembered[c.physicalId] = id;
        }
      } catch (_) {/* 기억을 못 읽으면 hw_id로만 알아본다. */}
    }
    final matches = matchOwnedDevices(_raw, rows, remembered);
    final owned = <String, NetworkMatch>{
      for (final e in matches.entries)
        if (supportsWifiChange(e.value.device.kind)) e.key: e.value
    };
    _logMatches(owned);
    final candidates = [
      for (final c in _raw)
        if (owned.containsKey(c.physicalId)) c
    ];
    final selected = <String, DeviceAddCandidate>{
      for (final e in state.selected.entries)
        if (owned.containsKey(e.key)) e.key: e.value
    };
    // 골라 둔 기기가 목록에서 빠지면(광고가 잠깐 끊김) 다시 잡혔을 때 미리
    // 체크할 수 있게 한다. 유저가 직접 푼 것은 select()로 오므로 여기 없다.
    for (final key in state.selected.keys) {
      if (owned.containsKey(key)) continue;
      if (state.owned[key]?.device.id case final rowId?) {
        _autoPicked.remove(rowId);
      }
    }
    if (state.step == DeviceAddStep.scan) {
      for (final rowId in {
        ..._network!.preferredIds,
        ..._retryRowIds,
        ..._userPickedRowIds
      }) {
        if (_autoPicked.contains(rowId)) continue;
        for (final c in candidates) {
          if (owned[c.physicalId]!.device.id != rowId) continue;
          if (state.results[c.physicalId]?.canRetry == false) break;
          selected[c.physicalId] = c;
          _autoPicked.add(rowId);
          break;
        }
      }
    }
    state = state.copyWith(
        candidates: List.unmodifiable(candidates),
        owned: Map.unmodifiable(owned),
        selected: Map.unmodifiable(selected));
  }

  /// 실기기에서 알아보기가 맞는지 보려는 기록 — 결과가 바뀔 때만(스캔 갱신마다
  /// 찍지 않는다). 릴리스 logcat에도 남으니 행 id는 끝 4자리만.
  void _logMatches(Map<String, NetworkMatch> owned) {
    for (final c in _raw) {
      final m = owned[c.physicalId];
      final sig = m == null ? 'none' : '${m.device.id}|${m.via.name}';
      if (_matchLog[c.physicalId] == sig) continue;
      _matchLog[c.physicalId] = sig;
      debugPrint(
          '[device-add] network-match name=${c.name} kind=${c.kind.name} '
          'row=…${_tail(m?.device.id)} via=${m?.via.name ?? 'none'}');
    }
  }

  /// 같은 종류 제한 없이 BLE 주소로만 넣고 뺀다. 알아보지 못한 기기·이미 끝난
  /// 기기는 고르지 않는다.
  void _selectNetwork(DeviceAddCandidate candidate) {
    final key = candidate.physicalId;
    if (!_active ||
        !state.owned.containsKey(key) ||
        state.results[key]?.canRetry == false) {
      return;
    }
    final next = {...state.selected};
    final rowId = state.owned[key]!.device.id;
    if (next.remove(key) == null) {
      next[key] = candidate;
      _userPickedRowIds.add(rowId);
    } else {
      _userPickedRowIds.remove(rowId);
      // 미리 체크 대상이어도 유저가 푼 것은 다시 고르지 않는다.
      _autoPicked.add(rowId);
    }
    state = state.copyWith(selected: Map.unmodifiable(next));
  }

  /// 고른 기기 중 BLE 신호가 가장 센 기기로 Wi-Fi 목록을 받는다. 실패하면 다음
  /// 기기, 모두 실패하면 마지막 오류를 그대로 던진다(기존 오류 안내·직접 입력).
  Future<List<WifiAccessPoint>> _networksFromStrongest() async {
    final order = state.selected.values.toList()
      ..sort((a, b) => b.rssi.compareTo(a.rssi));
    Object? last;
    for (final candidate in order) {
      if (!_active) break;
      try {
        return await _gateway.networks(candidate);
      } catch (e) {
        last = e;
      }
    }
    throw last ?? StateError('no device');
  }

  /// 이 계정 기기 목록을 다시 읽어 그 행을 찾는다. 해제·대체됐으면 null.
  Future<OwnedNetworkDevice?> _networkRow(
      PairTargetKind kind, String id) async {
    if (_networkDevice case final one?) return one(kind, id);
    final rows = await _networkDevices!();
    return rows.where((r) => r.kind == kind && r.id == id).firstOrNull;
  }

  /// 카메라는 Wi-Fi를 받으면 재부팅한다 — 가동 시간이 보내기 직전보다 줄었으면
  /// 새 접속의 증거다(사용자 결정 6). 리셋 사유는 보지 않는다: BLE 재설정은
  /// `SW:ble_reprov`라 `SysHealth.rebootedSince`(`SW:mqtt_reboot` 검사)는 늘
  /// 거짓이다(2026-11-19 정정). 둘 중 하나라도 모르면 증거가 아니다.
  static bool _uptimeDropped(int? before, int? now) =>
      before != null && now != null && now < before;

  /// 결과를 BLE 주소로만 넣는다 — 같은 종류 여러 대의 결과가 모두 남는다.
  Map<String, DeviceAddResult> _putResult(DeviceAddResult result) =>
      Map.unmodifiable({...state.results, result.candidate.physicalId: result});

  /// 고른 기기 전부에 Wi-Fi만 보낸다 — 카메라 먼저(같은 종류는 고른 순서).
  /// 기기마다 보내기 직전 그 행을 다시 읽어 기준값을 잡고, 사라졌거나 못 읽었으면
  /// 그 기기만 실패로 두고 다음 기기로 간다. 등록(JWT·NAME·UNPAIR)은 하지 않는다.
  Future<void> _connectNetwork(String ssid, String password) async {
    final ready = [
      for (final c in state.selected.values)
        if (state.results[c.physicalId]?.canRetry != false) c
    ];
    final pending = [
      ...ready.where((c) => c.kind == PairTargetKind.camera),
      ...ready.where((c) => c.kind != PairTargetKind.camera),
    ];
    if (pending.isEmpty) return;
    final remember = state.remember;
    state = state.copyWith(
        step: DeviceAddStep.connecting,
        busy: true,
        ssid: ssid,
        connectingIndex: 0,
        connectingTotal: pending.length);
    try {
      for (var i = 0; i < pending.length; i++) {
        if (!_active) return;
        final candidate = pending[i];
        state = state.copyWith(
            activePhysicalId: candidate.physicalId, connectingIndex: i + 1);
        final match = state.owned[candidate.physicalId];
        final id = match?.device.id;
        OwnedNetworkDevice? row;
        DeviceProvisionFailure? failure;
        if (match == null || id == null) {
          failure = DeviceProvisionFailure.notOwned;
        } else {
          try {
            row = await _networkRow(candidate.kind, id);
            if (row == null) failure = DeviceProvisionFailure.notOwned;
          } catch (_) {
            failure = DeviceProvisionFailure.notChecked;
          }
        }
        if (!_active) return;
        if (failure != null || row == null || match == null || id == null) {
          state = state.copyWith(
              results: _putResult(DeviceAddResult(
                  candidate: candidate,
                  outcome: DeviceAddOutcome.failed,
                  failure: failure ?? DeviceProvisionFailure.notOwned)));
          continue;
        }
        try {
          await _updateWifi(candidate, id, ssid, password, remember, network: (
            via: match.via,
            wasOnline: row.isOnline != false,
            uptimeBefore: row.uptimeSeconds
          ));
        } catch (e) {
          // 이 기기만 실패로 두고 다음 기기로 간다 — 앞 기기 결과(확인 중 포함)를
          // 버리고 비밀번호 화면으로 돌아가지 않는다(2026-11-19 리뷰).
          debugPrint('[device-add] network-send failed '
              'row=…${_tail(id)} $e');
          if (!_active) return;
          state = state.copyWith(
              results: _putResult(DeviceAddResult(
                  candidate: candidate, outcome: DeviceAddOutcome.failed)));
        }
      }
      if (!_active) return;
      // 네트워크 관리는 묶을 새 기기가 없어 묶기 판정이 바로 끝난다 — 결과
      // 화면 후처리는 groupSettled를 기다린다(2026-12-03 리뷰).
      state = state.copyWith(
          step: DeviceAddStep.results,
          busy: false,
          connectingIndex: 0,
          connectingTotal: 0,
          groupSettled: true);
    } catch (_) {
      if (_active) {
        state = state.copyWith(
            step: DeviceAddStep.credentials,
            busy: false,
            connectingIndex: 0,
            connectingTotal: 0,
            errorKey: 'device_add_connection_error');
      }
    }
  }

  /// [다시 찾기] — 새 접속이 확인된 결과만 남기고 실패·확인 못 함 결과를 지운다
  /// (미확인은 `canRetry == false`라 지우지 않으면 다시 못 고른다). 그 기기를
  /// 다시 체크해 두고 미리 체크 기록에서도 빼서 늦게 잡혀도 다시 고른다.
  Future<void> _retryNetwork() async {
    final kept = <String, DeviceAddResult>{};
    final again = <String, DeviceAddCandidate>{};
    for (final e in state.results.entries) {
      final r = e.value;
      if (r.reconnect == CameraReconnect.online && !r.unverified) {
        kept[e.key] = r;
        continue;
      }
      final rowId = r.registeredId ?? state.owned[e.key]?.device.id;
      if (rowId != null) {
        _autoPicked.remove(rowId);
        // 재검색에서 늦게 다시 잡혀도 미리 체크한다(지금 목록에 없을 수 있다).
        _retryRowIds.add(rowId);
      }
      final candidate =
          state.candidates.where((c) => c.physicalId == e.key).firstOrNull;
      if (candidate != null) again[e.key] = candidate;
    }
    state = state.copyWith(
        results: Map.unmodifiable(kept),
        selected: Map.unmodifiable(again),
        step: DeviceAddStep.scan,
        networks: const []);
    await scan();
  }

  @override
  void dispose() {
    _scanTimer?.cancel();
    unawaited(_scan.cancel());
    unawaited(_gateway.dispose());
    super.dispose();
  }
}

/// 네트워크 관리에서 보내기 직전 재확인한 행의 기준값. 마지막 접속 시각은 여기
/// 없다 — BLE 응답 뒤에 다시 읽는다(옛 Wi-Fi 접속을 새 접속으로 읽지 않게).
typedef _NetworkBaseline = ({
  NetworkMatchVia via,
  bool wasOnline,
  int? uptimeBefore
});
