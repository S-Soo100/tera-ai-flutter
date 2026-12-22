import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vivanaut/features/my_cage/presentation/supabase_module_providers.dart';
import 'package:vivanaut/features/home/domain/enclosure_set.dart';
import 'package:vivanaut/features/home/presentation/home_screen.dart';
import 'package:vivanaut/features/home/presentation/home_set_providers.dart';
import 'package:vivanaut/features/my_cage/domain/device.dart';
import 'package:vivanaut/features/my_cage/domain/enclosure.dart';
import 'package:vivanaut/features/my_cage/data/lcd_repository.dart';
import 'package:vivanaut/features/my_cage/data/lcd_text_store.dart';
import 'package:vivanaut/features/my_cage/data/redesign_group_repository.dart';
import 'package:vivanaut/features/my_cage/domain/lcd_text.dart';
import 'package:vivanaut/features/my_cage/domain/redesign_management.dart';
import 'package:vivanaut/features/my_cage/presentation/device_management_controller.dart';
import 'package:vivanaut/features/my_cage/presentation/widgets/lcd_setting_tile.dart';

import '../../helpers/fake_lcd_name_sync.dart';

/// LCD 문구 화면([showLcdSheet]) + 홈 줄(`HomeLcdRow`)의 문구 표시.
///
/// 2026-11-03부터 홈 줄은 모듈 화면 설정 화면으로 가고, 문구 화면은 그 화면의
/// '화면 표시 문구' 줄에서 연다 — 여기선 같은 호출을 하는 [_Opener]로 연다.
///
/// 2026-12-18부터 문구 화면은 사육장 이름 편집기다 — 이름을 저장하고 LCD
/// 맞추기를 대기열([FakeLcdNameSync])에 맡긴다. 화면이 LCD로 직접 보내지 않는다.
///
/// 네트워크를 타지 않는 대역. 호출 기록으로 "LCD로 직접 가지 않는가"를 본다.
class _FakeLcdRepo implements LcdRepository {
  final List<String> calls = [];

  @override
  Future<void> setText(String deviceId, String text) async {
    calls.add('set:$deviceId:$text');
  }

  @override
  Future<void> clear(String deviceId) async {
    calls.add('clear:$deviceId');
  }

  // 모듈 화면 설정 호출(2026-11-03)은 문구 시트가 쓰지 않는다.
  @override
  Object? noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName}');
}

/// 앱 재시작을 흉내 내려고 ProviderScope 밖에서 살아남는 메모리 저장소.
class _MemoryLcdTextStore implements LcdTextStore {
  final Map<String, String> values = {};
  final _changes = StreamController<String>.broadcast();

  String _key(String account, String deviceId) => '$account/$deviceId';

  @override
  String? load(String account, String deviceId) =>
      values[_key(account, deviceId)];

  @override
  Future<void> save(String account, String deviceId, String text) async {
    values[_key(account, deviceId)] = text;
    _changes.add(_key(account, deviceId));
  }

  @override
  Stream<String?> watch(String account, String deviceId) async* {
    yield load(account, deviceId);
    yield* _changes.stream
        .where((k) => k == _key(account, deviceId))
        .map((_) => load(account, deviceId));
  }

  @override
  Future<void> clearAll() async => values.clear();
}

/// 기본 사육장 이름(그룹 밖 사육장 d1).
const _name = '사육장 1';

/// 사육장 이름 대역 — 이름 저장 RPC를 기록하고, 저장하면 다음 조회부터 바뀐
/// 이름을 돌려준다(서버처럼). ProviderScope 밖에서 살아남아 재시작도 흉내 낸다.
class _Management {
  _Management(
      {List<Map<String, Object?>>? groups,
      List<Map<String, Object?>>? devices,
      List<Map<String, Object?>>? cameras})
      : groups = groups ?? [],
        devices = devices ??
            [
              {'id': 'd1', 'name': _name}
            ],
        cameras = cameras ?? [];

  final List<Map<String, Object?>> groups;
  final List<Map<String, Object?>> devices;
  final List<Map<String, Object?>> cameras;

  /// `rename:<kind>:<id>:<name>` / `saveGroup:<group>:<name>`.
  final calls = <String>[];

  /// 그룹 저장 RPC 인자.
  final saved = <Map<String, Object?>>[];
  bool fail = false;
  Completer<void>? pending;
  final sync = FakeLcdNameSync();

