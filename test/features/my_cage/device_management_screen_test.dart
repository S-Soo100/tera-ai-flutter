import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:vivanaut/core/theme/app_theme.dart';
import 'package:vivanaut/features/my_cage/data/redesign_group_repository.dart';
import 'package:vivanaut/features/my_cage/domain/device_add_flow.dart';
import 'package:vivanaut/features/my_cage/domain/pair_target_kind.dart';
import 'package:vivanaut/features/my_cage/domain/redesign_management.dart';
import 'package:vivanaut/features/my_cage/data/device_wifi_name_store.dart';
import 'package:vivanaut/features/my_cage/presentation/device_add_flow_controller.dart';
import 'package:vivanaut/features/my_cage/presentation/device_management_controller.dart';
import 'package:vivanaut/features/my_cage/presentation/device_management_screen.dart';
import 'package:vivanaut/features/my_cage/presentation/device_detail_screen.dart';
import 'package:vivanaut/features/my_cage/presentation/group_editor_screen.dart';
import 'package:vivanaut/features/my_cage/presentation/widgets/management_widgets.dart';
import 'package:vivanaut/shared/widgets/app_tag.dart';
import '../../helpers/fake_lcd_name_sync.dart';

void main() {
  for (final fail in [false, true]) {
    testWidgets('group delete cancel writes nothing, confirmed fail=$fail',
        (tester) async {
      var writes = 0;
      var refreshes = 0;
      final inventory = ManagementInventory(groups: [
        const ManagementGroup(id: 'g', name: 'Group')
      ], items: [
        const ManagementItem(
            key: ManagementKey(kind: ManagementKind.camera, id: 'c'),
            name: 'Camera',
            groupId: 'g')
      ]);
      final repo = RedesignGroupRepository(
          loadRows: (_) async => [],
          rpc: (name, params) async {
            writes++;
            expect(name, 'redesign_delete_group_v1');
            if (fail) {
              throw const ManagementFailure('management_server_unsupported');
            }
            return {'group_id': 'g', 'deleted': true};
          });
      final router = GoRouter(routes: [
        GoRoute(
            path: '/',
            builder: (_, __) => const Scaffold(body: Text('returned'))),
        GoRoute(
            path: '/edit',
            builder: (_, __) => const GroupEditorScreen(groupId: 'g'))
      ]);
      addTearDown(router.dispose);
      await tester.pumpWidget(ProviderScope(
          overrides: [
            managementInventoryProvider.overrideWith((ref) async => inventory),
            fakeLcdNameSyncOverride(),
            redesignGroupRepositoryProvider.overrideWith((ref) => repo),
            managementMutationCompletedProvider
                .overrideWithValue(() => refreshes++),
          ],
          child:
              MaterialApp.router(theme: AppTheme.light, routerConfig: router)));
      router.push('/edit');
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField), 'unsaved');
      await tester.tap(find.byKey(const Key('management_delete_group')));
      await tester.pumpAndSettle();
      expect(find.text('management_delete_group_confirm'), findsOneWidget);
      await tester.tap(find.text('management_cancel'));
      await tester.pumpAndSettle();
      expect(writes, 0);
      expect(refreshes, 0);
      await tester.tap(find.byKey(const Key('management_delete_group')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('management_delete'));
      await tester.pumpAndSettle();
      expect(writes, 1);
      expect(refreshes, fail ? 0 : 1);
      expect(find.text('returned'), fail ? findsNothing : findsOneWidget);
      if (fail) {
        expect(find.text('Camera'), findsOneWidget);
        expect(find.text('unsaved'), findsOneWidget);
        expect(find.text('management_server_unsupported'), findsOneWidget);
      }
      expect(tester.takeException(), isNull);
    });
  }

  // 허브모듈 = 카메라 행 + 사육장 행 한 쌍. 미지정 목록엔 한 줄(허브모듈 태그),
  // 그룹 카드는 같은 그룹에 짝 두 행이 모두 있으면 허브모듈 아이콘 하나다
  // (2026-12-03 사용자 결정 — 사육장·카메라 두 아이콘 조합은 쓰지 않는다).
  group('hub pair display', () {
    Future<void> pump(
        WidgetTester tester, ManagementInventory inventory) async {
      await tester.pumpWidget(ProviderScope(
          overrides: [
            managementInventoryProvider.overrideWith((ref) async => inventory)
          ],
          child: MaterialApp(
              theme: AppTheme.light, home: const DeviceManagementScreen())));
      await tester.pumpAndSettle();
    }

    testWidgets('hub pair renders one row', (tester) async {
      await pump(
          tester,
          ManagementInventory(groups: const [], items: const [
            ManagementItem(
                key: ManagementKey(kind: ManagementKind.device, id: 'd1'),
                name: '허브 1',
                pairedId: 'c1'),
            ManagementItem(
                key: ManagementKey(kind: ManagementKind.camera, id: 'c1'),
                name: '허브 1',
                pairedId: 'd1'),
            ManagementItem(
                key: ManagementKey(kind: ManagementKind.device, id: 'd2'),
                name: '사육장 2'),
          ]));
      expect(find.byType(ManagementItemRow), findsNWidgets(2));
      expect(
          find.widgetWithText(AppTag, 'management_kind_hub'), findsOneWidget);
      final hubRow = find.ancestor(
          of: find.byType(AppTag), matching: find.byType(ManagementItemRow));
      expect(
          tester
              .widget<ManagementItemIcon>(find.descendant(
                  of: hubRow, matching: find.byType(ManagementItemIcon)))
              .hub,
          isTrue);
      // 일반 사육장 줄은 원래 사육장 아이콘이다.
      final plain = tester.widget<ManagementItemIcon>(find.descendant(
          of: find.ancestor(
              of: find.text('사육장 2'), matching: find.byType(ManagementItemRow)),
          matching: find.byType(ManagementItemIcon)));
      expect((plain.kind, plain.hub), (ManagementKind.device, false));
    });

    List<(ManagementKind, bool)> cardIcons(WidgetTester tester, String name) =>
        tester
            .widgetList<ManagementItemIcon>(find.descendant(
                of: find.ancestor(
                    of: find.text(name),
                    matching: find.byType(ManagementGroupCard)),
                matching: find.byType(ManagementItemIcon)))
            .map((icon) => (icon.kind, icon.hub))
            .toList();

    testWidgets('hub group card shows hub icon', (tester) async {
      await pump(
          tester,
          ManagementInventory(groups: const [
            ManagementGroup(id: 'g', name: 'hub group')
          ], items: const [
            ManagementItem(
                key: ManagementKey(kind: ManagementKind.device, id: 'd1'),
                name: '허브 1',
                groupId: 'g',
                pairedId: 'c1'),
            ManagementItem(
                key: ManagementKey(kind: ManagementKind.camera, id: 'c1'),
                name: '허브 1',
                groupId: 'g',
                pairedId: 'd1'),
          ]));
      expect(cardIcons(tester, 'hub group'), [(ManagementKind.device, true)]);
      expect(find.byType(ManagementItemRow), findsNothing);
      expect(find.byKey(const Key('management_add_group')), findsNothing);
    });

    testWidgets('hub group card keeps the pet icon next to the hub icon',
        (tester) async {
      await pump(
          tester,
          ManagementInventory(groups: const [
            ManagementGroup(id: 'g', name: 'hub group')
          ], items: const [
            ManagementItem(
                key: ManagementKey(kind: ManagementKind.device, id: 'd1'),
                name: '허브모듈 1',
                groupId: 'g',
                pairedId: 'c1'),
            ManagementItem(
                key: ManagementKey(kind: ManagementKind.camera, id: 'c1'),
                name: '허브모듈 1',
                groupId: 'g',
                pairedId: 'd1'),
            ManagementItem(
                key: ManagementKey(kind: ManagementKind.pet, id: 'p1'),
                name: '마뱀',
                groupId: 'g'),
          ]));
      expect(cardIcons(tester, 'hub group'),
          [(ManagementKind.device, true), (ManagementKind.pet, false)]);
    });

    // 짝이 서로 다른 그룹에 갈라졌으면(운영 0) 각 카드는 원래 종류 아이콘이다.
    testWidgets('split hub pair cards keep their own kind icons',
        (tester) async {
      await pump(
          tester,
          ManagementInventory(groups: const [
            ManagementGroup(id: 'g1', name: 'device side'),
            ManagementGroup(id: 'g2', name: 'camera side'),
          ], items: const [
            ManagementItem(
                key: ManagementKey(kind: ManagementKind.device, id: 'd1'),
                name: '허브모듈 1',
                groupId: 'g1',
                pairedId: 'c1'),
            ManagementItem(
                key: ManagementKey(kind: ManagementKind.camera, id: 'c1'),
                name: '허브모듈 1',
                groupId: 'g2',
                pairedId: 'd1'),
          ]));
      expect(
          cardIcons(tester, 'device side'), [(ManagementKind.device, false)]);
      expect(
          cardIcons(tester, 'camera side'), [(ManagementKind.camera, false)]);
    });

    // 상세 '기기 정보' 줄·그룹 설정 줄은 허브모듈 아이콘 + 태그, 그룹 설정
    // 목록의 허브 그룹은 허브모듈 아이콘 하나(+개체 자리).
    testWidgets('hub detail and group settings list show hub icon',
        (tester) async {
      final inventory = ManagementInventory(groups: const [
        ManagementGroup(id: 'g', name: 'hub group'),
        ManagementGroup(id: 'g2', name: 'nano group'),
      ], items: const [
        ManagementItem(
            key: ManagementKey(kind: ManagementKind.device, id: 'd1'),
            name: '허브모듈 1',
            groupId: 'g',
            pairedId: 'c1'),
        ManagementItem(
            key: ManagementKey(kind: ManagementKind.camera, id: 'c1'),
            name: '허브모듈 1',
            groupId: 'g',
            hardwareId: 'p4-hub',
            pairedId: 'd1'),
        ManagementItem(
            key: ManagementKey(kind: ManagementKind.device, id: 'd2'),
            name: '사육장 2',
            groupId: 'g2'),
      ]);
      await tester.pumpWidget(ProviderScope(
          overrides: [
            managementInventoryProvider.overrideWith((ref) async => inventory),
            fakeLcdNameSyncOverride(),
            redesignGroupRepositoryProvider.overrideWith((ref) =>
                RedesignGroupRepository(
                    loadRows: (_) async => [], rpc: (_, __) async => null)),
            deviceAddAccountProvider.overrideWithValue('a'),
            deviceWifiNameStoreProvider.overrideWithValue(_WifiNames({})),
          ],
          child: MaterialApp(
              theme: AppTheme.light,
              home: const DeviceDetailScreen(
                  kind: ManagementKind.camera, itemId: 'c1'))));
      await tester.pumpAndSettle();
      final infoRow = find.ancestor(
          of: find.text('management_device_info'), matching: find.byType(Row));
      expect(
          tester
              .widget<ManagementItemIcon>(find.descendant(
                  of: infoRow.first, matching: find.byType(ManagementItemIcon)))
              .hub,
          isTrue);
      expect(
          find.byKey(const Key('management_detail_hub_tag')), findsOneWidget);

      await tester.tap(find.text('management_group_setting'));
      await tester.pumpAndSettle();
      // 맨 위 줄(이 기기) — 허브모듈 아이콘 + 태그. 상세 화면은 뒤에 가려져
      // 찾기에서 빠진다.
      expect(
          tester
              .widgetList<ManagementItemIcon>(find.byType(ManagementItemIcon))
              .first
              .hub,
          isTrue);
      expect(
          find.widgetWithText(AppTag, 'management_kind_hub'), findsOneWidget);
      List<(ManagementKind, bool)> rowIcons(String name) => tester
          .widgetList<ManagementItemIcon>(find.descendant(
              of: find
                  .ancestor(of: find.text(name), matching: find.byType(Row))
                  .first,
              matching: find.byType(ManagementItemIcon)))
          .map((icon) => (icon.kind, icon.hub))
          .toList();
      expect(rowIcons('hub group'),
          [(ManagementKind.device, true), (ManagementKind.pet, false)]);
      expect(rowIcons('nano group'), [
        (ManagementKind.device, false),
        (ManagementKind.camera, false),
        (ManagementKind.pet, false),
      ]);
    });
  });

  testWidgets('group-add CTA is hidden for only single-member groups',
      (tester) async {
    final inventory = ManagementInventory(groups: [
      const ManagementGroup(id: 'g', name: 'saved')
    ], items: [
      const ManagementItem(
          key: ManagementKey(kind: ManagementKind.camera, id: 'c'),
          name: 'camera',
          groupId: 'g')
    ]);
    await tester.pumpWidget(ProviderScope(
        overrides: [
          managementInventoryProvider.overrideWith((ref) async => inventory)
        ],
        child: MaterialApp(
            theme: AppTheme.light, home: const DeviceManagementScreen())));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('management_add_group')), findsNothing);
    expect(find.text('saved'), findsOneWidget);
  });
  testWidgets(
      'device power stays ON and sends no write even when OFF is tapped',
      (tester) async {
    var calls = 0;
    final inventory = ManagementInventory(groups: [], items: [
      const ManagementItem(
          key: ManagementKey(kind: ManagementKind.device, id: 'd'),
          name: 'device',
          isOnline: false)
    ]);
    final repo = RedesignGroupRepository(
        loadRows: (_) async => [],
        rpc: (_, __) async {
          calls++;
          return null;
        });
    await tester.pumpWidget(ProviderScope(
        overrides: [
          managementInventoryProvider.overrideWith((ref) async => inventory),
          fakeLcdNameSyncOverride(),
          redesignGroupRepositoryProvider.overrideWith((ref) => repo),
        ],
        child: MaterialApp(
            theme: AppTheme.light,
            home: const DeviceDetailScreen(
                kind: ManagementKind.device, itemId: 'd'))));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('management_power_off')));
    expect(calls, 0);
    expect(find.byKey(const Key('management_power_on')), findsOneWidget);
    expect(find.text('management_offline'), findsNothing);
  });
  testWidgets('canceling a cross-group move keeps the original selected member',
      (tester) async {
    final inventory = ManagementInventory(groups: [
      const ManagementGroup(id: 'g', name: 'Group'),
      const ManagementGroup(id: 'old', name: 'Old')
    ], items: [
      const ManagementItem(
          key: ManagementKey(kind: ManagementKind.camera, id: 'a'),
          name: 'Original',
          groupId: 'g'),
      const ManagementItem(
          key: ManagementKey(kind: ManagementKind.camera, id: 'b'),
          name: 'Candidate',
          groupId: 'old')
    ]);
    final repo = RedesignGroupRepository(
        loadRows: (_) async => [], rpc: (_, __) async => null);
    await tester.pumpWidget(ProviderScope(
        overrides: [
          managementInventoryProvider.overrideWith((ref) async => inventory),
          fakeLcdNameSyncOverride(),
          redesignGroupRepositoryProvider.overrideWith((ref) => repo),
        ],
        child: MaterialApp(
            theme: AppTheme.light,
            home: const GroupEditorScreen(groupId: 'g'))));
    await tester.pumpAndSettle();
    await tester.tap(find.text('management_add_change'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Candidate'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('management_cancel'));
    await tester.pumpAndSettle();
    final rows =
        tester.widgetList<ManagementItemRow>(find.byType(ManagementItemRow));
    expect(
        rows.firstWhere((row) => row.item.name == 'Original').selected, isTrue);
    expect(rows.firstWhere((row) => row.item.name == 'Candidate').selected,
        isFalse);
  });
  for (final groupEditor in [false, true]) {
    for (final save in [false, true]) {
      testWidgets(
          '${groupEditor ? 'group' : 'device'} dirty editor ${save ? 'save' : 'confirmed discard'} pops once',
          (tester) async {
        var writes = 0;
        final inventory = ManagementInventory(groups: [
          const ManagementGroup(id: 'g', name: 'Group')
        ], items: [
          const ManagementItem(
              key: ManagementKey(kind: ManagementKind.device, id: 'd'),
              name: 'Device',
              groupId: 'g')
        ]);
        final repo = RedesignGroupRepository(
            loadRows: (_) async => [],
            rpc: (name, params) async {
              writes++;
              return name == 'redesign_save_group_v1'
                  ? {'group_id': 'g'}
                  : {'id': 'd'};
            });
        final router = GoRouter(routes: [
          GoRoute(
              path: '/',
              builder: (_, __) => const Scaffold(body: Text('home-marker'))),
          GoRoute(
              path: '/edit',
              builder: (_, __) => groupEditor
                  ? const GroupEditorScreen(groupId: 'g')
                  : const DeviceDetailScreen(
                      kind: ManagementKind.device, itemId: 'd')),
        ]);
        addTearDown(router.dispose);
        await tester.pumpWidget(ProviderScope(
            overrides: [
              managementInventoryProvider
                  .overrideWith((ref) async => inventory),
              fakeLcdNameSyncOverride(),
              redesignGroupRepositoryProvider.overrideWith((ref) => repo),
              managementMutationCompletedProvider.overrideWithValue(() {}),
            ],
            child: MaterialApp.router(
                theme: AppTheme.light, routerConfig: router)));
        router.push('/edit');
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextFormField), 'Changed');
        await tester.pumpAndSettle();
        if (save) {
          await tester.tap(find.text('management_done'));
        } else {
          final context = tester.element(find.byType(TextFormField));
          Navigator.of(context).maybePop();
          await tester.pumpAndSettle();
          expect(find.text('management_discard'), findsOneWidget);
          await tester.tap(find.text('management_confirm'));
        }
        await tester.pumpAndSettle();
        expect(find.text('home-marker'), findsOneWidget);
        expect(find.byType(AlertDialog), findsNothing);
        expect(writes, save ? 1 : 0);
      });
    }
  }
  for (final kind in ManagementKind.values) {
    testWidgets('group member ${kind.name} opens its own detail without saving',
        (tester) async {
      var writes = 0;
      final item = ManagementItem(
          key: ManagementKey(kind: kind, id: 'member'),
          name: 'Member',
          groupId: 'g');
      final inventory = ManagementInventory(
          groups: [const ManagementGroup(id: 'g', name: 'Group')],
          items: [item]);
      final repo = RedesignGroupRepository(
          loadRows: (_) async => [],
          rpc: (_, __) async {
            writes++;
            return null;
          });
      final route = kind == ManagementKind.pet
          ? '/pets/member/edit' // 루트 화면은 셸 밖 개체 경로(2026-09-16)
          : '/devices/${kind.name}/member';
      final router = GoRouter(routes: [
        GoRoute(
            path: '/',
            builder: (_, __) => const GroupEditorScreen(groupId: 'g')),
        GoRoute(
            path: route,
            builder: (_, __) =>
                const Scaffold(body: Text('member-destination')))
      ]);
      addTearDown(router.dispose);
      await tester.pumpWidget(ProviderScope(
          overrides: [
            managementInventoryProvider.overrideWith((ref) async => inventory),
            fakeLcdNameSyncOverride(),
            redesignGroupRepositoryProvider.overrideWith((ref) => repo)
          ],
          child:
              MaterialApp.router(theme: AppTheme.light, routerConfig: router)));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Member'));
      await tester.pumpAndSettle();
      expect(find.text('member-destination'), findsOneWidget);
      expect(writes, 0);
    });
  }
  testWidgets('remove from group lives in settings and cancel sends no write',
      (tester) async {
    var writes = 0;
    final inventory = ManagementInventory(groups: [
      const ManagementGroup(id: 'g', name: 'Group')
    ], items: [
      const ManagementItem(
          key: ManagementKey(kind: ManagementKind.device, id: 'd'),
          name: 'Device',
          groupId: 'g')
    ]);
    final repo = RedesignGroupRepository(
        loadRows: (_) async => [],
        rpc: (_, __) async {
          writes++;
          return null;
        });
    final router = GoRouter(routes: [
      GoRoute(
          path: '/',
          builder: (_, __) => const DeviceDetailScreen(
              kind: ManagementKind.device, itemId: 'd'))
    ]);
    addTearDown(router.dispose);
    await tester.pumpWidget(ProviderScope(overrides: [
      managementInventoryProvider.overrideWith((ref) async => inventory),
      fakeLcdNameSyncOverride(),
      redesignGroupRepositoryProvider.overrideWith((ref) => repo)
    ], child: MaterialApp.router(theme: AppTheme.light, routerConfig: router)));
    await tester.pumpAndSettle();
    expect(find.text('management_remove_group'), findsNothing);
    await tester.tap(find.text('management_group_setting'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('management_remove_group'));
    await tester.pumpAndSettle();
    expect(find.text('management_remove_confirm'), findsOneWidget);
    await tester.tap(find.text('management_cancel'));
    await tester.pumpAndSettle();
    expect(writes, 0);
    expect(find.text('Device'), findsWidgets);
  });

  // 기기 상세 "연결된 네트워크"(2026-11-19, Figma 1913:7413·7510) — 누르면 그
  // 기기를 미리 체크한 네트워크 관리. 지우고 다시 등록하면 새 기기가 된다.
  for (final kind in [ManagementKind.device, ManagementKind.camera]) {
    testWidgets('${kind.name} 상세의 연결된 네트워크는 그 기기를 미리 체크한 네트워크 관리를 연다',
        (tester) async {
      final inventory = ManagementInventory(groups: [], items: [
        ManagementItem(
            key: ManagementKey(kind: kind, id: 'row'),
            name: '기기 3',
            isOnline: false)
      ]);
      Object? pushed;
      final router = GoRouter(routes: [
        GoRoute(
            path: '/',
            builder: (_, __) => DeviceDetailScreen(kind: kind, itemId: 'row')),
        GoRoute(
            path: '/devices/network',
            builder: (_, state) {
              pushed = state.extra;
              return const SizedBox();
            }),
      ]);
      await tester.pumpWidget(ProviderScope(
          overrides: [
            managementInventoryProvider.overrideWith((ref) async => inventory),
            fakeLcdNameSyncOverride(),
            redesignGroupRepositoryProvider.overrideWith((ref) =>
                RedesignGroupRepository(
                    loadRows: (_) async => [], rpc: (_, __) async => null)),
            deviceAddAccountProvider.overrideWithValue('a'),
            deviceWifiNameStoreProvider.overrideWithValue(
                _WifiNames({('a', PairTargetKind.device, 'row'): 'home_2.4G'})),
          ],
          child:
              MaterialApp.router(theme: AppTheme.light, routerConfig: router)));
      await tester.pumpAndSettle();
      final button = find.byKey(const Key('device_wifi_change'));
      if (kind == ManagementKind.device && !kWifiChangeDeviceEnabled) {
        expect(button, findsNothing);
        return;
      }
      expect(
          find.descendant(
              of: button, matching: find.text('network_manage_connected')),
          findsOneWidget);
      // 오프라인이면 기억한 이름(사육장 home_2.4G)이 있어도 '추가하기'
      // (Figma 1913:7510, 2026-11-19 리뷰).
      final name =
          tester.widget<Text>(find.byKey(const Key('device_wifi_name')));
      expect(name.data, 'network_manage_add');
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(pushed, 'row');
    });
  }

  Future<void> pumpDetail(WidgetTester tester, ManagementItem item,
      {Map<(String, PairTargetKind, String), String> names = const {
        ('a', PairTargetKind.camera, 'row'): 'local_ssid'
      }}) async {
    await tester.pumpWidget(ProviderScope(
        key: UniqueKey(),
        overrides: [
          managementInventoryProvider.overrideWith(
              (ref) async => ManagementInventory(groups: [], items: [item])),
          fakeLcdNameSyncOverride(),
          redesignGroupRepositoryProvider.overrideWith((ref) =>
              RedesignGroupRepository(
                  loadRows: (_) async => [], rpc: (_, __) async => null)),
          deviceAddAccountProvider.overrideWithValue('a'),
          deviceWifiNameStoreProvider.overrideWithValue(_WifiNames({...names})),
        ],
        child: MaterialApp(
            theme: AppTheme.light,
            home: DeviceDetailScreen(kind: item.key.kind, itemId: 'row'))));
    await tester.pumpAndSettle();
  }

  // 리뷰(2026-09-28): 이 폰이 붙인 이름은 다른 폰에서 바꾸면 옛 이름이 된다 —
  // 기기가 보고한 이름(서버 wifi_ssid)이 오면 그 값이 우선이다.
  testWidgets('서버가 보고한 Wi-Fi 이름이 이 폰의 기억보다 우선이다', (tester) async {
    await pumpDetail(
        tester,
        const ManagementItem(
            key: ManagementKey(kind: ManagementKind.camera, id: 'row'),
            name: '카메라',
            wifiName: 'server_ssid'));
    expect(tester.widget<Text>(find.byKey(const Key('device_wifi_name'))).data,
        'server_ssid');
    await pumpDetail(
        tester,
        const ManagementItem(
            key: ManagementKey(kind: ManagementKind.camera, id: 'row'),
            name: '카메라'));
    expect(tester.widget<Text>(find.byKey(const Key('device_wifi_name'))).data,
        'local_ssid');
  });

  testWidgets('이름을 모르면 오프라인은 추가하기, 온라인·모름은 --', (tester) async {
    for (final (online, expected) in [
      (false, 'network_manage_add'),
      (true, '--'),
      (null, '--'),
    ]) {
      await pumpDetail(
          tester,
          ManagementItem(
              key: const ManagementKey(kind: ManagementKind.camera, id: 'row'),
              name: '카메라',
              isOnline: online),
          names: const {});
      expect(
          tester.widget<Text>(find.byKey(const Key('device_wifi_name'))).data,
          expected,
          reason: 'isOnline=$online');
    }
  });

  // Figma 1913:7510 — 네트워크 연결이 없으면 옛 이름을 알아도 '추가하기'.
  testWidgets('오프라인이면 기억한 이름·서버 이름이 있어도 추가하기', (tester) async {
    for (final wifiName in [null, 'server_ssid']) {
      await pumpDetail(
          tester,
          ManagementItem(
              key: const ManagementKey(kind: ManagementKind.camera, id: 'row'),
              name: '카메라',
              isOnline: false,
              wifiName: wifiName));
      expect(
          tester.widget<Text>(find.byKey(const Key('device_wifi_name'))).data,
          'network_manage_add',
          reason: 'wifiName=$wifiName');
    }
  });

  test('삭제 확인 문구는 [네트워크 관리]를 가리킨다', () {
    final ko = jsonDecode(File('assets/l10n/ko.json').readAsStringSync())
        as Map<String, dynamic>;
    final text = ko['management_delete_confirm_wifi'] as String;
    expect(text, contains('[네트워크 관리]'));
    expect(text, isNot(contains('Wi-Fi 바꾸기')));
    expect(ko['network_manage_connected'], '연결된 네트워크');
    expect(ko['network_manage_add'], '추가하기');
  });

  testWidgets('삭제 확인은 Wi-Fi 바꾸기가 있는 기기에만 그 안내를 붙인다', (tester) async {
    await pumpDetail(
        tester,
        const ManagementItem(
            key: ManagementKey(kind: ManagementKind.camera, id: 'row'),
            name: '카메라'));
    await tester.tap(find.text('management_delete_device'));
    await tester.pumpAndSettle();
    expect(find.text('management_delete_confirm_wifi'), findsOneWidget);
  });
}

class _WifiNames implements DeviceWifiNameStore {
  _WifiNames(this.values);
  final Map<(String, PairTargetKind, String), String> values;
  @override
  String? load(String account, PairTargetKind kind, String id) =>
      values[(account, kind, id)];
  @override
  Future<void> save(
          String account, PairTargetKind kind, String id, String ssid) async =>
      values[(account, kind, id)] = ssid;
  @override
  Stream<String?> watch(String account, PairTargetKind kind, String id) =>
      Stream.value(load(account, kind, id));
  @override
  Future<void> clearAll() async => values.clear();
}
