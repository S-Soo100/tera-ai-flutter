// {예약 기기 선택} — 어느 길로 돌아가도 고른 것이 남고, 한 대 이상은 고른 채다.
// ignore_for_file: implementation_imports
import 'dart:convert';
import 'dart:io';

import 'package:easy_localization/easy_localization.dart';
import 'package:easy_localization/src/localization.dart';
import 'package:easy_localization/src/translations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vivanaut/core/theme/app_theme.dart';
import 'package:vivanaut/features/home/presentation/schedule_target_screen.dart';
import 'package:vivanaut/features/home/presentation/widgets/control/device_picker_page.dart';
import 'package:vivanaut/features/my_cage/presentation/widgets/management_widgets.dart';

const _overlap = '16:35~17:30 · 화 수 목';
const _options = [
  ScheduleTargetOption(id: 'a', name: '3번 사육장'),
  ScheduleTargetOption(id: 'b', name: '4번 사육장'),
  ScheduleTargetOption(id: 'c', name: '거실', overlaps: [_overlap]),
];

Finder _row(String id) => find.byKey(DevicePickerPage.rowKey(id));
bool _checked(WidgetTester tester, String id) =>
    tester.widget<DevicePickerRow>(_row(id)).checked;
final _all = find.byKey(DevicePickerPage.groupKey('available'));
final _confirm = find.byKey(ScheduleTargetScreen.confirmKey);

/// 바텀 시트 안에서 여는 것까지 실제와 같다. 돌아온 값은 [result]에 담긴다.
class _Host {
  Set<String>? result;

  Future<void> open(WidgetTester tester,
      {List<ScheduleTargetOption> options = _options,
      Set<String> selected = const {'a', 'b', 'c'},
      Size size = const Size(393, 852),
      double scale = 1,
      ThemeData? theme}) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MaterialApp(
        theme: theme ?? AppTheme.light,
        builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
                padding: const EdgeInsets.only(top: 62, bottom: 34),
                textScaler: TextScaler.linear(scale)),
            child: child!),
        home: Builder(
            builder: (context) => TextButton(
                onPressed: () => showModalBottomSheet<void>(
                    context: context,
                    useRootNavigator: true,
                    builder: (context) => TextButton(
                        onPressed: () async => result =
                            await openScheduleTargets(context,
                                options: options, selected: selected),
                        child: const Text('pick'))),
                child: const Text('sheet')))));
    await tester.tap(find.text('sheet'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('pick'));
    await tester.pumpAndSettle();
  }
}

