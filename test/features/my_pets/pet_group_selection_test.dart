import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vivanaut/core/theme/app_theme.dart';
import 'package:vivanaut/features/home/domain/enclosure_set.dart';
import 'package:vivanaut/features/home/presentation/home_set_providers.dart';
import 'package:vivanaut/features/my_cage/domain/enclosure.dart';
import 'package:vivanaut/features/my_cage/domain/redesign_management.dart';
import 'package:vivanaut/features/my_cage/presentation/device_management_controller.dart';
import 'package:vivanaut/features/my_cage/presentation/my_cage_providers.dart';
import 'package:vivanaut/features/my_cage/presentation/widgets/management_widgets.dart';
import 'package:vivanaut/features/my_pets/data/pet_repository.dart';
import 'package:vivanaut/features/my_pets/domain/pet.dart';
import 'package:vivanaut/features/my_pets/domain/pet_form_state.dart';
import 'package:vivanaut/features/my_pets/presentation/my_pets_providers.dart';
import 'package:vivanaut/features/my_pets/presentation/pet_add_screen.dart';
import 'package:vivanaut/features/my_pets/presentation/pet_form_providers.dart';
import 'package:vivanaut/features/my_pets/presentation/pet_form_route.dart';
import 'package:vivanaut/features/my_pets/presentation/widgets/pet_form_screen.dart';
import 'package:vivanaut/shared/widgets/figma_icon.dart';

class _Pets extends PetRepository {
  @override
  Future<void> clearPets() async {}
  @override
  List<Pet> getAllPets() => [];
}

class _Strings extends AssetLoader {
  const _Strings();
  @override
  Future<Map<String, dynamic>> load(String p, Locale l) async =>
      jsonDecode(File('assets/l10n/ko.json').readAsStringSync())
          as Map<String, dynamic>;
}

const _groups = [
  PetFormGroupOption(
      id: 'g1', name: '마뱀이네 집', number: 1, hasDevice: true, hasCamera: true),
  PetFormGroupOption(id: 'g2', name: '도도도의 집', number: 2, hasDevice: true),
];

