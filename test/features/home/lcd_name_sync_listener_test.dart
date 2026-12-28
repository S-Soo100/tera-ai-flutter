// 보고 있는 기기가 꺼짐→켜짐이 되면 대기 중인 LCD 이름을 보낸다. 카드와 기존 홈이
// 함께 들어도 한 번이다. 대기열 처리(LcdNameSync)는 진짜를 쓴다.
import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vivanaut/features/home/presentation/widgets/control/control_parts.dart'
    show ScheduleChevron;
import 'package:vivanaut/features/home/domain/enclosure_set.dart';
import 'package:vivanaut/features/home/presentation/home_screen.dart';
import 'package:vivanaut/features/home/presentation/home_set_providers.dart';
import 'package:vivanaut/features/home/presentation/widgets/lcd_name_sync_listener.dart';
import 'package:vivanaut/features/my_cage/data/lcd_name_sync.dart';
import 'package:vivanaut/features/my_cage/data/lcd_name_sync_store.dart';
import 'package:vivanaut/features/my_cage/domain/device.dart';
import 'package:vivanaut/features/my_cage/domain/lcd_screen_state.dart';
import 'package:vivanaut/features/my_cage/domain/redesign_management.dart';
import 'package:vivanaut/features/my_cage/presentation/lcd_name_sync_providers.dart';
import 'package:vivanaut/features/my_cage/presentation/supabase_module_providers.dart';
import 'package:vivanaut/features/my_cage/presentation/widgets/lcd_setting_tile.dart';

import 'home_card_fixtures.dart';

const _key = ManagementKey(kind: ManagementKind.device, id: 'd');

class _Store implements LcdNameSyncStore {
  final data = <String, LcdNameSyncEntry>{};
  @override
  LcdNameSyncEntry? load(String account, String id) => data[id];
  @override
  Future<void> save(String account, String id, LcdNameSyncEntry entry) async =>
      data[id] = entry;
  @override
  Future<void> remove(String account, String id) async => data.remove(id);
  @override
  Map<String, LcdNameSyncEntry> entries(String account) => Map.of(data);
  @override
  Future<void> clearAll() async => data.clear();
}

void main() {
  late _Store store;
  late List<(String, String)> sent;
  late List<String> probes;
  late StreamController<bool> link;

  setUp(() {
    store = _Store();
    sent = [];
    probes = [];
    link = StreamController.broadcast();
    addTearDown(link.close);
  });

  Future<void> pump(WidgetTester tester, Widget child,
      {LcdSupport support = LcdSupport.supported}) async {
    DeviceLinkStatus status(bool online) => DeviceLinkStatus(
        isOnline: online, lastSeenAt: null, lcdSupport: support);
    final sync = LcdNameSync(
        store: store,
        account: () => 'u',
        now: () => clock.now(),
        probe: (id) async {
          probes.add(id);
          return DeviceLinkStatus(
              isOnline: true, lastSeenAt: null, lcdSupport: support);
        },
        send: (id, text) async => sent.add((id, text)),
        inventory: () async => ManagementInventory(groups: const [], items: const [
              ManagementItem(
                  key: _key,
                  name: '거실')
            ]));
    await tester.pumpWidget(ProviderScope(
        overrides: [
          lcdNameSyncProvider.overrideWith((ref) => sync),
          lcdDisplayTextProvider.overrideWith((ref, id) => null),
          deviceLinkStatusProvider.overrideWith((ref, id) async* {
            yield status(false);
            yield* link.stream.map(status);
          }),
          currentSetProvider.overrideWith((ref) async => EnclosureSet(
              enclosure: cardGroup('g', '거실', day: 1),
              device: cardDevice('d', day: 1),
              camera: null,
              pet: null)),
        ],
        child: MaterialApp(home: Scaffold(body: Column(children: [child])))));
    await tester.pumpAndSettle();
  }

  Future<void> online(WidgetTester tester, bool value) async {
    link.add(value);
    await tester.pumpAndSettle();
  }

  const listener =
      LcdNameSyncListener(deviceId: 'd', child: Text('card'));

  testWidgets('연결이 돌아오면 대기 중인 이름을 한 번 보낸다', (tester) async {
    store.data['d'] = const LcdNameSyncEntry(owner: ItemOwner(_key));
    await pump(tester, listener);
    expect(find.text('card'), findsOneWidget);
    expect(sent, isEmpty);
    await online(tester, true);
    expect(sent, [('d', '거실')]);
  });

  testWidgets('카드와 기존 홈이 함께 들어도 한 번만 보낸다', (tester) async {
    store.data['d'] = const LcdNameSyncEntry(owner: ItemOwner(_key));
    await pump(tester, const Column(children: [listener, HomeLcdRow()]));
    expect(find.byKey(HomeLcdRow.rowKey), findsOneWidget);
    await online(tester, true);
    expect(sent, [('d', '거실')]);
    await online(tester, false);
    await online(tester, true);
    expect(sent, hasLength(1));
  });

  // Figma 1659:5686 — 줄 높이 52, 문구 + 4 + 화살표 칸 18.
  testWidgets('모듈 화면 설정 줄 — 높이 52, 문구와 화살표 사이 4', (tester) async {
    await pump(tester, const HomeLcdRow());
    final row = find.byKey(HomeLcdRow.rowKey);
    expect(tester.getSize(row).height, 52);
    final arrow = tester.getRect(
        find.descendant(of: row, matching: find.byType(ScheduleChevron)));
    final text = tester.getRect(
        find.descendant(of: row, matching: find.byType(Text)).last);
    expect(tester.getRect(row).right - arrow.right, 16);
    expect(arrow.left - text.right, 4);
  });

  testWidgets('대기가 없으면 조회하지 않는다', (tester) async {
    await pump(tester, const HomeLcdRow());
    await online(tester, true);
    expect(probes, isEmpty);
    expect(sent, isEmpty);
  });

  testWidgets('LCD 없는 허브는 줄이 없지만 연결 복귀는 듣는다', (tester) async {
    store.data['d'] = const LcdNameSyncEntry(owner: ItemOwner(_key));
    await pump(tester, const HomeLcdRow(), support: LcdSupport.noLcd);
    expect(find.byKey(HomeLcdRow.rowKey), findsNothing);
    await online(tester, true);
    expect(sent, isEmpty);
    expect(store.data, isEmpty);
  });
}
