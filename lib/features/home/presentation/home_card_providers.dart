import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/config/feature_flags.dart';
import '../../../core/router/tab_branches.dart';
import '../../auth/presentation/auth_providers.dart';
import '../../my_cage/domain/actuator_state.dart';
import '../../my_cage/domain/terra_camera.dart';
import '../../my_cage/presentation/my_cage_providers.dart';
import '../../my_cage/presentation/supabase_module_providers.dart';
import '../data/home_card_order_store.dart';
import '../domain/enclosure_set.dart';
import '../domain/home_card.dart';
import '../domain/schedule_device.dart';
import 'cage_control_actions.dart' show mistLockProvider;
import 'control_pending.dart';
import 'home_control_providers.dart';
import 'home_set_providers.dart';

/// 카드 홈을 여는 사육 모듈 수의 상한. 기기마다 실시간 채널을 둘씩 써서 더 많으면
/// 지금 홈을 쓴다.
const kIntegratedHomeMaxModules = 30;

final homeCardOrderStoreProvider =
    Provider<HomeCardOrderStore>((_) => const HiveHomeCardOrderStore());

// ── 순서 ──────────────────────────────────────────────────────────────────────

/// 저장한 카드 순서(카드 id). 저장한 적이 없으면 비어 있다.
final homeCardOrderProvider =
    NotifierProvider<HomeCardOrder, List<String>>(HomeCardOrder.new);

class HomeCardOrder extends Notifier<List<String>> {
  @override
  List<String> build() {
    final userId = ref.watch(currentUserProvider.select((u) => u?.id));
    return userId == null
        ? const []
        : ref.watch(homeCardOrderStoreProvider).load(userId);
  }

  /// 화면에 보이는 순서 [ids]를 저장한다.
  void save(List<String> ids) {
    final userId = ref.read(currentUserProvider)?.id;
    if (userId == null) return;
    state = mergeCardOrder(ids, state);
    unawaited(ref.read(homeCardOrderStoreProvider).save(userId, state));
  }
}

/// 사육 모듈이 있는 사육장, 카드 홈의 순서로. 기본 사육장과 드롭다운은 이것이
/// 아니라 [homeDeviceSetsProvider]의 순서를 쓴다.
final orderedHomeSetsProvider = Provider<List<EnclosureSet>>((ref) =>
    applyHomeOrder(ref.watch(homeDeviceSetsProvider).valueOrNull ?? const [],
        ref.watch(homeCardOrderProvider), (s) => s.device?.id));

// ── 카드 ──────────────────────────────────────────────────────────────────────

/// 카드 목록, 저장한 순서로.
///
/// 한 번 읽은 뒤에는 다시 읽는 중이거나 실패해도 마지막 목록을 그대로 준다. 내용이
/// 같으면 다시 알리지 않는다 — 카메라 신호가 올 때마다 화면이 깜빡이지 않게.
/// 카메라 목록만 못 읽으면 사육장 카드만 있다.
final homeCardsProvider = Provider<AsyncValue<List<HomeCard>>>(
    (ref) => ref.watch(_homeCardsProvider));

final _homeCardsProvider =
    NotifierProvider<_HomeCards, AsyncValue<List<HomeCard>>>(_HomeCards.new);

class _HomeCards extends Notifier<AsyncValue<List<HomeCard>>> {
  String? _userId;
  bool _camerasRead = false;

  /// 이 계정으로 마지막에 만든 목록(기본 순서). 아직 못 읽었으면 null.
  List<HomeCard>? _cards;

  @override
  AsyncValue<List<HomeCard>> build() {
    final userId = ref.watch(currentUserProvider.select((u) => u?.id));
    if (userId != _userId) {
      // 새로 읽는 동안 provider들은 앞 계정의 값을 들고 있다. 그 값으로 그리면
      // 남의 사육장이 보인다.
      _userId = userId;
      _camerasRead = false;
      _cards = null;
    }
    final sets = ref.watch(homeDeviceSetsProvider);
    final groups = ref.watch(enclosureSetsProvider);
    final cameras = ref.watch(camerasProvider);
    final order = ref.watch(homeCardOrderProvider);
    _camerasRead |= _isFresh(cameras);

    // 다시 조립하는 동안은 기다린다. 새 카메라 목록과 옛 세트를 섞으면 그룹에 든
    // 카메라가 잠깐 따로 뜬다.
    final settled = _cards == null
        ? _isFresh(sets)
        : !sets.isLoading && !groups.isLoading && sets.hasValue;
    if (settled) {
      _cards = buildHomeCards(
          deviceSets: sets.requireValue,
          groups: groups.valueOrNull ?? const [],
          cameras: _camerasRead
              ? cameras.valueOrNull ?? const <TerraCamera>[]
              : const []);
    }
    if (_cards case final cards?) {
      return AsyncData(applyCardOrder(cards, order));
    }
    return sets.hasError && !sets.isLoading
        ? AsyncError(sets.error!, sets.stackTrace!)
        : const AsyncLoading();
  }

  /// 앞 계정의 값이나 실패가 아니라 지금 읽어 온 값인가.
  static bool _isFresh(AsyncValue<Object?> value) =>
      value is AsyncData && !value.isLoading;

  @override
  bool updateShouldNotify(AsyncValue<List<HomeCard>> previous,
      AsyncValue<List<HomeCard>> next) {
    if (previous is AsyncData && next is AsyncData) {
      return !listEquals(previous.requireValue, next.requireValue);
    }
    return previous != next;
  }
}