/// Figma 1043:3649(그룹 선택) / 2619:23431(등록 완료) / 2619:23048(기기 한 대) /
/// 2619:23317(기기 여러 대) 실측 좌표.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await EasyLocalization.ensureInitialized();
    final f = FontLoader('Pretendard');
    for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
      f.addFont(rootBundle.load('assets/fonts/Pretendard-$w.otf'));
    }
    await f.load();
  });

  final saved = <(Pet, String?)>[];

  /// 다음 배정(그룹 있는 저장)이 실패할 횟수.
  var linkFailures = 0;

  /// 있으면 배정이 이것을 기다린다 — 저장 중 연속 누름 확인용.
  Completer<void>? linkGate;
  Future<void> persist(Pet pet, String? group) async {
    saved.add((pet, group));
    if (group == null) return;
    await linkGate?.future;
    if (linkFailures > 0) {
      linkFailures--;
      throw const PetFormValidationException('management_save_failed');
    }
  }

  Future<void> pump(WidgetTester tester,
      {List<PetFormGroupOption> groups = _groups}) async {
    saved.clear();
    linkFailures = 0;
    linkGate = null;
    tester.view.physicalSize = const Size(393, 852);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.binding.setSurfaceSize(const Size(393, 852));
    await tester.pumpWidget(ProviderScope(
        overrides: [
          petListProvider.overrideWith((ref) => PetListNotifier(_Pets(), null))
        ],
        child: EasyLocalization(
            supportedLocales: const [Locale('ko')],
            startLocale: const Locale('ko'),
            path: 'assets/l10n',
            assetLoader: const _Strings(),
            child: Builder(
                builder: (c) => MaterialApp(
                    theme: AppTheme.light,
                    locale: c.locale,
                    supportedLocales: c.supportedLocales,
                    localizationsDelegates: c.localizationDelegates,
                    builder: (c, child) => MediaQuery(
                        data: MediaQuery.of(c).copyWith(
                            padding:
                                const EdgeInsets.only(top: 62, bottom: 34)),
                        child: child!),
                    home: Builder(
                        builder: (context) => Scaffold(
                            body: TextButton(
                                onPressed: () => Navigator.of(context).push(
                                    MaterialPageRoute<void>(
                                        builder: (_) => PetFormScreen(groups: groups, onSave: persist))),
                                child: const Text('open')))))))));
    await tester.pumpAndSettle();
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  Future<void> openGroups(WidgetTester tester) async {
    await tester.scrollUntilVisible(find.text('그룹 설정'), 300,
        scrollable: find.byType(Scrollable).first);
    await tester.tap(find.text('그룹 설정'));
    await tester.pumpAndSettle();
  }

  testWidgets('group picker: full screen cards at Figma coordinates',
      (tester) async {
    await pump(tester);
    await openGroups(tester);
    expect(find.byType(BottomSheet), findsNothing);
    final title = tester.getRect(find.text('도마뱀을 어느 환경에서 키울까요?'));
    expect(title.top, 228);
    expect(tester.getRect(find.text('도마뱀의 활동 리포트를 받아볼수 있어요')).top, 257);
    final card1 =
        tester.getRect(find.byKey(const ValueKey('pet-form-group-g1')));
    expect(card1, const Rect.fromLTWH(24, 300, 345, 78));
    expect(tester.getRect(find.byKey(const ValueKey('pet-form-group-g2'))).top,
        386);
    expect(tester.getRect(find.text('그룹 1')).topLeft, const Offset(40, 312));
    expect(tester.getRect(find.text('마뱀이네 집')).topLeft, const Offset(40, 347));
    // 사육장 → 카메라 아이콘 36 x241/285, 체크 24 x329 y+27.
    final icons = find.descendant(
        of: find.byKey(const ValueKey('pet-form-group-g1')),
        matching: find.byWidgetPredicate(
            (w) => w is FigmaIcon && w.name.contains('check_box')));
    expect(tester.getRect(icons).topLeft, const Offset(329, 327));
    final circles = find.descendant(
        of: find.byKey(const ValueKey('pet-form-group-g1')),
        matching: find.byWidgetPredicate((w) =>
            w is Container && w.constraints?.maxWidth == 36 ||
            (w is SizedBox && w.width == 36)));
    expect(circles, findsNWidgets(2));
    expect(tester.getRect(circles.at(0)).left, 241);
    expect(tester.getRect(circles.at(1)).left, 285);

    // 미선택은 CTA 비활성, 카드 선택 후 활성 → 폼에 그룹 이름 반영.
    final confirm = find.byKey(const ValueKey('pet-form-group-confirm'));
    expect(tester.getRect(confirm), const Rect.fromLTWH(12, 696, 369, 56));
    expect(
        tester.getRect(find.byKey(const ValueKey('pet-form-group-later'))).top,
        752);
    expect(
        tester
            .widget<FilledButton>(find.descendant(
                of: confirm, matching: find.byType(FilledButton)))
            .onPressed,
        isNull);
    await tester.tap(find.byKey(const ValueKey('pet-form-group-g1')));
    await tester.pump();
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(find.text('도마뱀을 어느 환경에서 키울까요?'), findsNothing);
    expect(find.text('마뱀이네 집'), findsOneWidget);

    // 나중에 하기는 변경 없이 닫힌다(기존 선택 유지).
    await openGroups(tester);
    await tester.tap(find.byKey(const ValueKey('pet-form-group-g2')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('pet-form-group-later')));
    await tester.pumpAndSettle();
    expect(find.text('마뱀이네 집'), findsOneWidget);
    expect(find.text('도도도의 집'), findsNothing);
    expect(saved, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('new pet save shows the completion screen, edit just closes',
      (tester) async {
    // 기기가 든 그룹이 없다 — 그룹 없는 기기는 후보에 넣지 않는다(2026-12-24 결정).
    await pump(tester, groups: const [
      PetFormGroupOption(id: 'g1', name: '빈 집', number: 1),
    ]);
    await tester.enterText(find.byKey(const ValueKey('pet-form-name')), '도도');
    await tester.tap(find.byKey(const ValueKey('pet-form-species')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('크레스티드 게코').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('pet-form-save')));
    await tester.pumpAndSettle();
    expect(saved.length, 1);
    expect(find.byType(PetFormScreen), findsNothing);
    final icon = find.byWidgetPredicate(
        (w) => w is FigmaIcon && w.name == 'redesign_v2/check_circle');
    // Figma 2619:23431 — 체크 y298, 제목 y386, 부제 y415.
    final iconRect = tester.getRect(icon);
    expect((iconRect.left, iconRect.size), (164.5, const Size(64, 64)));
    expect(iconRect.top, closeTo(298, 0.5));
    expect(tester.getRect(find.text('도마뱀 추가 완료')).top, closeTo(386, 0.5));
    expect(
        tester.getRect(find.text('이어서 기기를 추가해 주세요')).top, closeTo(415, 0.5));
    expect(tester.getRect(find.byKey(const ValueKey('pet-form-done-devices'))),
        const Rect.fromLTWH(12, 696, 369, 56));
    expect(
        tester.getRect(find.byKey(const ValueKey('pet-form-done-later'))).top,
        752);
    await tester.tap(find.byKey(const ValueKey('pet-form-done-later')));
    await tester.pumpAndSettle();
    expect(find.text('open'), findsOneWidget);
    expect(saved.length, 1);
    expect(tester.takeException(), isNull);
  });

  const singleGroup = [
    PetFormGroupOption(
        id: 'g1',
        name: '마뱀이네 집',
        number: 1,
        hasDevice: true,
        hasCamera: true,
        deviceName: 'viva-iot-ㅁㅁㅁㅁ',
        cameraName: 'FB2_P4_CAM-ㅁㅁㅁㅁ'),
  ];

  Future<void> register(WidgetTester tester) async {
    // 그룹 선택 뒤엔 폼이 아래로 스크롤돼 위 칸들이 ListView 밖이다 — 끌어올린다.
    await tester.dragUntilVisible(find.byKey(const ValueKey('pet-form-name')),
        find.byType(Scrollable).first, const Offset(0, 300));
    await tester.enterText(find.byKey(const ValueKey('pet-form-name')), '도도');
    await tester.dragUntilVisible(
        find.byKey(const ValueKey('pet-form-species')),
        find.byType(Scrollable).first,
        const Offset(0, 300));
    await tester.tap(find.byKey(const ValueKey('pet-form-species')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('크레스티드 게코').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('pet-form-save')));
    await tester.pumpAndSettle();
  }

  Finder checkBox(String name) => find.byWidgetPredicate(
      (w) => w is FigmaIcon && w.name.startsWith('redesign_v2/$name'));
  final confirm = find.byKey(const ValueKey('pet-form-link-confirm'));
  VoidCallback? confirmAction(WidgetTester tester) => tester
      .widget<FilledButton>(
          find.descendant(of: confirm, matching: find.byType(FilledButton)))
      .onPressed;

  testWidgets('기기가 한 대면 등록 뒤 연결 확인(2619:23048) — 좌표·배정', (tester) async {
    await pump(tester, groups: singleGroup);
    await register(tester);
    expect(saved.length, 1);
    expect(find.byKey(const ValueKey('pet-form-done-devices')), findsNothing);
    expect(tester.getRect(find.text('도마뱀과 기기를 연결합니다')).top,
        closeTo(298, 0.5));
    expect(tester.getRect(find.text('도마뱀의 활동 리포트를 받아볼수 있어요')).top,
        closeTo(327, 0.5));
    // 따로 산 사육장 + 카메라도 "통합 모듈" 한 줄(P3), 이름은 사육장 것(P4).
    final label = tester.getRect(find.text('통합 모듈'));
    expect(label.left, 88);
    expect(label.top, closeTo(392.5, 0.5));
    final name = find.text('viva-iot-ㅁㅁㅁㅁ');
    expect(tester.getRect(name).right, 353);
    expect(tester.widget<Text>(name).style!.color, const Color(0xFF1E1E1E));
    expect(find.text('FB2_P4_CAM-ㅁㅁㅁㅁ'), findsNothing);
    expect(find.text('사육장'), findsNothing);
    expect(find.text('카메라'), findsNothing);
    final circles = find.byWidgetPredicate(
        (w) => w is Container && w.constraints?.maxWidth == 36);
    final circle = tester.getRect(circles);
    expect((circle.left, circle.size), (40, const Size(36, 36)));
    expect(circle.top, closeTo(384, 0.5));
    expect(checkBox('check_box'), findsNothing);
    expect(find.text('이 기기와 연결하기'), findsOneWidget);
    expect(tester.getRect(confirm), const Rect.fromLTWH(12, 696, 369, 56));
    expect(
        tester.getRect(find.byKey(const ValueKey('pet-form-done-later'))).top,
        752);
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(saved.length, 2);
    expect(saved[1].$2, 'g1');
    expect(find.text('open'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  // 기기 여러 대(새 화면 2619:23317).
  const manyGroups = [
    PetFormGroupOption(
        id: 'g1',
        name: '마뱀이네 집',
        number: 1,
        hasDevice: true,
        hasCamera: true,
        hasHub: true,
        deviceName: '허브 사육장',
        cameraName: '허브 카메라',
        hubName: 'viva-iot-1234'),
    PetFormGroupOption(id: 'empty', name: '빈 집', number: 2),
    PetFormGroupOption(
        id: 'g3',
        name: '도도도의 집',
        number: 3,
        hasDevice: true,
        deviceName: 'viva-iot-1235'),
  ];
  Finder row(int index) => find.byKey(ValueKey('link-confirm-row-$index'));

  testWidgets('기기가 여러 대면 고르는 화면 — 좌표·선', (tester) async {
    await pump(tester, groups: manyGroups);
    await register(tester);
    expect(saved.length, 1);
    final title = find.text('도마뱀과 어떤 기기를 연결할까요?');
    expect(tester.getRect(title).top, closeTo(266, 0.5));
    expect(tester.getRect(find.text('도마뱀의 활동 리포트를 받아볼수 있어요')).top,
        closeTo(295, 0.5));
    // 기기 없는 그룹은 줄이 없다.
    expect(row(2), findsNothing);
    for (final (index, label, name) in [
      (0, '통합 모듈', 'viva-iot-1234'),
      (1, '사육 모듈', 'viva-iot-1235'),
    ]) {
      final top = 338.0 + 64 * index;
      final rect = tester.getRect(row(index));
      expect((rect.left, rect.size), (24, const Size(345, 64)));
      expect(rect.top, closeTo(top, 0.5));
      final labelRect = tester.getRect(
          find.descendant(of: row(index), matching: find.text(label)));
      expect(labelRect.left, 88);
      expect(labelRect.top, closeTo(top + 22.25, 0.8));
      expect(
          tester
              .getRect(
                  find.descendant(of: row(index), matching: find.text(name)))
              .right,
          321);
      final check = tester.getRect(find.descendant(
          of: row(index), matching: checkBox('check_box_outline_blank')));
      expect((check.left, check.size), (329, const Size(24, 24)));
      expect(check.top, closeTo(top + 19.75, 0.5));
    }
    // 선은 첫 줄 아래에만 — #E3E3E3 1.
    BoxDecoration decoration(int index) => tester
        .widget<Container>(find
            .descendant(of: row(index), matching: find.byType(Container))
            .first)
        .decoration! as BoxDecoration;
    final border = decoration(0).border! as Border;
    expect(border.bottom.color, const Color(0xFFE3E3E3));
    expect(border.bottom.width, 1);
    expect(decoration(0).color, const Color(0xFFF4F4F4));
    expect(decoration(1).border, isNull);
    expect(tester.getRect(confirm), const Rect.fromLTWH(12, 696, 369, 56));
    expect(confirmAction(tester), isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('여러 대 — 하나만 고르고, 연달아 눌러도 그 그룹으로 1회 저장', (tester) async {
    await pump(tester, groups: manyGroups);
    await register(tester);
    await tester.tap(row(0));
    await tester.pump();
    expect(confirmAction(tester), isNotNull);
    await tester.tap(row(1));
    await tester.pump();
    expect(checkBox('check_box_300'), findsOneWidget);
    expect(
        find.descendant(of: row(1), matching: checkBox('check_box_300')),
        findsOneWidget);

    linkGate = Completer<void>();
    await tester.tap(confirm);
    await tester.tap(confirm, warnIfMissed: false);
    await tester.pump();
    expect(confirmAction(tester), isNull);
    // 저장 중에는 다른 줄로 바꿀 수 없다.
    await tester.tap(row(0), warnIfMissed: false);
    await tester.tap(confirm, warnIfMissed: false);
    await tester.pump();
    linkGate!.complete();
    await tester.pumpAndSettle();
    expect(saved.length, 2);
    expect(saved[1].$2, 'g3');
    expect(saved[1].$1.id, saved[0].$1.id);
    expect(find.text('open'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('여러 대 — 나중에 하기는 배정하지 않는다', (tester) async {
    await pump(tester, groups: manyGroups);
    await register(tester);
    await tester.tap(row(0));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('pet-form-done-later')));
    await tester.pumpAndSettle();
    expect(saved.length, 1);
    expect(find.text('open'), findsOneWidget);
  });

  testWidgets('여러 대 — 실패하면 안내하고 남아 있어 다시 누를 수 있다', (tester) async {
    await pump(tester, groups: manyGroups);
    await register(tester);
    await tester.tap(row(1));
    await tester.pump();
    linkFailures = 1;
    await tester.tap(confirm);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 750));
    expect(find.byType(SnackBar), findsOneWidget);
    expect(find.text('도마뱀과 어떤 기기를 연결할까요?'), findsOneWidget);
    expect(find.descendant(of: row(1), matching: checkBox('check_box_300')),
        findsOneWidget);
    expect(confirmAction(tester), isNotNull);
    // 안내(스낵바)가 버튼을 덮는 동안을 지나 다시 누른다.
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(saved.map((s) => s.$2), [null, 'g3', 'g3']);
    expect(find.text('open'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('기기 이름이 길면 이름표 아래로 내리고 체크 칸은 그대로다', (tester) async {
    const long = '아주아주아주아주 긴 이름을 붙인 우리집 거실 사육장 기기 이름';
    await pump(tester, groups: const [
      PetFormGroupOption(
          id: 'g1', name: 'a', hasDevice: true, deviceName: long),
      PetFormGroupOption(id: 'g2', name: 'b', hasCamera: true, cameraName: long),
    ]);
    await register(tester);
    for (final (index, label) in [(0, '사육 모듈'), (1, '크레캠')]) {
      expect(
          tester
              .getRect(
                  find.descendant(of: row(index), matching: find.text(label)))
              .left,
          88);
      expect(
          tester
              .getRect(find.descendant(
                  of: row(index), matching: checkBox('check_box')))
              .left,
          329);
      final name = tester.getRect(
          find.descendant(of: row(index), matching: find.text(long)));
      final labelRect = tester.getRect(
          find.descendant(of: row(index), matching: find.text(label)));
      expect(name.left, 88);
      expect(name.top, greaterThanOrEqualTo(labelRect.bottom));
      expect(name.right, lessThanOrEqualTo(321));
      expect(name.bottom, lessThanOrEqualTo(tester.getRect(row(index)).bottom));
    }
    expect(tester.takeException(), isNull);
  });

  // 그룹 없이 하나만 등록한 사육 모듈·크레캠은 후보가 아니다(2026-12-24 결정).
  testWidgets('그룹 없는 기기는 연결 후보에 넣지 않는다', (tester) async {
    final home =
        Enclosure(id: 'g', name: '빈 집', createdAt: DateTime.utc(2026));
    await tester.pumpWidget(ProviderScope(
        overrides: [
          petListProvider.overrideWith((ref) => PetListNotifier(_Pets(), null)),
          enclosuresProvider.overrideWith((ref) async => [home]),
          enclosureSetsProvider.overrideWith((ref) async => [
                EnclosureSet(
                    enclosure: home, device: null, camera: null, pet: null)
              ]),
          managementInventoryProvider.overrideWith((ref) async =>
              ManagementInventory(groups: const [
                ManagementGroup(id: 'g', name: '빈 집')
              ], items: const [
                ManagementItem(
                    key: ManagementKey(kind: ManagementKind.device, id: 'd'),
                    name: '사육장 1'),
                ManagementItem(
                    key: ManagementKey(kind: ManagementKind.camera, id: 'c'),
                    name: '카메라 1'),
              ])),
          petProfileAndGroupSaveProvider.overrideWithValue((_, __) async {}),
        ],
        child: MaterialApp(
            theme: AppTheme.light, home: const PetFormRoute())));
    await tester.pumpAndSettle();
    final groups = tester.widget<PetAddScreen>(find.byType(PetAddScreen)).groups;
    expect(groups.map((g) => g.id), ['g']);
    expect(groups.where((g) => g.hasDevice || g.hasCamera), isEmpty);
  });

  test('연결 줄의 종류·그림·이름', () {
    PetFormGroupOption option(
            {bool device = false, bool camera = false, bool hub = false}) =>
        PetFormGroupOption(
            id: 'g',
            name: '집',
            hasDevice: device,
            hasCamera: camera,
            hasHub: hub,
            deviceName: device ? '사육장 1' : null,
            cameraName: camera ? '카메라 1' : null,
            hubName: hub ? '허브모듈 1' : null);
    (String, String, String?) of(PetFormGroupOption o) =>
        (o.kindLabelKey, o.kindIcon, o.linkName);
    expect(of(option(device: true, camera: true, hub: true)),
        ('home_card_kind_integrated', kHubModuleGlyph, '허브모듈 1'));
    expect(of(option(device: true, camera: true)),
        ('home_card_kind_integrated', kHubModuleGlyph, '사육장 1'));
    expect(of(option(device: true)),
        ('home_card_kind_cage_only', FigmaIcons.homeGlyph, '사육장 1'));
    expect(of(option(camera: true)),
        ('home_card_kind_cam_only', FigmaIcons.cameraGlyph, '카메라 1'));
  });

  testWidgets('연결 카드에서 나중에 하기는 배정 없이 닫힌다', (tester) async {
    await pump(tester, groups: singleGroup);
    await register(tester);
    await tester.tap(find.byKey(const ValueKey('pet-form-done-later')));
    await tester.pumpAndSettle();
    expect(saved.length, 1);
    expect(find.text('open'), findsOneWidget);
  });

  testWidgets('폼에서 그룹을 이미 골랐으면 연결 카드 없이 완료 화면', (tester) async {
    await pump(tester, groups: singleGroup);
    await openGroups(tester);
    await tester.tap(find.byKey(const ValueKey('pet-form-group-g1')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('pet-form-group-confirm')));
    await tester.pumpAndSettle();
    await register(tester);
    expect(saved.single.$2, 'g1');
    expect(find.byKey(const ValueKey('pet-form-done-devices')), findsOneWidget);
    expect(find.text('도마뱀과 기기를 연결합니다'), findsNothing);
  });

  testWidgets('기기가 여러 대여도 폼에서 그룹을 골랐으면 완료 화면', (tester) async {
    await pump(tester, groups: manyGroups);
    await openGroups(tester);
    await tester.tap(find.byKey(const ValueKey('pet-form-group-g3')));
    await tester.pump();
    await tester.tap(find.byKey(const ValueKey('pet-form-group-confirm')));
    await tester.pumpAndSettle();
    await register(tester);
    expect(saved.single.$2, 'g3');
    expect(find.byKey(const ValueKey('pet-form-done-devices')), findsOneWidget);
    expect(find.text('도마뱀과 어떤 기기를 연결할까요?'), findsNothing);
  });

  // 허브모듈(2026-12-03): 허브 그룹은 사육장·카메라 두 아이콘 대신 허브모듈
  // 아이콘 하나, 등록 뒤 연결 확인은 "통합 모듈 · 이름" 한 줄.
  const hubGroup = [
    PetFormGroupOption(
        id: 'g1',
        name: '마뱀이네 집',
        number: 1,
        hasDevice: true,
        hasCamera: true,
        hasHub: true,
        deviceName: '허브모듈 1',
        cameraName: '허브모듈 1',
        hubName: '허브모듈 1'),
  ];

  testWidgets('허브 그룹 카드는 허브모듈 아이콘 하나', (tester) async {
    await pump(tester, groups: [...hubGroup, _groups[1]]);
    await openGroups(tester);
    final hubIcons = tester
        .widgetList<ManagementItemIcon>(find.descendant(
            of: find.byKey(const ValueKey('pet-form-group-g1')),
            matching: find.byType(ManagementItemIcon)))
        .toList();
    expect(hubIcons.map((i) => i.hub), [true]);
    // 체크는 그대로 오른쪽 끝, 아이콘은 그 앞 자리(x285).
    expect(
        tester
            .getRect(find.descendant(
                of: find.byKey(const ValueKey('pet-form-group-g1')),
                matching: find.byType(ManagementItemIcon)))
            .left,
        285);
    final plain = tester
        .widgetList<ManagementItemIcon>(find.descendant(
            of: find.byKey(const ValueKey('pet-form-group-g2')),
            matching: find.byType(ManagementItemIcon)))
        .map((i) => (i.kind, i.hub))
        .toList();
    expect(plain, [(ManagementKind.device, false)]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('허브 그룹 연결 확인은 통합 모듈 한 줄', (tester) async {
    await pump(tester, groups: hubGroup);
    await register(tester);
    expect(find.text('도마뱀과 기기를 연결합니다'), findsOneWidget);
    expect(find.text('통합 모듈'), findsOneWidget);
    expect(find.text('허브모듈'), findsNothing);
    expect(find.text('허브모듈 1'), findsOneWidget);
    expect(find.text('사육장'), findsNothing);
    expect(find.text('카메라'), findsNothing);
    expect(
        find.byWidgetPredicate(
            (w) => w is FigmaIcon && w.name == kHubModuleGlyph),
        findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('pet-form-link-confirm')));
    await tester.pumpAndSettle();
    expect(saved.length, 2);
    expect(saved[1].$2, 'g1');
    expect(tester.takeException(), isNull);
  });
}