  RedesignGroupRepository get repo => RedesignGroupRepository(
      loadRows: (table) async => switch (table) {
            'enclosures' => groups,
            'devices' => devices,
            'cameras' => cameras,
            _ => <Map<String, Object?>>[],
          },
      rpc: (name, params) async {
        switch (name) {
          case 'redesign_rename_item_v1':
            final kind = params['p_kind'];
            final id = params['p_item_id'];
            final value = params['p_name'];
            calls.add('rename:$kind:$id:$value');
            await pending?.future;
            if (fail) throw const ManagementFailure('management_save_failed');
            for (final row in kind == 'camera' ? cameras : devices) {
              if (row['id'] == id) row['name'] = value;
            }
            // 서버 트리거처럼 허브 짝 사육장 행 이름도 함께 바꾼다.
            if (kind == 'camera') {
              final pair = cameras
                  .where((c) => c['id'] == id)
                  .map((c) => c['device_id'])
                  .firstOrNull;
              for (final row in devices) {
                if (row['id'] == pair) row['name'] = value;
              }
            }
            return {'id': id};
          case 'redesign_save_group_v1':
            calls.add('saveGroup:${params['p_group_id']}:${params['p_name']}');
            saved.add(params);
            await pending?.future;
            if (fail) throw const ManagementFailure('management_save_failed');
            for (final row in groups) {
              if (row['id'] == params['p_group_id']) {
                row['name'] = params['p_name'];
              }
            }
            return {'group_id': params['p_group_id']};
        }
        throw UnimplementedError(name);
      });

  List<Override> get overrides => [
        redesignGroupRepositoryProvider.overrideWith((ref) => repo),
        fakeLcdNameSyncOverride(sync),
      ];
}

const _openKey = Key('open_lcd_sheet');

/// 모듈 화면 설정의 '화면 표시 문구' 줄과 같은 호출로 문구 화면을 연다.
class _Opener extends ConsumerWidget {
  const _Opener();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final device = ref.watch(currentSetProvider).valueOrNull?.device;
    if (device == null) return const SizedBox.shrink();
    return TextButton(
        key: _openKey,
        onPressed: () => showLcdSheet(context, ref, device.id),
        child: const Text('open'));
  }
}

const _host = Scaffold(body: Column(children: [HomeLcdRow(), _Opener()]));

Future<void> _pump(WidgetTester tester, _FakeLcdRepo repo,
    {String? deviceId = 'd1',
    String? hardwareId,
    LcdTextStore? store,
    String account = 'u1',
    Stream<DeviceLinkStatus?>? link,
    _Management? management,
    bool online = true}) async {
  await tester.pumpWidget(
    ProviderScope(
      // 재시작 흉내 — 같은 위치에 새 scope를 끼우면 provider 상태가 남는다.
      key: UniqueKey(),
      overrides: [
        ...(management ?? _Management()).overrides,
        lcdRepositoryProvider.overrideWithValue(repo),
        lcdTextStoreProvider.overrideWithValue(store ?? _MemoryLcdTextStore()),
        lcdTextAccountProvider.overrideWithValue(account),
        deviceLinkStatusProvider.overrideWith((ref, id) =>
            link ??
            Stream.value(DeviceLinkStatus(isOnline: online, lastSeenAt: null))),
        moduleOnlineProvider.overrideWith((ref, id) => online),
        currentSetProvider.overrideWith((ref) async => deviceId == null
            ? null
            : EnclosureSet(
                enclosure: Enclosure(
                    id: 'e1', name: '1번', createdAt: DateTime(2026, 8, 1)),
                device: Device(
                    id: deviceId,
                    ownerId: null,
                    enclosureId: null,
                    name: null,
                    hardwareId: hardwareId,
                    isOnline: online,
                    lastSeenAt: null),
                camera: null,
                pet: null,
              )),
      ],
      child: const MaterialApp(home: _host),
    ),
  );
  await tester.pumpAndSettle();
}

/// 전체 화면 좌표 검사용 — 온라인 기기 d1 하나가 있는 세트. LCD에는 이미
/// 사육장 이름이 떠 있다(손대지 않으면 완료 비활성).
List<Override> _fullScreenOverrides(_FakeLcdRepo repo) => [
      ..._Management().overrides,
      lcdRepositoryProvider.overrideWithValue(repo),
      lcdTextStoreProvider.overrideWithValue(_MemoryLcdTextStore()),
      lcdTextAccountProvider.overrideWithValue('u1'),
      deviceLinkStatusProvider.overrideWith((ref, id) => Stream.value(
          DeviceLinkStatus(
              isOnline: true,
              lastSeenAt: null,
              lcd: DeviceLcdText(
                  text: _name, updatedAt: DateTime.utc(2026, 12, 1))))),
      moduleOnlineProvider.overrideWith((ref, id) => true),
      currentSetProvider.overrideWith((ref) async => EnclosureSet(
          enclosure: Enclosure(
              id: 'e1', name: '1번', createdAt: DateTime(2026, 8, 1)),
          device: Device(
              id: 'd1',
              ownerId: null,
              enclosureId: null,
              name: null,
              isOnline: true,
              lastSeenAt: null),
          camera: null,
          pet: null)),
    ];