/// `/home`이 카드 홈인가 — 출시 스위치가 켜졌고 사육 모듈이 2대 이상
/// [kIntegratedHomeMaxModules]대 이하. 목록을 처음 읽기 전에는 false라 지금 홈의
/// 뼈대가 보인다.
final showsCardHomeProvider = Provider<bool>((ref) {
  if (!ref.watch(integratedControlProvider)) return false;
  final modules = ref
          .watch(homeCardsProvider)
          .valueOrNull
          ?.where((c) => c.device != null)
          .length ??
      0;
  return modules >= 2 && modules <= kIntegratedHomeMaxModules;
});

// ── 칩 필터 ───────────────────────────────────────────────────────────────────

/// 칩으로 고른 카드 id. 비어 있으면 전체.
final homeFilterProvider =
    NotifierProvider<HomeFilter, Set<String>>(HomeFilter.new);

class HomeFilter extends Notifier<Set<String>> {
  @override
  Set<String> build() {
    ref.watch(currentUserProvider.select((u) => u?.id));
    ref.listen(homeCardsProvider, (_, next) {
      final cards = next.valueOrNull;
      if (cards == null) return;
      final kept = state.intersection({for (final c in cards) c.id});
      if (kept.length != state.length) state = kept;
    });
    return const {};
  }

  void toggle(String id) => state =
      state.contains(id) ? state.difference({id}) : {...state, id};

  void showAll() => state = const {};
}

/// 칩 필터를 지난 카드.
final visibleHomeCardsProvider = Provider<List<HomeCard>>((ref) {
  final cards = ref.watch(homeCardsProvider).valueOrNull ?? const [];
  final filter = ref.watch(homeFilterProvider);
  return filter.isEmpty
      ? cards
      : [
          for (final c in cards)
            if (filter.contains(c.id)) c
        ];
});

// ── 라이브 ────────────────────────────────────────────────────────────────────

/// 지금 라이브를 켠 카드 id — 한 번에 하나다. 어느 카드인지는 화면이 스크롤 자리로
/// 정한다([IntegratedHomeView]).
final liveCardIdProvider = StateProvider.autoDispose<String?>((_) => null);

// ── 일괄 제어 시트 ────────────────────────────────────────────────────────────

/// 시트를 펼쳐 두었나. 앱을 켤 때마다 접힌 채 시작하고(2026-12-28 사용자 결정),
/// 켜 둔 동안에는 화면을 오가도 남는다.
final bulkDockExpandedProvider = StateProvider<bool>((_) => false);

/// 일괄 제어 타일의 개수 — [total]은 그 기능이 있는 사육장 수. 연결이 끊긴 사육장도
/// [total]에 들지만 켜짐으로 세지 않는다. 켜진 것은 없고 아직 모르는 사육장이 있으면
/// [checking]이다 — 모르면서 꺼졌다고 하지 않는다.
typedef BulkDockCount = ({int on, int total, bool checking});

/// 카드 홈에 늘 떠 있어 명령 이력을 읽지 않는다([bulkTargetsProvider]는 시트가
/// 열렸을 때만). 칩 필터도 보지 않는다.
final bulkDockCountProvider = Provider.autoDispose
    .family<BulkDockCount, ScheduleDevice>((ref, device) {
  var on = 0;
  var total = 0;
  var unknown = 0;
  for (final set in ref.watch(orderedHomeSetsProvider)) {
    final id = set.device?.id;
    if (id == null) continue;
    final mat = device == ScheduleDevice.cool;
    if (mat && !ref.watch(bulkMatCapableProvider(id))) continue;
    final state = ref.watch(telemetryStreamProvider(id).select((t) =>
        device == ScheduleDevice.mist
            ? t.valueOrNull?.relay
            : actuatorStateOf(t.valueOrNull, device)));
    if (state == ActuatorState.unavailable && !mat) continue;
    total++;
    final link = ref.watch(moduleLinkProvider(id));
    final reported = state == ActuatorState.on || state == ActuatorState.off;
    // 분무는 3초라 보고를 놓칠 수 있어, 카드처럼 방금 누른 것도 켜짐으로 센다.
    final misting = device == ScheduleDevice.mist &&
        ref.watch(mistLockProvider(id)).isLocked(clock.now());
    if (link == ModuleLink.online && (state == ActuatorState.on || misting)) {
      on++;
    }
    if (link == ModuleLink.unknown ||
        (link == ModuleLink.online && !reported)) {
      unknown++;
    }
  }
  return (on: on, total: total, checking: on == 0 && unknown > 0);
});

// ── 이동 ──────────────────────────────────────────────────────────────────────

/// 그 사육장의 기존 홈을 연다.
void openCageHome(WidgetRef ref, GoRouter router, String deviceId) {
  ref.read(selectedHomeDeviceIdProvider.notifier).state = deviceId;
  router.go(kHomeCagePath);
}

/// 카드를 눌렀을 때. 기존 홈은 사육 모듈이 있는 사육장만 그릴 수 있어, 카메라만
/// 있는 카드는 그 카메라를 고른 카메라 탭으로 간다(2026-12-29 사용자 결정).
void openHomeCard(WidgetRef ref, GoRouter router, HomeCard card) {
  if (card.device case final device?) {
    openCageHome(ref, router, device.id);
  } else {
    ref.read(selectedCrecamCameraProvider.notifier).state = card.id;
    router.go(kCameraTabPath);
  }
}
