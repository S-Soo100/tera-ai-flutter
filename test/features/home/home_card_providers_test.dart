// 카드 홈의 목록·순서·필터와 이것을 쓰는 곳(일괄 대상). 서버·기기로는 아무것도
// 나가지 않는다.
import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:vivanaut/core/config/feature_flags.dart';
import 'package:vivanaut/features/auth/presentation/auth_providers.dart';
import 'package:vivanaut/features/home/data/home_card_order_store.dart';
import 'package:vivanaut/features/home/data/home_selection_store.dart';
import 'package:vivanaut/features/home/domain/home_card.dart';
import 'package:vivanaut/features/home/domain/schedule_device.dart';
import 'package:vivanaut/features/home/presentation/home_card_providers.dart';
import 'package:vivanaut/features/home/presentation/home_control_providers.dart';
import 'package:vivanaut/features/home/presentation/home_set_providers.dart';
import 'package:vivanaut/features/home/presentation/widgets/control/schedule_list_parts.dart';
import 'package:vivanaut/features/my_cage/domain/device.dart';
import 'package:vivanaut/features/my_cage/domain/enclosure.dart';
import 'package:vivanaut/features/my_cage/domain/terra_camera.dart';
import 'package:vivanaut/features/my_cage/presentation/my_cage_providers.dart';
import 'package:vivanaut/features/my_cage/presentation/supabase_module_providers.dart';
import 'package:vivanaut/features/my_pets/presentation/my_pets_providers.dart';

import '../notification/notification_repository_test.dart'
    show notificationUser;
import 'control/bulk_sheet_fixtures.dart';
import 'home_card_fixtures.dart';

/// 계정별 목록을 서버처럼 돌려주는 세계. 세트 조립(enclosureSets·homeDeviceSets)은
/// 진짜를 지난다.
class _Account {
  List<Device> devices = [];
  List<Enclosure> groups = [];
  List<TerraCamera> cameras = [];
}

class _World {
  _World({this.on = true, MemoryOrderStore? store})
      : store = store ?? MemoryOrderStore() {
    addTearDown(() => container.dispose());
  }

  final bool on;
  final MemoryOrderStore store;
  final accounts = <String?, _Account>{};
  final _user = StateProvider<String?>((_) => 'a');
  final _tick = StateProvider<int>((_) => 0);
  final _cameras = StreamController<List<TerraCamera>>.broadcast();
  bool camerasFail = false;
  bool devicesFail = false;
  Completer<void>? devicesGate;

  _Account get a => accounts.putIfAbsent('a', _Account.new);
  _Account get b => accounts.putIfAbsent('b', _Account.new);

  late final container = ProviderContainer(overrides: [
    integratedControlProvider.overrideWithValue(on),
    currentUserProvider.overrideWith((ref) {
      final id = ref.watch(_user);
      return id == null ? null : notificationUser(id);
    }),
    homeCardOrderStoreProvider.overrideWithValue(store),
    homeSelectionStoreProvider.overrideWithValue(MemorySelectionStore()),
    petListProvider.overrideWith((ref) => PetListNotifier(NoPets(), null)),
    enclosuresProvider.overrideWith((ref) async {
      final id = ref.watch(currentUserProvider.select((u) => u?.id));
      return accounts[id]?.groups ?? const [];
    }),
    deviceListProvider.overrideWith((ref) async {
      final id = ref.watch(currentUserProvider.select((u) => u?.id));
      ref.watch(_tick);
      if (devicesGate case final gate?) await gate.future;
      if (devicesFail) throw StateError('down');
      return accounts[id]?.devices ?? const [];
    }),
    camerasProvider.overrideWith((ref) async* {
      final id = ref.watch(currentUserProvider.select((u) => u?.id));
      if (camerasFail) throw StateError('camera down');
      yield accounts[id]?.cameras ?? const [];
      yield* _cameras.stream;
    }),
  ]);

  T read<T>(ProviderListenable<T> p) => container.read(p);
  void signIn(String? id) => container.read(_user.notifier).state = id;
  void reloadDevices() => container.read(_tick.notifier).state++;
  void emitCameras(List<TerraCamera> list) => _cameras.add(list);

  Future<void> settle() async {
    container.listen(homeCardsProvider, (_, __) {});
    container.listen(showsCardHomeProvider, (_, __) {});
    for (var i = 0; i < 20; i++) {
      await Future<void>.delayed(Duration.zero);
    }
  }

  List<HomeCard> get cards => read(homeCardsProvider).requireValue;
  List<String> get ids => [for (final c in cards) c.id];
  bool get cardHome => read(showsCardHomeProvider);
}

List<Device> _devices(int n) =>
    [for (var i = 0; i < n; i++) cardDevice('d$i', day: i + 1)];

