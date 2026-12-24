import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:vivanaut/core/theme/app_theme.dart';
import 'package:vivanaut/features/my_cage/data/redesign_group_repository.dart';
import 'package:vivanaut/features/my_cage/domain/redesign_management.dart';
import 'package:vivanaut/features/my_cage/presentation/device_management_controller.dart';
import 'package:vivanaut/features/my_cage/presentation/pairing_pet_selection_screen.dart';
import 'package:vivanaut/features/my_pets/domain/pet.dart';
import 'package:vivanaut/shared/widgets/figma_icon.dart';
import '../../helpers/fake_lcd_name_sync.dart';

void main() {
  final now = DateTime(2026, 9, 15);
  Pet pet(String id, String name, {String? groupId}) => Pet(
      id: id,
      name: name,
      speciesId: 'leo',
      speciesName: '레오파드 게코',
      enclosureId: groupId,
      createdAt: now,
      updatedAt: now);

  ManagementInventory inventory(
          {String? selectedPet = 'one',
          bool includeCandidate = false,
          String? candidateGroup}) =>
      ManagementInventory(groups: const [
        ManagementGroup(id: 'target', name: '사육 환경 1'),
        ManagementGroup(id: 'other', name: '사육 환경 2'),
      ], items: [
        const ManagementItem(
            key: ManagementKey(kind: ManagementKind.device, id: 'device'),
            name: '온습도계',
            groupId: 'target'),
        const ManagementItem(
            key: ManagementKey(kind: ManagementKind.camera, id: 'camera'),
            name: '카메라',
            groupId: 'target'),
        if (selectedPet != null)
          ManagementItem(
              key: ManagementKey(kind: ManagementKind.pet, id: selectedPet),
              name: selectedPet == 'one' ? '첫째' : '둘째',
              groupId: 'target'),
        if (includeCandidate)
          ManagementItem(
              key: const ManagementKey(kind: ManagementKind.pet, id: 'two'),
              name: '둘째',
              groupId: candidateGroup),
      ]);

  Future<void> pumpScreen(WidgetTester tester,
      {required ManagementInventory value,
      required List<Pet> pets,
      required RedesignGroupRepository repo,
      required GoRouter router,
      VoidCallback? refresh}) async {
    await tester.pumpWidget(ProviderScope(overrides: [
      managementInventoryProvider.overrideWith((ref) async => value),
      fakeLcdNameSyncOverride(),
      redesignGroupRepositoryProvider.overrideWith((ref) => repo),
      pairingPetsProvider.overrideWith((ref) => pets),
      managementMutationCompletedProvider.overrideWithValue(refresh ?? () {}),
    ], child: MaterialApp.router(theme: AppTheme.light, routerConfig: router)));
    router.go('/groups/target/choose-pet');
    await tester.pumpAndSettle();
  }

  testWidgets(
      'selecting a pet replaces only the group pet and preserves devices',
      (tester) async {
    Map<String, Object?>? params;
    final repo = RedesignGroupRepository(
        loadRows: (_) async => [],
        rpc: (_, value) async {
          params = value;
          return {'group_id': 'target'};
        });
    final router = GoRouter(routes: [
      GoRoute(path: '/home', builder: (_, __) => const SizedBox()),
      GoRoute(
          path: '/groups/:groupId/choose-pet',
          builder: (_, state) => PairingPetSelectionScreen(
              groupId: state.pathParameters['groupId']!)),
    ]);
    addTearDown(router.dispose);
    await pumpScreen(tester,
        value: inventory(includeCandidate: true),
        pets: [pet('one', '첫째', groupId: 'target'), pet('two', '둘째')],
        repo: repo,
        router: router);

    await tester.tap(find.text('둘째'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('pairing_pet_save')));
    await tester.pumpAndSettle();

    expect(params?['p_pet_id'], 'two');
    expect(params?['p_device_id'], 'device');
    expect(params?['p_camera_id'], 'camera');
    expect(
        params?['p_expected_members'],
        containsAll([
          {'kind': 'pet', 'id': 'one', 'group_id': 'target'},
          {'kind': 'pet', 'id': 'two', 'group_id': null},
        ]));
  });

  testWidgets('canceling a cross-group move retains the current pet',
      (tester) async {
    var writes = 0;
    final router = GoRouter(routes: [
      GoRoute(path: '/home', builder: (_, __) => const SizedBox()),
      GoRoute(
          path: '/groups/:groupId/choose-pet',
          builder: (_, state) => PairingPetSelectionScreen(
              groupId: state.pathParameters['groupId']!)),
    ]);
    addTearDown(router.dispose);
    await pumpScreen(tester,
        value: inventory(includeCandidate: true, candidateGroup: 'other'),
        pets: [
          pet('one', '첫째', groupId: 'target'),
          pet('two', '둘째', groupId: 'other')
        ],
        repo: RedesignGroupRepository(
            loadRows: (_) async => [],
            rpc: (_, __) async {
              writes++;
              return {'group_id': 'target'};
            }),
        router: router);

    await tester.tap(find.text('둘째'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('management_cancel'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('pairing_pet_save')));
    await tester.pumpAndSettle();
    expect(writes, 1);
  });

  testWidgets('save failure keeps the chosen pet on screen', (tester) async {
    final router = GoRouter(routes: [
      GoRoute(path: '/home', builder: (_, __) => const SizedBox()),
      GoRoute(
          path: '/groups/:groupId/choose-pet',
          builder: (_, state) => PairingPetSelectionScreen(
              groupId: state.pathParameters['groupId']!)),
    ]);
    addTearDown(router.dispose);
    await pumpScreen(tester,
        value: inventory(includeCandidate: true),
        pets: [pet('one', '첫째', groupId: 'target'), pet('two', '둘째')],
        repo: RedesignGroupRepository(
            loadRows: (_) async => [],
            rpc: (_, __) async =>
                throw const ManagementFailure('management_save_failed')),
        router: router);
    await tester.tap(find.text('둘째'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('pairing_pet_save')));
    await tester.pumpAndSettle();
    expect(find.text('둘째'), findsOneWidget);
    expect(find.text('management_save_failed'), findsOneWidget);
  });

  testWidgets('later returns home without a write', (tester) async {
    var writes = 0;
    final router = GoRouter(routes: [
      GoRoute(path: '/home', builder: (_, __) => const Text('home')),
      GoRoute(
          path: '/groups/:groupId/choose-pet',
          builder: (_, state) => PairingPetSelectionScreen(
              groupId: state.pathParameters['groupId']!)),
    ]);
    addTearDown(router.dispose);
    await pumpScreen(tester,
        value: inventory(),
        pets: [pet('one', '첫째', groupId: 'target')],
        repo: RedesignGroupRepository(
            loadRows: (_) async => [],
            rpc: (_, __) async {
              writes++;
              return {'group_id': 'target'};
            }),
        router: router);
    await tester.tap(find.byKey(const Key('pairing_pet_later')));
    await tester.pumpAndSettle();
    expect(writes, 0);
    expect(find.text('home'), findsOneWidget);
  });

  // 2026-12-24 Figma 2619:23410(한 마리) / 2619:23359(여러 마리).
  GoRouter routerFor() {
    final router = GoRouter(routes: [
      GoRoute(path: '/home', builder: (_, __) => const Text('home')),
      GoRoute(
          path: '/groups/:groupId/choose-pet',
          builder: (_, state) => PairingPetSelectionScreen(
              groupId: state.pathParameters['groupId']!)),
    ]);
    addTearDown(router.dispose);
    return router;
  }

  /// [failures]번까지는 저장이 실패하는 저장소.
  RedesignGroupRepository repoFor(List<Map<String, Object?>> writes,
          {int failures = 0}) =>
      RedesignGroupRepository(
          loadRows: (_) async => [],
          rpc: (_, params) async {
            writes.add(params);
            if (writes.length <= failures) {
              throw const ManagementFailure('management_save_failed');
            }
            return {'group_id': 'target'};
          });

  final save = find.byKey(const Key('pairing_pet_save'));
  VoidCallback? saveAction(WidgetTester tester) => tester
      .widget<FilledButton>(
          find.descendant(of: save, matching: find.byType(FilledButton)))
      .onPressed;
  Finder checkBoxes([String name = 'check_box']) => find.byWidgetPredicate(
      (w) => w is FigmaIcon && w.name.startsWith('redesign_v2/$name'));

  testWidgets('한 마리 — 체크 칸 없이 버튼이 켜져 있고 누르면 그 도마뱀으로 저장', (tester) async {
    final writes = <Map<String, Object?>>[];
    await pumpScreen(tester,
        value: inventory(selectedPet: null, includeCandidate: true),
        pets: [pet('two', '둘째')],
        repo: repoFor(writes),
        router: routerFor());

    expect(find.text('pairing_pet_link_single_title'), findsOneWidget);
    expect(find.text('pairing_pet_link_action'), findsOneWidget);
    expect(checkBoxes(), findsNothing);
    expect(saveAction(tester), isNotNull);
    await tester.tap(save);
    await tester.tap(save, warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(writes, hasLength(1));
    expect(writes.single['p_pet_id'], 'two');
    expect(writes.single['p_device_id'], 'device');
    expect(writes.single['p_camera_id'], 'camera');
    expect(find.text('home'), findsOneWidget);
  });

  testWidgets('한 마리가 이미 이 그룹에 있으면 그대로 저장한다', (tester) async {
    final writes = <Map<String, Object?>>[];
    await pumpScreen(tester,
        value: inventory(),
        pets: [pet('one', '첫째', groupId: 'target')],
        repo: repoFor(writes),
        router: routerFor());
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(writes.single['p_pet_id'], 'one');
  });

  testWidgets('한 마리가 다른 그룹에 있으면 확인 창 — 취소 0회, 확인 1회', (tester) async {
    final writes = <Map<String, Object?>>[];
    await pumpScreen(tester,
        value: inventory(
            selectedPet: null, includeCandidate: true, candidateGroup: 'other'),
        pets: [pet('two', '둘째', groupId: 'other')],
        repo: repoFor(writes),
        router: routerFor());

    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(find.text('management_move'), findsOneWidget);
    await tester.tap(find.text('management_cancel'));
    await tester.pumpAndSettle();
    expect(writes, isEmpty);
    expect(find.byType(PairingPetSelectionScreen), findsOneWidget);
    expect(saveAction(tester), isNotNull);

    await tester.tap(save);
    await tester.pumpAndSettle();
    await tester.tap(find.text('management_move'));
    await tester.pumpAndSettle();
    expect(writes, hasLength(1));
    expect(writes.single['p_pet_id'], 'two');
    expect(
        writes.single['p_expected_members'],
        contains(equals({'kind': 'pet', 'id': 'two', 'group_id': 'other'})));
    expect(find.text('home'), findsOneWidget);
  });

  testWidgets('한 마리 — 확인 뒤 저장이 실패해도 다시 누르면 같은 도마뱀으로 저장', (tester) async {
    final writes = <Map<String, Object?>>[];
    await pumpScreen(tester,
        value: inventory(
            selectedPet: null, includeCandidate: true, candidateGroup: 'other'),
        pets: [pet('two', '둘째', groupId: 'other')],
        repo: repoFor(writes, failures: 1),
        router: routerFor());
    await tester.tap(save);
    await tester.pumpAndSettle();
    await tester.tap(find.text('management_move'));
    await tester.pumpAndSettle();
    expect(writes, hasLength(1));
    expect(find.text('management_save_failed'), findsOneWidget);
    expect(saveAction(tester), isNotNull);

    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(find.text('management_move'), findsNothing, reason: '이미 확인했다');
    expect(writes, hasLength(2));
    expect(writes.map((w) => w['p_pet_id']), ['two', 'two']);
    expect(find.text('home'), findsOneWidget);
  });

  testWidgets('여러 마리 — 고르기 전 버튼 꺼짐, 새로 고르면 앞의 선택이 풀린다', (tester) async {
    final writes = <Map<String, Object?>>[];
    await pumpScreen(tester,
        value: ManagementInventory(groups: const [
          ManagementGroup(id: 'target', name: '사육 환경 1'),
        ], items: const [
          ManagementItem(
              key: ManagementKey(kind: ManagementKind.device, id: 'device'),
              name: '온습도계',
              groupId: 'target'),
          ManagementItem(
              key: ManagementKey(kind: ManagementKind.pet, id: 'one'),
              name: '첫째'),
          ManagementItem(
              key: ManagementKey(kind: ManagementKind.pet, id: 'two'),
              name: '둘째'),
        ]),
        pets: [pet('one', '첫째'), pet('two', '둘째')],
        repo: repoFor(writes),
        router: routerFor());

    expect(find.text('pairing_pet_link_title'), findsOneWidget);
    expect(find.text('pairing_pet_link_action'), findsOneWidget);
    expect(checkBoxes('check_box_outline_blank'), findsNWidgets(2));
    expect(saveAction(tester), isNull);
    await tester.tap(find.text('첫째'));
    await tester.pumpAndSettle();
    expect(saveAction(tester), isNotNull);
    await tester.tap(find.text('둘째'));
    await tester.pumpAndSettle();
    expect(checkBoxes('check_box_300'), findsOneWidget);
    expect(
        find.descendant(
            of: find.byKey(const Key('pairing_pet_two')),
            matching: checkBoxes('check_box_300')),
        findsOneWidget);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(writes.single['p_pet_id'], 'two');
  });

  testWidgets('0마리 — 지금 제목·등록 안내 그대로, 저장 버튼 없음', (tester) async {
    await pumpScreen(tester,
        value: inventory(selectedPet: null),
        pets: const [],
        repo: repoFor([]),
        router: routerFor());
    expect(find.text('pairing_pet_title'), findsOneWidget);
    expect(find.text('pairing_pet_empty_title'), findsOneWidget);
    expect(find.text('pairing_pet_register_action'), findsOneWidget);
    expect(save, findsNothing);
    expect(find.byKey(const Key('pairing_pet_later')), findsOneWidget);
  });
}