void main() {
  setUpAll(() async {
    final fonts = FontLoader('Pretendard');
    for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
      fonts.addFont(rootBundle.load('assets/fonts/Pretendard-$w.otf'));
    }
    await fonts.load();
    final ko = jsonDecode(File('assets/l10n/ko.json').readAsStringSync())
        as Map<String, dynamic>;
    EasyLocalization.logger.enableBuildModes = [];
    Localization.load(const Locale('ko'), translations: Translations(ko));
  });

  testWidgets('겹치는 기기는 아래 묶음에 기존 예약과 함께 보인다', (tester) async {
    await _Host().open(tester, options: const [
      ScheduleTargetOption(id: 'a', name: '3번 사육장'),
      ScheduleTargetOption(
          id: 'c', name: '거실', overlaps: [_overlap, '20:00~21:00 · 매일']),
    ]);
    expect(find.text('예약 기기 선택'), findsOneWidget);
    expect(find.text('선택 가능 기기 (1)'), findsOneWidget);
    expect(find.text('예약 겹치는 기기'), findsOneWidget);
    expect(find.text(_overlap), findsOneWidget);
    expect(find.text('20:00~21:00 · 매일'), findsOneWidget);
    expect(tester.getTopLeft(find.text('예약 겹치는 기기')).dy,
        greaterThan(tester.getBottomLeft(_row('a')).dy));
    // 전체 선택은 위 묶음에만 있다.
    expect(_all, findsOneWidget);
    expect(find.text('전체 취소'), findsOneWidget);
    expect(find.byKey(DevicePickerPage.groupKey('overlap')), findsNothing);
  });

  testWidgets('겹치는 기기가 없으면 아래 묶음이 없다', (tester) async {
    await _Host().open(tester, options: _options.take(2).toList());
    expect(find.text('예약 겹치는 기기'), findsNothing);
    expect(find.text('선택 가능 기기 (2)'), findsOneWidget);
  });

  testWidgets('목록을 못 읽은 기기는 밝히고, 고를 수는 있다', (tester) async {
    final host = _Host();
    await host.open(tester, selected: {
      'a'
    }, options: const [
      ScheduleTargetOption(id: 'a', name: '3번 사육장'),
      ScheduleTargetOption(id: 'b', name: '4번 사육장', unread: true),
    ]);
    expect(find.text('예약을 불러오지 못해 겹치는지 알 수 없어요'), findsOneWidget);
    await tester.tap(_row('b'));
    await tester.pump();
    await tester.tap(_confirm);
    await tester.pumpAndSettle();
    expect(host.result, {'a', 'b'});
  });

  for (final (name, back) in <(String, Future<void> Function(WidgetTester))>[
    ('[확인]', (t) => t.tap(_confirm)),
    (
      '뒤로가기',
      (t) => t.tap(find.descendant(
          of: find.byType(ManagementTopBar), matching: find.byType(IconButton)))
    ),
    ('시스템 뒤로', (t) => t.binding.handlePopRoute()),
  ]) {
    testWidgets('$name — 고른 것을 돌려주고 시트로 온다', (tester) async {
      final host = _Host();
      await host.open(tester, selected: {'a', 'b'});
      await tester.tap(_row('c'));
      await tester.pump();
      await tester.tap(_row('a'));
      await tester.pump();
      await back(tester);
      await tester.pumpAndSettle();
      expect(host.result, {'b', 'c'});
      expect(find.byType(ScheduleTargetScreen), findsNothing);
      expect(find.text('pick'), findsOneWidget);
    });
  }

  testWidgets('마지막 한 대는 풀리지 않는다', (tester) async {
    final host = _Host();
    await host.open(tester, selected: {'c'});
    await tester.tap(_row('c'));
    await tester.pump();
    expect(_checked(tester, 'c'), isTrue);
    await tester.tap(_confirm);
    await tester.pumpAndSettle();
    expect(host.result, {'c'});
  });

  testWidgets('전체 선택·전체 취소는 위 묶음만 바꾼다', (tester) async {
    await _Host().open(tester, selected: {'c'});
    expect(find.text('전체 선택'), findsOneWidget);
    await tester.tap(_all);
    await tester.pump();
    expect([for (final id in 'abc'.split('')) _checked(tester, id)],
        [true, true, true]);
    await tester.tap(_all);
    await tester.pump();
    expect([for (final id in 'abc'.split('')) _checked(tester, id)],
        [false, false, true]);
  });

  testWidgets('위 묶음만 골랐을 때 전체 취소하면 첫 기기가 남는다', (tester) async {
    await _Host().open(tester, selected: {'a', 'b'});
    await tester.tap(_all);
    await tester.pump();
    expect([for (final id in 'abc'.split('')) _checked(tester, id)],
        [true, false, false]);
  });

  testWidgets('후보에 없는 기기는 돌려주지 않는다', (tester) async {
    final host = _Host();
    await host.open(tester, selected: {'a', 'gone'});
    await tester.tap(_row('a'));
    await tester.pump();
    expect(_checked(tester, 'a'), isTrue);
    await tester.tap(_confirm);
    await tester.pumpAndSettle();
    expect(host.result, {'a'});
  });

  testWidgets('목록이 길어도 마지막 줄이 [확인]에 가리지 않는다', (tester) async {
    await _Host().open(tester, options: [
      for (var i = 0; i < 20; i++)
        ScheduleTargetOption(id: '$i', name: '$i번 사육장')
    ], selected: {
      '0'
    });
    await tester.drag(
        find.byType(SingleChildScrollView).last, const Offset(0, -3000));
    await tester.pumpAndSettle();
    expect(tester.getBottomLeft(_row('19')).dy,
        lessThanOrEqualTo(tester.getTopLeft(_confirm).dy));
  });

  testWidgets('Figma 수치 2379:11931·2481:15530', (tester) async {
    await _Host().open(tester);
    // 제목 y74 h19.
    expect(tester.getCenter(find.text('예약 기기 선택')).dy, closeTo(84, 1));
    final title = tester.getRect(find.text('선택 가능 기기 (2)'));
    expect(title.left, 24);
    expect(title.top, closeTo(118, .6));
    expect(tester.getTopRight(find.text('전체 취소')).dx, closeTo(369, .6));
    expect(tester.getRect(_row('a')), const Rect.fromLTWH(12, 149, 369, 48));
    expect(tester.getRect(_row('b')), const Rect.fromLTWH(12, 197, 369, 48));
    // 아래 묶음: 24 띄우고 제목 19, 8 띄우고 64 높이 줄.
    expect(tester.getTopLeft(find.text('예약 겹치는 기기')).dx, 24);
    expect(tester.getTopLeft(find.text('예약 겹치는 기기')).dy, closeTo(269, .6));
    final overlap = tester.getRect(_row('c'));
    expect((overlap.left, overlap.width, overlap.height), (12, 369, 64));
    expect(overlap.top, closeTo(296, .6));
    final note = tester.widget<Text>(find.text(_overlap)).style!;
    expect((note.fontSize, note.fontWeight, note.color),
        (14, FontWeight.w500, const Color(0xFF949090)));
    final all = tester.widget<Text>(find.text('전체 취소')).style!;
    expect((all.fontSize, all.fontWeight, all.color),
        (16, FontWeight.w500, const Color(0xFFC00306)));
    expect(tester.getRect(_confirm), const Rect.fromLTWH(12, 696, 369, 56));
  });

  for (final (name, theme) in [
    ('라이트', AppTheme.light),
    ('다크', AppTheme.dark),
  ]) {
    testWidgets('$name — 폭 320·글자 2배에서 넘치지 않는다', (tester) async {
      await _Host()
          .open(tester, size: const Size(320, 640), scale: 2, theme: theme);
      expect(tester.takeException(), isNull);
      expect(find.byType(ScheduleTargetScreen), findsOneWidget);
    });
  }
}
