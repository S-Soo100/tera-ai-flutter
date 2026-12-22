import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:vivanaut/core/theme/app_theme.dart';
import 'package:vivanaut/features/my_cage/data/redesign_group_repository.dart';
import 'package:vivanaut/features/my_cage/domain/redesign_management.dart';
import 'package:vivanaut/features/my_cage/presentation/device_management_controller.dart';
import 'package:vivanaut/features/my_cage/presentation/group_editor_screen.dart';
import 'package:vivanaut/features/my_cage/presentation/widgets/management_widgets.dart';
import '../../helpers/fake_lcd_name_sync.dart';

void main() {
  testWidgets(
      'selection floats over scrolling list and last member is reachable',
      (tester) async {
    await tester.binding.setSurfaceSize(const Size(393, 852));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final inventory = ManagementInventory(groups: const [
      ManagementGroup(id: 'g', name: 'Group')
    ], items: [
      for (var i = 0; i < 12; i++)
        ManagementItem(
          key: ManagementKey(kind: ManagementKind.camera, id: 'c$i'),
          name: 'Camera $i',
        ),
    ]);
    final repo = RedesignGroupRepository(
      loadRows: (_) async => [],
      rpc: (_, __) async => throw StateError('No writes during selection'),
    );
    await tester.pumpWidget(ProviderScope(
      overrides: [
        managementInventoryProvider.overrideWith((ref) async => inventory),
        fakeLcdNameSyncOverride(),
        redesignGroupRepositoryProvider.overrideWith((ref) => repo),
      ],
      child: MaterialApp(
        theme: AppTheme.light,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            padding: const EdgeInsets.only(top: 62, bottom: 34),
          ),
          child: child!,
        ),
        home: const GroupEditorScreen(groupId: 'g', selectMembers: true),
      ),
    ));
    await tester.pumpAndSettle();
    final button = find.byKey(const Key('management_group_next'));
    final buttonRect = tester.getRect(button);
    final list = find.byType(ListView);
    final filledButton =
        find.descendant(of: button, matching: find.byType(FilledButton));
    expect(tester.widget<FilledButton>(filledButton).onPressed, isNull);
    expect(buttonRect.bottom, 752);
    // The scroll viewport must continue behind the CTA, not stop above it.
    expect(tester.getRect(list).bottom, greaterThan(buttonRect.bottom));
    await tester.tap(find.text('Camera 0'));
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(filledButton).onPressed, isNotNull);
    await tester.tap(find.text('Camera 0'));
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(filledButton).onPressed, isNull);
    await tester.drag(list, const Offset(0, -1000));
    await tester.pumpAndSettle();
    expect(tester.getRect(button), buttonRect);
    final last = find.ancestor(
        of: find.text('Camera 11'), matching: find.byType(ManagementItemRow));
    expect(tester.getRect(last).bottom, lessThanOrEqualTo(buttonRect.top));
    await tester.tap(find.text('Camera 11'));
    await tester.pumpAndSettle();
    expect(tester.widget<FilledButton>(filledButton).onPressed, isNotNull);
    expect(tester.takeException(), isNull);
  });
  testWidgets('hub selected hides camera list', (tester) async {
    await tester.binding.setSurfaceSize(const Size(393, 852));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final inventory = ManagementInventory(groups: const [
      ManagementGroup(id: 'g', name: 'Group')
    ], items: const [
      ManagementItem(
          key: ManagementKey(kind: ManagementKind.device, id: 'd1'),
          name: 'Hub',
          pairedId: 'c1'),
      ManagementItem(
          key: ManagementKey(kind: ManagementKind.device, id: 'd2'),
          name: 'Nano'),
      ManagementItem(
          key: ManagementKey(kind: ManagementKind.camera, id: 'c1'),
          name: 'Hub',
          pairedId: 'd1'),
      ManagementItem(
          key: ManagementKey(kind: ManagementKind.camera, id: 'c2'),
          name: 'Cam2'),
    ]);
    final repo = RedesignGroupRepository(
      loadRows: (_) async => [],
      rpc: (_, __) async => throw StateError('No writes during selection'),
    );
    await tester.pumpWidget(ProviderScope(
      overrides: [
        managementInventoryProvider.overrideWith((ref) async => inventory),
        fakeLcdNameSyncOverride(),
        redesignGroupRepositoryProvider.overrideWith((ref) => repo),
      ],
      child: MaterialApp(
        theme: AppTheme.light,
        home: const GroupEditorScreen(groupId: 'g', selectMembers: true),
      ),
    ));
    await tester.pumpAndSettle();
    const hint = 'management_hub_includes_camera';
    // 허브는 사육장 칸에 한 줄로만 보인다.
    expect(find.text('Hub'), findsOneWidget);
    expect(find.text('Cam2'), findsOneWidget);
    expect(find.text(hint), findsNothing);
    await tester.tap(find.text('Hub'));
    await tester.pumpAndSettle();
    expect(find.text(hint), findsOneWidget);
    expect(find.text('Cam2'), findsNothing);
    final hubRow = find.ancestor(
        of: find.text('Hub'), matching: find.byType(ManagementItemRow));
    expect(tester.widget<ManagementItemRow>(hubRow).selected, isTrue);
    // nano 사육장을 고르면 허브가 풀리고 카메라 목록이 돌아온다.
    await tester.tap(find.text('Nano'));
    await tester.pumpAndSettle();
    expect(find.text(hint), findsNothing);
    expect(find.text('Cam2'), findsOneWidget);
    expect(tester.widget<ManagementItemRow>(hubRow).selected, isFalse);
    expect(tester.takeException(), isNull);
  });
  testWidgets('slot taken shows new group button that replaces editor',
      (tester) async {
    // 테스트는 번역 없이 키 문자열('management_kind_hub')이 그대로 그려져 허브
    // 태그가 실제보다 길다. 검토 행이 넘치지 않도록 폭만 넓힌다.
    await tester.binding.setSurfaceSize(const Size(600, 852));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final inventory = ManagementInventory(groups: const [
      ManagementGroup(id: 'g', name: 'Group')
    ], items: const [
      ManagementItem(
          key: ManagementKey(kind: ManagementKind.device, id: 'd1'),
          name: 'Nano',
          groupId: 'g'),
      ManagementItem(
          key: ManagementKey(kind: ManagementKind.device, id: 'dh'),
          name: 'Hub',
          pairedId: 'ch'),
      ManagementItem(
          key: ManagementKey(kind: ManagementKind.camera, id: 'ch'),
          name: 'Hub',
          pairedId: 'dh'),
    ]);
    final repo = RedesignGroupRepository(
      loadRows: (_) async => [],
      rpc: (_, __) async => throw const PostgrestException(
          message: 'group_slot_taken',
          code: 'PT409',
          details: 'kind=device occupied_by=x'),
    );
    Object? newGroupExtra;
    final router = GoRouter(initialLocation: '/groups/g', routes: [
      GoRoute(
          path: '/groups/new',
          builder: (context, state) {
            newGroupExtra = state.extra;
            return const Text('new group screen');
          }),
      GoRoute(
          path: '/groups/:id',
          builder: (context, state) => GroupEditorScreen(
              groupId: state.pathParameters['id'],
              initialMember: const ManagementKey(
                  kind: ManagementKind.device, id: 'dh'))),
    ]);
    addTearDown(router.dispose);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        managementInventoryProvider.overrideWith((ref) async => inventory),
        fakeLcdNameSyncOverride(),
        redesignGroupRepositoryProvider.overrideWith((ref) => repo),
      ],
      child: MaterialApp.router(theme: AppTheme.light, routerConfig: router),
    ));
    await tester.pumpAndSettle();
    const button = Key('management_new_group_with_item');
    expect(find.byKey(button), findsNothing);
    await tester.tap(find.byKey(const Key('management_group_next')));
    await tester.pumpAndSettle();
    expect(find.text('management_slot_taken_device'), findsOneWidget);
    await tester.ensureVisible(find.byKey(button));
    await tester.tap(find.byKey(button));
    await tester.pumpAndSettle();
    expect(find.text('new group screen'), findsOneWidget);
    // 허브는 대표 카메라 키로 새 그룹을 연다.
    expect(newGroupExtra,
        const ManagementKey(kind: ManagementKind.camera, id: 'ch'));
    // 편집기를 바꿔치기했으니 뒤로 갈 곳이 없다.
    expect(router.canPop(), isFalse);
    expect(tester.takeException(), isNull);
  });
}