void main() {
  testWidgets('적용을 누르면 현재 기기 이름을 저장하고 LCD 맞추기를 맡긴다',
      (tester) async {
    final repo = _FakeLcdRepo();
    final management = _Management();
    await _pump(tester, repo, management: management);

    await tester.tap(find.byKey(_openKey));
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const Key('lcd_text_field')), '밥 6시');
    await tester.pump();
    await tester.tap(find.byKey(const Key('lcd_apply')));
    await tester.pumpAndSettle();

    expect(management.calls, ['rename:device:d1:밥 6시']);
    expect(management.sync.requests, [
      ('d1', const ItemOwner(ManagementKey(kind: ManagementKind.device, id: 'd1')))
    ]);
    expect(repo.calls, isEmpty, reason: 'LCD로는 대기열이 보낸다');
    expect(find.byType(SnackBar), findsOneWidget);
  });

  testWidgets('10자 상한 — 붙여넣기 후 저장도 10자 이내다', (tester) async {
    final repo = _FakeLcdRepo();
    final management = _Management();
    await _pump(tester, repo, management: management);

    await tester.tap(find.byKey(_openKey));
    await tester.pumpAndSettle();

    await tester.enterText(find.byKey(const Key('lcd_text_field')), 'a' * 80);
    await tester.pump();
    final field =
        tester.widget<TextField>(find.byKey(const Key('lcd_text_field')));
    expect(field.controller!.text.length, 10);
    await tester.tap(find.byKey(const Key('lcd_apply')));
    await tester.pumpAndSettle();
    expect(management.calls, ['rename:device:d1:${'a' * 10}']);
  });

  testWidgets('실패하면 시트를 닫지 않고 사유를 보여준다', (tester) async {
    final repo = _FakeLcdRepo();
    final management = _Management()..fail = true;
    await _pump(tester, repo, management: management);

    await tester.tap(find.byKey(_openKey));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('lcd_text_field')), '재시도 문구');
    await tester.pump();
    await tester.tap(find.byKey(const Key('lcd_apply')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('lcd_text_field')), findsOneWidget,
        reason: '시트가 열린 채여야 재시도할 수 있다');
    expect(find.byType(SnackBar), findsOneWidget);
    final field =
        tester.widget<TextField>(find.byKey(const Key('lcd_text_field')));
    expect(field.controller!.text, '재시도 문구');
    expect(field.readOnly, isFalse);
    await tester.tap(find.byKey(const Key('lcd_apply')));
    await tester.pumpAndSettle();
    expect(management.calls,
        ['rename:device:d1:재시도 문구', 'rename:device:d1:재시도 문구']);
  });

  testWidgets('10자를 넘긴 새 이름은 자르지 않고 막는다', (tester) async {
    final repo = _FakeLcdRepo();
    final management = _Management();
    await _pump(tester, repo, management: management);
    await tester.tap(find.byKey(_openKey));
    await tester.pumpAndSettle();

    final field =
        tester.widget<TextField>(find.byKey(const Key('lcd_text_field')));
    field.controller!.text = '1234 6789 12345';
    await tester.pump();
    await tester.tap(find.byKey(const Key('lcd_apply')));
    await tester.pumpAndSettle();

    // 잘라서 몰래 저장하지 않는다 — 이름 규칙 문구를 보이고 저장하지 않는다.
    expect(management.calls, isEmpty);
    expect(management.sync.requests, isEmpty);
    expect(find.text('management_name_length'), findsOneWidget);
  });

  testWidgets('10자 규칙 전의 긴 이름은 손대지 않고 완료하면 LCD만 맞춘다',
      (tester) async {
    final repo = _FakeLcdRepo();
    final management = _Management(devices: [
      {'id': 'd1', 'name': 'terra-cb7d7864'}
    ]);
    await _pump(tester, repo, management: management);
    await tester.tap(find.byKey(_openKey));
    await tester.pumpAndSettle();
    expect(
        tester
            .widget<TextField>(find.byKey(const Key('lcd_text_field')))
            .controller!
            .text,
        'terra-cb7d7864');

    await tester.tap(find.byKey(const Key('lcd_apply')));
    await tester.pumpAndSettle();
    expect(management.calls, isEmpty, reason: '이름을 잘라 저장하지 않는다');
    expect(management.sync.requests, hasLength(1));
  });

  testWidgets('전송 중 연속 적용은 한 번만 보내고 입력을 잠근다', (tester) async {
    final pending = Completer<void>();
    final repo = _FakeLcdRepo();
    final management = _Management()..pending = pending;
    await _pump(tester, repo, management: management);
    await tester.tap(find.byKey(_openKey));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('lcd_text_field')), '전송 문구');
    await tester.pump();

    final apply =
        tester.widget<FilledButton>(find.byKey(const Key('lcd_apply')));
    apply.onPressed!();
    apply.onPressed!();
    await tester.pump();

    expect(management.calls, ['rename:device:d1:전송 문구']);
    expect(
        tester
            .widget<TextField>(find.byKey(const Key('lcd_text_field')))
            .readOnly,
        isTrue);
    expect(
        tester
            .widget<FilledButton>(find.byKey(const Key('lcd_apply')))
            .onPressed,
        isNull);

    pending.complete();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('lcd_text_field')), findsNothing);
  });

  testWidgets('기기가 없는 세트에서는 로우를 그리지 않는다', (tester) async {
    final repo = _FakeLcdRepo();
    await _pump(tester, repo, deviceId: null);

    expect(find.byKey(HomeLcdRow.rowKey), findsNothing);
  });

  testWidgets('P08 전체 화면 좌표 — 그림 자리 118, 안내 305, 입력 359, 완료 696 단독',
      (tester) async {
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final repo = _FakeLcdRepo();
    await tester.pumpWidget(ProviderScope(
        overrides: _fullScreenOverrides(repo),
        child: MaterialApp(
            builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(
                    padding: const EdgeInsets.only(top: 62, bottom: 34)),
                child: child!),
            home: _host)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(_openKey));
    await tester.pumpAndSettle();
    expect(find.byType(BottomSheet), findsNothing);
    expect(tester.getRect(find.byKey(const Key('lcd_illustration_slot'))),
        const Rect.fromLTWH(24, 118, 345, 171));
    expect(tester.getRect(find.text('lcd_screen_description')).top, 305);
    // 번역 없는 테스트라 안내가 1줄(원본 2줄 → 359). 상대 간격 16으로 확인.
    final field = tester.getRect(find.byKey(const Key('lcd_field')));
    expect(field.top,
        tester.getRect(find.text('lcd_screen_description')).bottom + 16);
    expect(field.height, 65);
    // Figma 1659:5764 — 입력칸 아래 8에 안내 한 줄(x24, 12/500 #949090).
    final hint = tester.getRect(find.byKey(const Key('lcd_unique_hint')));
    expect(hint.top, field.bottom + 8);
    expect(hint.left, 24);
    final hintText =
        tester.widget<Text>(find.byKey(const Key('lcd_unique_hint')));
    expect(hintText.data, 'lcd_text_unique_hint');
    expect(hintText.style?.fontSize, 12);
    expect(hintText.style?.color, const Color(0xFF949090));
    expect(tester.getRect(find.byKey(const Key('lcd_counter'))).right,
        closeTo(364, 0.5));
    expect(find.text('5/10'), findsOneWidget);
    expect(tester.getRect(find.byKey(const Key('lcd_apply'))),
        const Rect.fromLTWH(12, 696, 369, 56));
    // 수정 없음(이름 = LCD 문구)이면 완료 비활성, 입력하면 활성.
    expect(
        tester
            .widget<FilledButton>(find.byKey(const Key('lcd_apply')))
            .onPressed,
        isNull);
    await tester.enterText(find.byKey(const Key('lcd_text_field')), '도도도네 집');
    await tester.pump();
    expect(find.text('6/10'), findsOneWidget);
    expect(
        tester
            .widget<FilledButton>(find.byKey(const Key('lcd_apply')))
            .onPressed,
        isNotNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('작은 폰 키보드 — 입력칸과 아래 안내가 완료 버튼에 안 가린다', (tester) async {
    tester.view.physicalSize = const Size(375, 667);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(
        overrides: _fullScreenOverrides(_FakeLcdRepo()),
        child: MaterialApp(
            // 실기기처럼 키보드가 열리면 하단 안전영역(34)은 0으로 보고된다.
            builder: (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(
                    padding: EdgeInsets.only(
                        top: 62,
                        bottom: MediaQuery.of(context).viewInsets.bottom > 0
                            ? 0
                            : 34)),
                child: child!),
            home: _host)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(_openKey));
    await tester.pumpAndSettle();
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await tester.pumpAndSettle();
    await tester.showKeyboard(find.byKey(const Key('lcd_text_field')));
    await tester.pumpAndSettle();
    final cta = tester.getRect(find.byKey(const Key('lcd_apply')));
    expect(cta.bottom, closeTo(667 - 300 - 36, 0.5));
    expect(tester.getRect(find.byKey(const Key('lcd_field'))).bottom,
        lessThanOrEqualTo(cta.top));
    expect(tester.getRect(find.byKey(const Key('lcd_unique_hint'))).bottom,
        lessThanOrEqualTo(cta.top));
    expect(tester.takeException(), isNull);
  });

  testWidgets('처음 열면 사육장 이름이 채워져 있다', (tester) async {
    // Figma 1081:3160 — 입력칸에 이름이 #1E1E1E(= 실제 값)로 들어 있다.
    // 회색 예시("예: 밥 6시")는 원본에 없다. 2026-12-18부터 감지된 기기
    // ID(terra-…)가 아니라 사육장 이름이다.
    final repo = _FakeLcdRepo();
    await _pump(tester, repo, hardwareId: 'terra-cb7d7864');

    await tester.tap(find.byKey(_openKey));
    await tester.pumpAndSettle();

    expect(
        tester
            .widget<TextField>(find.byKey(const Key('lcd_text_field')))
            .controller!
            .text,
        _name);
    expect(find.text('5/10'), findsOneWidget);
    expect(
        tester
            .widget<TextField>(find.byKey(const Key('lcd_text_field')))
            .decoration!
            .hintText,
        isNull,
        reason: '예시 문구는 쓰지 않는다');
    expect(
        tester
            .widget<FilledButton>(find.byKey(const Key('lcd_apply')))
            .onPressed,
        isNotNull,
        reason: '채워진 값 그대로 보낼 수 있어야 한다');
    expect(tester.takeException(), isNull);
  });

  testWidgets('이름을 바꾸면 다시 열 때 바뀐 이름을 채운다', (tester) async {
    final repo = _FakeLcdRepo();
    final management = _Management();
    await _pump(tester, repo,
        hardwareId: 'terra-cb7d7864', management: management);

    await tester.tap(find.byKey(_openKey));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('lcd_text_field')), '도도네 집');
    await tester.pump();
    await tester.tap(find.byKey(const Key('lcd_apply')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(_openKey));
    await tester.pumpAndSettle();
    expect(
        tester
            .widget<TextField>(find.byKey(const Key('lcd_text_field')))
            .controller!
            .text,
        '도도네 집');
    expect(management.devices.single['name'], '도도네 집');
    expect(tester.takeException(), isNull);
  });

  testWidgets('이름 주인을 모르면 빈 칸으로 열고 완료를 막는다', (tester) async {
    final repo = _FakeLcdRepo();
    await _pump(tester, repo, management: _Management(devices: []));

    await tester.tap(find.byKey(_openKey));
    await tester.pumpAndSettle();
    expect(find.text('0/10'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('lcd_text_field')), '새 이름');
    await tester.pump();
    expect(
        tester
            .widget<FilledButton>(find.byKey(const Key('lcd_apply')))
            .onPressed,
        isNull);
    expect(tester.takeException(), isNull);
  });

  // 고객 문의(2026-10-06): LCD엔 바꾼 이름, 앱을 다시 켜면 기기 ID가 보였다.
  testWidgets('앱을 다시 켜면 입력칸은 이름, 홈 줄은 LCD가 확정한 것만 보인다',
      (tester) async {
    final store = _MemoryLcdTextStore();
    final repo = _FakeLcdRepo();
    final management = _Management();
    await _pump(tester, repo,
        hardwareId: 'terra-cb7d7864', store: store, management: management);
    await tester.tap(find.byKey(_openKey));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('lcd_text_field')), '도도네 집');
    await tester.pump();
    await tester.tap(find.byKey(const Key('lcd_apply')));
    await tester.pumpAndSettle();
    expect(find.text('도도네 집'), findsOneWidget, reason: '보낸 즉시 홈 줄 반영');

    // 아직 LCD에 가지 않았을 수 있으니 "성공 전송" 기록에는 쓰지 않는다.
    expect(store.load('u1', 'd1'), isNull);

    // 재시작 — provider 상태는 모두 새로 만들고 저장소(이름은 서버)만 남는다.
    // LCD 확정이 없으니 홈 줄은 새 이름을 반영된 것처럼 보이지 않는다.
    await _pump(tester, repo,
        hardwareId: 'terra-cb7d7864', store: store, management: management);
    expect(find.text('도도네 집'), findsNothing);
    expect(find.text('terra-cb7d7864'), findsOneWidget);

    await tester.tap(find.byKey(_openKey));
    await tester.pumpAndSettle();
    expect(
        tester
            .widget<TextField>(find.byKey(const Key('lcd_text_field')))
            .controller!
            .text,
        '도도네 집');
    expect(
        tester
            .widget<FilledButton>(find.byKey(const Key('lcd_apply')))
            .onPressed,
        isNotNull,
        reason: 'LCD가 아직 이름과 다르니 다시 맞출 수 있다');
    expect(tester.takeException(), isNull);
  });

  testWidgets('이름을 못 불러오면 안내와 다시 불러오기를 보인다', (tester) async {
    final repo = _FakeLcdRepo();
    final management = _Management(devices: []);
    await _pump(tester, repo, management: management);
    await tester.tap(find.byKey(_openKey));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('lcd_name_load_failed')), findsOneWidget);
    expect(
        tester
            .widget<FilledButton>(find.byKey(const Key('lcd_apply')))
            .onPressed,
        isNull);

    // 다시 불러와서 이름을 찾으면 안내가 사라지고 입력칸이 채워진다.
    management.devices.add({'id': 'd1', 'name': _name});
    await tester.tap(find.byKey(const Key('lcd_name_retry')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('lcd_name_load_failed')), findsNothing);
    expect(
        tester
            .widget<TextField>(find.byKey(const Key('lcd_text_field')))
            .controller!
            .text,
        _name);
  });

  testWidgets('다른 계정에는 이전 계정이 보낸 문구가 보이지 않는다', (tester) async {
    final store = _MemoryLcdTextStore();
    await store.save('u1', 'd1', '도도네 집');
    await _pump(tester, _FakeLcdRepo(),
        hardwareId: 'terra-cb7d7864', store: store, account: 'u2');
    expect(find.text('도도네 집'), findsNothing);
    expect(find.text('terra-cb7d7864'), findsOneWidget);
  });

  testWidgets('전송 실패면 문구를 저장하지 않는다', (tester) async {
    final store = _MemoryLcdTextStore();
    await _pump(tester, _FakeLcdRepo(),
        store: store, management: _Management()..fail = true);
    await tester.tap(find.byKey(_openKey));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('lcd_text_field')), '실패 문구');
    await tester.pump();
    await tester.tap(find.byKey(const Key('lcd_apply')));
    await tester.pumpAndSettle();
    expect(store.values, isEmpty);
  });

  group('서버 확정값(devices.lcd_text, 2026-10-07)', () {
    DeviceLinkStatus status(String? text, DateTime? at) => DeviceLinkStatus(
        isOnline: true,
        lastSeenAt: null,
        lcd: DeviceLcdText(text: text, updatedAt: at));
    final t0 = DateTime.utc(2026, 10, 7, 3);

    testWidgets('다른 폰에서 바꾼 문구도 서버 값으로 보인다', (tester) async {
      final store = _MemoryLcdTextStore();
      await store.save('u1', 'd1', '이 폰 옛 문구');
      await _pump(tester, _FakeLcdRepo(),
          hardwareId: 'terra-cb7d7864',
          store: store,
          link: Stream.value(status('다른 폰 문구', t0)));
      expect(find.text('다른 폰 문구'), findsOneWidget);
      expect(find.text('이 폰 옛 문구'), findsNothing);
    });

    testWidgets('보내면 즉시 새 문구, ACK가 오면 서버 값으로 이어진다', (tester) async {
      final link = StreamController<DeviceLinkStatus?>();
      addTearDown(link.close);
      await _pump(tester, _FakeLcdRepo(),
          store: _MemoryLcdTextStore(), link: link.stream);
      link.add(status('옛 문구', t0));
      await tester.pumpAndSettle();
      expect(find.text('옛 문구'), findsOneWidget);

      await tester.tap(find.byKey(_openKey));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('lcd_text_field')), '새 문구');
      await tester.pump();
      await tester.tap(find.byKey(const Key('lcd_apply')));
      await tester.pumpAndSettle();
      expect(find.text('새 문구'), findsOneWidget, reason: 'ACK 전에도 새 문구');

      link.add(status('새 문구', t0.add(const Duration(seconds: 2))));
      await tester.pumpAndSettle();
      expect(find.text('새 문구'), findsOneWidget);
      expect(find.text('옛 문구'), findsNothing);
    });

    testWidgets('30초 안에 ACK가 없으면 기기에 뜬 옛 문구로 돌아간다', (tester) async {
      final link = StreamController<DeviceLinkStatus?>();
      addTearDown(link.close);
      await _pump(tester, _FakeLcdRepo(),
          store: _MemoryLcdTextStore(), link: link.stream);
      link.add(status('옛 문구', t0));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(_openKey));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('lcd_text_field')), '새 문구');
      await tester.pump();
      await tester.tap(find.byKey(const Key('lcd_apply')));
      await tester.pumpAndSettle();
      expect(find.text('새 문구'), findsOneWidget);

      await tester.pump(kLcdPendingWindow);
      await tester.pumpAndSettle();
      expect(find.text('옛 문구'), findsOneWidget);
    });
  });

  // 2026-10-07 시뮬: 네트워크 복귀로 홈이 다시 만들어진 뒤 LCD 화면이 다시
  // 그려지면서 사라진 홈 줄의 ref를 읽어 앱 전체가 오류 화면이 됐다.
  testWidgets('홈 줄이 사라진 뒤 LCD 화면이 다시 그려져도 죽지 않는다', (tester) async {
    final showRow = ValueNotifier(true);
    addTearDown(showRow.dispose);
    final repo = _FakeLcdRepo();
    final management = _Management();
    await tester.pumpWidget(ProviderScope(
      overrides: [
        ...management.overrides,
        lcdRepositoryProvider.overrideWithValue(repo),
        lcdTextStoreProvider.overrideWithValue(_MemoryLcdTextStore()),
        lcdTextAccountProvider.overrideWithValue('u1'),
        deviceLinkStatusProvider.overrideWith((ref, id) => Stream.value(
            const DeviceLinkStatus(isOnline: true, lastSeenAt: null))),
        moduleOnlineProvider.overrideWith((ref, id) => true),
        currentSetProvider.overrideWith((ref) async => EnclosureSet(
            enclosure: Enclosure(
                id: 'e1', name: '1번', createdAt: DateTime(2026, 8, 1)),
            device: Device(
                id: 'd1',
                ownerId: null,
                enclosureId: null,
                name: null,
                isOnline: true,
                lastSeenAt: null),
            camera: null,
            pet: null)),
      ],
      child: ValueListenableBuilder<bool>(
          valueListenable: showRow,
          builder: (context, show, _) => MaterialApp(
              home: show ? _host : const Scaffold(body: SizedBox()))),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(_openKey));
    await tester.pumpAndSettle();

    showRow.value = false; // 홈 줄 폐기 + 앱 다시 그리기
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('lcd_text_field')), findsOneWidget);

    await tester.enterText(find.byKey(const Key('lcd_text_field')), '밥 6시');
    await tester.pump();
    await tester.tap(find.byKey(const Key('lcd_apply')));
    await tester.pumpAndSettle();
    expect(management.calls, ['rename:device:d1:밥 6시']);
  });


  // 2026-12-18 사용자 결정 D1~D9 — 문구 화면 = 사육장 이름 편집기.
  group('이름 편집(사육장 이름 = LCD 문구)', () {
    const deviceOwner =
        ItemOwner(ManagementKey(kind: ManagementKind.device, id: 'd1'));
    DeviceLinkStatus linkWith(String? lcd, {bool online = true}) =>
        DeviceLinkStatus(
            isOnline: online,
            lastSeenAt: null,
            lcd: DeviceLcdText(
                text: lcd, updatedAt: DateTime.utc(2026, 12, 1)));
    TextField field(WidgetTester tester) =>
        tester.widget<TextField>(find.byKey(const Key('lcd_text_field')));
    VoidCallback? apply(WidgetTester tester) => tester
        .widget<FilledButton>(find.byKey(const Key('lcd_apply')))
        .onPressed;
    Future<void> open(WidgetTester tester) async {
      await tester.tap(find.byKey(_openKey));
      await tester.pumpAndSettle();
    }

    Future<void> done(WidgetTester tester) async {
      await tester.tap(find.byKey(const Key('lcd_apply')));
      await tester.pumpAndSettle();
    }

    testWidgets('field starts with display name', (tester) async {
      // 그룹 안 사육장은 그룹 이름이 홈 이름이자 LCD 문구다.
      await _pump(tester, _FakeLcdRepo(),
          link: Stream.value(linkWith('누구네 집')),
          management: _Management(groups: [
            {'id': 'g1', 'name': '거실 사육장'}
          ], devices: [
            {'id': 'd1', 'name': _name, 'enclosure_id': 'g1'}
          ]));
      await open(tester);
      expect(field(tester).controller!.text, '거실 사육장');
    });

    testWidgets('untouched name with different lcd queues only',
        (tester) async {
      final repo = _FakeLcdRepo();
      final management = _Management();
      await _pump(tester, repo,
          link: Stream.value(linkWith('누구네 집')), management: management);
      await open(tester);
      expect(field(tester).controller!.text, _name);
      expect(apply(tester), isNotNull, reason: 'LCD가 이름과 달라 맞출 수 있다');
      await done(tester);
      expect(management.calls, isEmpty, reason: 'rename·saveGroup 0회');
      expect(management.sync.requests, [('d1', deviceOwner)]);
      expect(repo.calls, isEmpty);
      expect(find.text('lcd_sent'), findsOneWidget);
    });

    testWidgets('untouched name equal to lcd keeps done disabled',
        (tester) async {
      await _pump(tester, _FakeLcdRepo(),
          link: Stream.value(linkWith(_name)));
      await open(tester);
      expect(apply(tester), isNull);
    });

    testWidgets('counter shows N/10', (tester) async {
      await _pump(tester, _FakeLcdRepo());
      await open(tester);
      expect(find.text('5/10'), findsOneWidget);
      await tester.enterText(
          find.byKey(const Key('lcd_text_field')), '열 글자 넘는 긴 이름입니다');
      await tester.pump();
      expect(find.text('10/10'), findsOneWidget);
      expect(field(tester).maxLength, 10);
    });

    testWidgets('duplicate group name shows snackbar and does not save',
        (tester) async {
      final management = _Management(groups: [
        {'id': 'g1', 'name': '거실', 'created_at': '2026-01-01'},
        {'id': 'g2', 'name': '안방', 'created_at': '2026-01-02'},
      ], devices: [
        {'id': 'd1', 'name': _name, 'enclosure_id': 'g1'}
      ]);
      await _pump(tester, _FakeLcdRepo(), management: management);
      await open(tester);
      await tester.enterText(find.byKey(const Key('lcd_text_field')), '안방');
      await tester.pump();
      await done(tester);
      expect(find.text('management_name_duplicate'), findsOneWidget);
      expect(find.byKey(const Key('lcd_text_field')), findsOneWidget,
          reason: '화면 유지');
      expect(find.byKey(const Key('lcd_unique_hint')), findsOneWidget);
      expect(field(tester).readOnly, isFalse);
      expect(management.calls, isEmpty);
      expect(management.sync.requests, isEmpty);
    });

    testWidgets('grouped device saves group name then queues', (tester) async {
      final management = _Management(groups: [
        {'id': 'g1', 'name': '거실', 'created_at': '2026-01-01'},
      ], devices: [
        {'id': 'd1', 'name': _name, 'enclosure_id': 'g1'}
      ]);
      await _pump(tester, _FakeLcdRepo(), management: management);
      await open(tester);
      await tester.enterText(find.byKey(const Key('lcd_text_field')), '누구네 집');
      await tester.pump();
      await done(tester);
      expect(management.calls, ['saveGroup:g1:누구네 집']);
      expect(management.saved.single['p_device_id'], 'd1',
          reason: '구성원은 그대로 저장한다');
      expect(management.sync.requests, [('d1', const GroupOwner('g1'))]);
      expect(find.text('lcd_sent'), findsOneWidget);
    });

    testWidgets('ungrouped hub renames camera row', (tester) async {
      final management = _Management(devices: [
        {'id': 'd1', 'name': '허브 1'}
      ], cameras: [
        {'id': 'c1', 'name': '허브 1', 'device_id': 'd1'}
      ]);
      await _pump(tester, _FakeLcdRepo(), management: management);
      await open(tester);
      expect(field(tester).controller!.text, '허브 1');
      await tester.enterText(find.byKey(const Key('lcd_text_field')), '누구네 집');
      await tester.pump();
      await done(tester);
      expect(management.calls, ['rename:camera:c1:누구네 집']);
      expect(management.sync.requests, [
        ('d1',
            const ItemOwner(ManagementKey(kind: ManagementKind.camera, id: 'c1')))
      ]);
    });

    testWidgets('offline still saves and shows lcd_sent', (tester) async {
      final management = _Management();
      await _pump(tester, _FakeLcdRepo(),
          online: false,
          link: Stream.value(linkWith('옛 문구', online: false)),
          management: management);
      await open(tester);
      expect(find.byKey(const Key('lcd_offline_note')), findsNothing,
          reason: 'D9 — 꺼져 있어도 안내 줄이 없다');
      await tester.enterText(find.byKey(const Key('lcd_text_field')), '누구네 집');
      await tester.pump();
      expect(apply(tester), isNotNull, reason: 'D3 — 꺼져 있어도 저장한다');
      await done(tester);
      expect(management.calls, ['rename:device:d1:누구네 집']);
      expect(management.sync.requests, [('d1', deviceOwner)]);
      expect(find.text('lcd_sent'), findsOneWidget);
    });

    testWidgets('save failure shows lcd_name_failed and does not queue',
        (tester) async {
      final store = _MemoryLcdTextStore();
      final management = _Management()..fail = true;
      await _pump(tester, _FakeLcdRepo(), store: store, management: management);
      await open(tester);
      await tester.enterText(find.byKey(const Key('lcd_text_field')), '누구네 집');
      await tester.pump();
      await done(tester);
      expect(find.text('lcd_name_failed'), findsOneWidget);
      expect(management.sync.requests, isEmpty);
      expect(store.values, isEmpty);
      expect(find.byKey(const Key('lcd_text_field')), findsOneWidget);
    });
  });
}