void main() {
  group('applyCardOrder', () {
    List<String> run(List<String> ids, List<String> saved) => [
          for (final c in applyCardOrder([
            for (final id in ids)
              HomeCard(id: id, kind: HomeCardKind.cageOnly, name: id)
          ], saved))
            c.id
        ];

    test('저장한 순서가 앞, 새 카드는 원래 순서로 맨 뒤, 사라진 id는 무시', () {
      expect(run(['a', 'b', 'c', 'd'], ['c', 'x', 'a']), ['c', 'a', 'b', 'd']);
      expect(run(['a', 'b'], []), ['a', 'b']);
      expect(run([], ['a']), isEmpty);
    });

    test('지금 안 보이는 카드의 자리는 순서를 다시 저장해도 남는다', () {
      // 카메라 목록을 잠깐 못 읽은 사이 순서를 바꿔도 크레캠 자리를 잃지 않는다.
      expect(mergeCardOrder(['b', 'a', 'c'], ['a', 'cam', 'b', 'c']),
          ['b', 'a', 'cam', 'c']);
      expect(mergeCardOrder(['b', 'a'], ['cam', 'a', 'b']), ['cam', 'b', 'a']);
      expect(mergeCardOrder(['b', 'a'], []), ['b', 'a']);
    });
  });

  group('카드 목록', () {
    test('종류·이름·id — 모듈 카드 뒤에 크레캠만 있는 카드가 등록순으로 온다', () async {
      final w = _World();
      w.a
        ..groups = [
          cardGroup('g2', '카메라 방', day: 2),
          cardGroup('g1', '거실', day: 1)
        ]
        ..devices = [
          cardDevice('d2', day: 2, name: '혼자'),
          cardDevice('d1', day: 5, group: 'g1')
        ]
        ..cameras = [
          cardCamera('c-late', day: 9, name: '늦은 캠'),
          cardCamera('c-g2', day: 4, group: 'g2'),
          cardCamera('c-early', day: 3, name: '이른 캠'),
          cardCamera('c-g1', day: 1, group: 'g1'),
        ];
      await w.settle();
      expect(w.ids, ['d1', 'd2', 'c-early', 'c-g2', 'c-late']);
      expect([for (final c in w.cards) c.kind], [
        HomeCardKind.integrated,
        HomeCardKind.cageOnly,
        HomeCardKind.camOnly,
        HomeCardKind.camOnly,
        HomeCardKind.camOnly,
      ]);
      expect([for (final c in w.cards) c.name],
          ['거실', '혼자', '이른 캠', '카메라 방', '늦은 캠']);
      expect(w.cards.first.camera!.id, 'c-g1');
      expect(w.cards.first.device!.id, 'd1');
      expect(w.cards[3].device, isNull);
    });

    test('카메라 목록만 실패하면 사육장 카드는 보인다', () async {
      final w = _World()..camerasFail = true;
      w.a.devices = _devices(2);
      await w.settle();
      expect(w.ids, ['d0', 'd1']);
      expect(w.cardHome, isTrue);
    });

    test('생존 신호만 바뀐 카메라 목록은 카드를 다시 내보내지 않는다', () async {
      final w = _World();
      TerraCamera cam({DateTime? seen, bool online = true}) =>
          cardCamera('c', day: 1, seen: seen, online: online);
      w.a
        ..devices = _devices(2)
        ..cameras = [cam()];
      await w.settle();
      final seen = <AsyncValue<List<HomeCard>>>[];
      w.container.listen(homeCardsProvider, (_, next) => seen.add(next));
      w.emitCameras([cam(seen: DateTime.utc(2026, 12, 23))]);
      await w.settle();
      expect(seen, isEmpty);
      // 화면에 쓰는 값이 바뀌면 한 번만, 불러오는 중 없이.
      w.emitCameras([cam(online: false)]);
      await w.settle();
      expect(seen, hasLength(1));
      expect(seen.single.isLoading, isFalse);
      expect(seen.single.requireValue.last.camera!.isOnline, isFalse);
    });

    test('그룹에 든 카메라가 늦게 도착해도 잠깐 따로 뜨지 않는다', () async {
      final w = _World();
      w.a
        ..groups = [cardGroup('g', '거실', day: 1)]
        ..devices = [cardDevice('d', day: 1, group: 'g')];
      await w.settle();
      expect(w.cards.single.kind, HomeCardKind.cageOnly);
      final seen = <List<HomeCard>>[];
      w.container.listen(
          homeCardsProvider, (_, next) => seen.add(next.requireValue));
      w.emitCameras([cardCamera('c', day: 1, group: 'g')]);
      await w.settle();
      expect([
        for (final l in seen) [for (final c in l) c.kind]
      ], [
        [HomeCardKind.integrated]
      ]);
    });
  });

  group('카드 홈을 여는 조건', () {
    test('모듈 1대 + 카메라 3대 → 아님, 2대·30대 → 카드 홈, 31대 → 아님', () async {
      Future<bool> shown(int modules, {bool on = true}) async {
        final w = _World(on: on);
        w.a
          ..devices = _devices(modules)
          ..cameras = [for (var i = 0; i < 3; i++) cardCamera('c$i', day: i + 1)];
        await w.settle();
        return w.cardHome;
      }

      expect(await shown(1), isFalse);
      expect(await shown(2), isTrue);
      expect(await shown(kIntegratedHomeMaxModules), isTrue);
      expect(kIntegratedHomeMaxModules, 30);
      expect(await shown(31), isFalse);
      expect(await shown(5, on: false), isFalse);
    });

    test('처음 읽기 전에는 아니고, 다시 읽는 중·실패에는 그대로다', () async {
      final w = _World()..devicesGate = Completer();
      w.a.devices = _devices(3);
      await w.settle();
      expect(w.cardHome, isFalse);
      expect(w.read(homeCardsProvider).isLoading, isTrue);
      w.devicesGate!.complete();
      await w.settle();
      expect(w.cardHome, isTrue);

      final seen = <bool>[];
      w.container.listen(showsCardHomeProvider, (_, v) => seen.add(v));
      w.devicesGate = Completer();
      w.reloadDevices();
      await w.settle();
      expect(w.cardHome, isTrue);
      w
        ..devicesFail = true
        ..devicesGate!.complete();
      await w.settle();
      expect(w.cardHome, isTrue);
      expect(w.ids, ['d0', 'd1', 'd2']);
      expect(seen, isEmpty);
    });

    test('처음부터 못 읽으면 카드 홈이 아니다(지금 홈의 다시 시도가 보인다)', () async {
      final w = _World()..devicesFail = true;
      await w.settle();
      expect(w.cardHome, isFalse);
      expect(w.read(homeCardsProvider).hasError, isTrue);
    });

    test('계정을 바꾸면 새 계정을 읽을 때까지 앞 계정의 카드를 쓰지 않는다', () async {
      final w = _World();
      w.a
        ..devices = _devices(3)
        ..cameras = [cardCamera('a-cam', day: 1)];
      w.b.devices = [cardDevice('b1', day: 1), cardDevice('b2', day: 2)];
      await w.settle();
      w.devicesGate = Completer();
      w.signIn('b');
      await w.settle();
      expect(w.cardHome, isFalse);
      expect(w.read(homeCardsProvider).valueOrNull, isNull);
      w.devicesGate!.complete();
      await w.settle();
      expect(w.ids, ['b1', 'b2']);
      expect(w.cardHome, isTrue);
    });
  });

  group('순서 저장', () {
    test('계정마다 따로 기억하고, 로그아웃 정리 뒤에는 기본 순서다', () async {
      final w = _World();
      w.a.devices = _devices(3);
      w.b.devices = _devices(3);
      await w.settle();
      w.read(homeCardOrderProvider.notifier).save(['d2', 'd0', 'd1']);
      await w.settle();
      expect(w.ids, ['d2', 'd0', 'd1']);
      expect(w.store.values, {
        'a': ['d2', 'd0', 'd1']
      });
      w.signIn('b');
      await w.settle();
      expect(w.ids, ['d0', 'd1', 'd2']);
      w.signIn('a');
      await w.settle();
      expect(w.ids, ['d2', 'd0', 'd1']);
      w.signIn(null);
      await w.settle();
      await w.store.clearAll();
      w.signIn('a');
      await w.settle();
      expect(w.ids, ['d0', 'd1', 'd2']);
    });

    test('기본 사육장과 드롭다운 순서는 바뀌지 않는다', () async {
      final w = _World();
      w.a.devices = _devices(3);
      await w.settle();
      w.read(homeCardOrderProvider.notifier).save(['d2', 'd0', 'd1']);
      await w.settle();
      expect([
        for (final s in await w.read(homeDeviceSetsProvider.future)) s.device!.id
      ], [
        'd0',
        'd1',
        'd2'
      ]);
      expect((await w.read(currentSetProvider.future))!.device!.id, 'd0');
    });

    test('일괄 대상도 이 순서다. 저장한 순서가 없으면 지금과 같다', () async {
      Future<List<String>> targets(List<String> saved) async {
        final w = BulkWorld(['a', 'b', 'c']);
        final c = ProviderContainer(overrides: [
          ...w.overrides,
          homeCardOrderProvider.overrideWith(() => FixedOrder(saved)),
        ]);
        addTearDown(c.dispose);
        w.container = c;
        c.listen(bulkTargetsProvider(ScheduleDevice.fan), (_, __) {});
        for (var i = 0; i < 20; i++) {
          await Future<void>.delayed(Duration.zero);
        }
        return [
          for (final t in c.read(bulkTargetsProvider(ScheduleDevice.fan)))
            t.deviceId
        ];
      }

      expect(await targets([]), ['a', 'b', 'c']);
      expect(await targets(['c', 'cam', 'a']), ['c', 'a', 'b']);
    });

    testWidgets('예약 화면의 사육장 칩도 이 순서다', (tester) async {
      Future<String> chips(List<String> saved) async {
        await tester.pumpWidget(ProviderScope(
            key: UniqueKey(),
            overrides: [
              ...BulkWorld(['a', 'b', 'c']).overrides,
              homeCardOrderProvider.overrideWith(() => FixedOrder(saved)),
            ],
            child: Consumer(
                builder: (_, ref, __) => Text(
                    watchCageNames(ref).keys.join(),
                    textDirection: TextDirection.ltr))));
        await tester.pumpAndSettle();
        return tester.widget<Text>(find.byType(Text)).data!;
      }

      expect(await chips([]), 'abc');
      expect(await chips(['c', 'cam', 'a']), 'cab');
    });
  });

  group('homeFilterProvider', () {
    Future<_World> world() async {
      final w = _World();
      w.a.devices = _devices(3);
      w.b.devices = _devices(3);
      await w.settle();
      return w;
    }

    List<String> visible(_World w) =>
        [for (final c in w.read(visibleHomeCardsProvider)) c.id];

    test('빈 집합은 전체, 고른 카드만 보이고, 모두 풀면 전체다', () async {
      final w = await world();
      final filter = w.read(homeFilterProvider.notifier);
      expect(visible(w), ['d0', 'd1', 'd2']);
      filter.toggle('d2');
      expect(visible(w), ['d2']);
      filter.toggle('d0');
      expect(visible(w), ['d0', 'd2']);
      filter
        ..toggle('d2')
        ..toggle('d0');
      expect(w.read(homeFilterProvider), isEmpty);
      expect(visible(w), ['d0', 'd1', 'd2']);
      filter
        ..toggle('d1')
        ..showAll();
      expect(visible(w), ['d0', 'd1', 'd2']);
    });

    test('계정이 바뀌면 비고, 사라진 카드는 필터에서 빠진다', () async {
      final w = await world();
      w.read(homeFilterProvider.notifier)
        ..toggle('d1')
        ..toggle('d2');
      w.a.devices = _devices(2);
      w.reloadDevices();
      await w.settle();
      expect(w.read(homeFilterProvider), {'d1'});
      w.signIn('b');
      await w.settle();
      expect(w.read(homeFilterProvider), isEmpty);
    });
  });

  group('HiveHomeCardOrderStore', () {
    late Directory dir;
    setUp(() async {
      dir = await Directory.systemTemp.createTemp('home_card_order');
      Hive.init(dir.path);
    });
    tearDown(() async {
      await Hive.deleteFromDisk();
      await dir.delete(recursive: true);
    });

    test('상자가 없으면 기억 없이 동작한다', () async {
      const store = HiveHomeCardOrderStore();
      await store.save('a', ['x']);
      expect(store.load('a'), isEmpty);
      await store.clearAll();
    });

    test('계정별로 저장하고 로그아웃 정리는 이 키만 지운다', () async {
      const store = HiveHomeCardOrderStore();
      final box = await Hive.openBox<dynamic>(HiveHomeCardOrderStore.boxName);
      await const HiveHomeSelectionStore().save('a', 'd1');
      await store.save('a', ['2', '1']);
      await store.save('b', ['3']);
      expect(HiveHomeCardOrderStore.keyFor('a'), 'home_card_order_a');
      expect(store.load('a'), ['2', '1']);
      expect(store.load('b'), ['3']);
      await box.put(HiveHomeCardOrderStore.keyFor('c'), 'broken');
      expect(store.load('c'), isEmpty);
      await box.put(HiveHomeCardOrderStore.keyFor('d'), ['ok', 3, '']);
      expect(store.load('d'), ['ok']);
      await store.clearAll();
      expect(store.load('a'), isEmpty);
      expect(store.load('b'), isEmpty);
      expect(const HiveHomeSelectionStore().load('a'), 'd1');
    });

    test('로그아웃 정리(push_providers)에 들어 있다', () {
      // 정리 함수는 알림 플러그인을 함께 불러 단위 테스트에서 부를 수 없다.
      expect(
          File('lib/features/notification/presentation/push_providers.dart')
              .readAsStringSync(),
          contains('await const HiveHomeCardOrderStore().clearAll();'));
    });
  });
}
