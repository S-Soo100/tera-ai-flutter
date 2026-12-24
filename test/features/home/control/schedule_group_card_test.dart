// 예약 한 줄 카드 — 값과 콜백만 받는다. 문구를 그대로 보려고 ko.json을 읽는다.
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
import 'package:vivanaut/core/theme/glass_palette.dart';
import 'package:vivanaut/features/home/domain/schedule.dart';
import 'package:vivanaut/features/home/domain/schedule_batch.dart';
import 'package:vivanaut/features/home/domain/schedule_device.dart';
import 'package:vivanaut/features/home/domain/schedule_last_run.dart';
import 'package:vivanaut/features/home/presentation/widgets/control/schedule_group_card.dart';
import 'package:vivanaut/features/home/presentation/widgets/control_loading_overlay.dart';
import 'package:vivanaut/features/home/presentation/widgets/schedule_device_badge.dart';
import 'package:vivanaut/features/home/presentation/widgets/schedule_switch.dart';

const _names = {'a': '크랑이 사육장', 'b': '레오파드 사육장', 'c': '거실'};

Schedule _row(String device, String leg, ScheduleAction action,
        {int hour = 12,
        int minute = 0,
        List<int> days = const [2, 3, 4],
        bool enabled = true,
        String? pairId,
        Map<String, dynamic>? payload,
        ScheduleGuard? guard}) =>
    Schedule(
      id: '$device-$leg',
      deviceId: device,
      action: action,
      payload: payload,
      kind: days.isEmpty ? ScheduleKind.daily : ScheduleKind.weekly,
      hour: hour,
      minute: minute,
      daysOfWeek: days,
      enabled: enabled,
      guard: guard,
      pairId: pairId,
      nextRunAt: null,
      lastRunAt: null,
    );

List<Schedule> _span(String device,
        {ScheduleAction on = ScheduleAction.fanOn,
        ScheduleAction off = ScheduleAction.fanOff,
        List<int> days = const [2, 3, 4],
        bool onEnabled = true,
        bool offEnabled = true,
        ScheduleGuard? guard}) =>
    [
      _row(device, 'on', on,
          days: days, enabled: onEnabled, pairId: 'p-$device', guard: guard),
      _row(device, 'off', off,
          hour: 15,
          minute: 30,
          days: days,
          enabled: offEnabled,
          pairId: 'p-$device'),
    ];

ScheduleGroupRow _one(List<Schedule> list) =>
    groupSchedules({'a': list}).single;

/// a·b·c에 똑같이 걸린 예약 한 줄.
ScheduleGroupRow _batch(
        {ScheduleAction on = ScheduleAction.fanOn,
        ScheduleAction off = ScheduleAction.fanOff,
        List<int> days = const [2, 3, 4]}) =>
    groupSchedules({
      for (final id in _names.keys) id: _span(id, on: on, off: off, days: days)
    }).single;

ScheduleLastRun _run(String result, {String status = 'acked'}) =>
    ScheduleLastRun(
        issuedAt: DateTime(2020, 3, 4, 12), status: status, result: result);

final _switch = find.byType(ScheduleSwitch);
final _details = find.byKey(ScheduleGroupCard.detailsKey);

Future<void> _pump(WidgetTester tester, Widget card,
    {double width = 345, double scale = 1, ThemeData? theme}) async {
  tester.view.physicalSize = const Size(393, 852);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(
      theme: theme ?? AppTheme.light,
      builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(scale)),
          child: child!),
      home: Scaffold(
          body: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(width: width, child: card)))));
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

  group('일괄', () {
    Widget card(ScheduleGroupRow row,
            {bool isAll = false,
            Map<String, ScheduleLastRun> runs = const {}}) =>
        ScheduleGroupCard.bulk(
            row: row,
            names: _names,
            isAll: isAll,
            runs: runs,
            onToggle: (_) {},
            onTap: () {});

    testWidgets('접힌 채 시작하고 [자세히]로 이름을 펼친다', (tester) async {
      await _pump(tester, card(_batch(), isAll: true));
      expect(find.text('12:00~15:30'), findsOneWidget);
      expect(find.text('화 수 목'), findsOneWidget);
      expect(find.text('전체'), findsOneWidget);
      expect(find.text('자세히'), findsOneWidget);
      expect(find.textContaining('거실'), findsNothing);

      await tester.tap(_details);
      await tester.pumpAndSettle();
      expect(find.text('크랑이 사육장, 레오파드 사육 ···, 거실'), findsOneWidget);
      expect(find.text('숨기기'), findsOneWidget);
      expect(find.text('자세히'), findsNothing);

      await tester.tap(_details);
      await tester.pumpAndSettle();
      expect(find.textContaining('거실'), findsNothing);
      expect(find.text('자세히'), findsOneWidget);
    });

    testWidgets('일부 사육장이면 "n개"', (tester) async {
      await _pump(tester, card(_batch()));
      expect(find.text('3개'), findsOneWidget);
      expect(find.text('전체'), findsNothing);
    });

    testWidgets('매일·평일', (tester) async {
      await _pump(tester, card(_batch(days: const [])));
      expect(find.text('매일'), findsOneWidget);
      await _pump(tester, card(_batch(days: const [1, 2, 3, 4, 5])));
      expect(find.text('평일'), findsOneWidget);
    });

    testWidgets('마지막 실행은 실패한 사육장 이름만', (tester) async {
      await _pump(
          tester,
          card(_batch(), runs: {
            'a-on': _run('ok'),
            'b-on': _run('', status: 'no_ack'),
            'c-off': _run('error'),
          }));
      expect(find.text('마지막 실행 실패: 레오파드 사육 ···, 거실'), findsOneWidget);
      expect(find.textContaining('크랑이'), findsNothing);
    });

    testWidgets('일괄 제어로 건너뛴 사육장은 실패와 따로 적는다', (tester) async {
      final skipped = _run('bulk_skipped', status: 'skipped');
      await _pump(tester, card(_batch(), runs: {'c-on': skipped}));
      expect(find.text('일괄 제어로 건너뜀: 거실'), findsOneWidget);
      expect(find.textContaining('실패'), findsNothing);
      await _pump(
          tester,
          card(_batch(),
              runs: {'a-on': _run('', status: 'no_ack'), 'c-on': skipped}));
      expect(find.text('마지막 실행 실패: 크랑이 사육장'), findsOneWidget);
      expect(find.text('일괄 제어로 건너뜀: 거실'), findsOneWidget);
    });

    testWidgets('모두 성공했으면 마지막 실행을 적지 않는다', (tester) async {
      await _pump(tester,
          card(_batch(), runs: {'a-on': _run('ok'), 'b-on': _run('ok')}));
      expect(find.textContaining('실행'), findsNothing);
    });

    testWidgets('이름을 펼쳐도 수정이 열리지 않는다', (tester) async {
      var edits = 0;
      await _pump(
          tester,
          ScheduleGroupCard.bulk(
              row: _batch(),
              names: _names,
              isAll: true,
              onToggle: (_) {},
              onTap: () => edits++));
      await tester.tap(_details);
      await tester.pumpAndSettle();
      expect(edits, 0);
      await tester.tap(find.text('12:00~15:30'));
      expect(edits, 1);
    });
  });

  group('개별', () {
    Widget card(ScheduleGroupRow row,
            {Map<String, ScheduleLastRun> runs = const {}}) =>
        ScheduleGroupCard.single(
            row: row, runs: runs, onToggle: (_) {}, onTap: () {});

    testWidgets('기기 수·이름·[자세히]가 없다', (tester) async {
      await _pump(tester, card(_one(_span('a'))));
      expect(find.text('12:00~15:30'), findsOneWidget);
      expect(_details, findsNothing);
      expect(find.text('자세히'), findsNothing);
      expect(find.text('전체'), findsNothing);
      expect(find.textContaining('개'), findsNothing);
    });

    testWidgets('마지막 실행 결과를 사유와 함께 보인다', (tester) async {
      await _pump(tester, card(_one(_span('a')), runs: {'a-on': _run('ok')}));
      expect(find.text('마지막 실행 3/4 12:00'), findsOneWidget);
      await _pump(tester,
          card(_one(_span('a')), runs: {'a-on': _run('', status: 'no_ack')}));
      expect(find.text('3/4 12:00 실행 실패(기기 응답 없음)'), findsOneWidget);
      await _pump(
          tester,
          card(_one(_span('a')),
              runs: {'a-on': _run('bulk_skipped', status: 'skipped')}));
      expect(find.text('3/4 12:00 일괄 제어로 건너뜀'), findsOneWidget);
    });

    testWidgets('스위치는 어느 예약인지와 함께, 누를 수 있다고 읽힌다', (tester) async {
      final handle = tester.ensureSemantics();
      await _pump(tester, card(_one(_span('a'))));
      expect(
          tester.getSemantics(_switch),
          containsSemantics(
              label: '12:00~15:30',
              isButton: true,
              isToggled: true,
              hasEnabledState: true,
              isEnabled: true));
      handle.dispose();
    });

    testWidgets('켜기만 켜진 예약은 켜짐 + 경고', (tester) async {
      await _pump(tester, card(_one(_span('a', offEnabled: false))));
      expect(tester.widget<ScheduleSwitch>(_switch).value, isTrue);
      expect(find.text('⚠ 시작·종료 중 하나만 켜져 있어요'), findsOneWidget);
    });

    testWidgets('스마트 조건은 켜져 있을 때만', (tester) async {
      ScheduleGuard guard(bool enabled) => ScheduleGuard(
          type: GuardType.humidityAbove, value: 70, enabled: enabled);
      await _pump(tester, card(_one(_span('a', guard: guard(true)))));
      expect(find.text('습도>70%면 건너뜀'), findsOneWidget);
      await _pump(tester, card(_one(_span('a', guard: guard(false)))));
      expect(find.textContaining('건너뜀'), findsNothing);
    });

    testWidgets('온열 매트 옛 단건·분무·끄기만 있는 예약', (tester) async {
      Future<void> check(Schedule s, String title, ScheduleDevice d) async {
        await _pump(tester, card(_one([s])));
        expect(find.text(title), findsOneWidget);
        expect(
            tester
                .widget<ScheduleDeviceBadge>(find.byType(ScheduleDeviceBadge))
                .device,
            d);
      }

      await check(
          _row('a', 'on', ScheduleAction.fan2On,
              hour: 20, payload: const {'duration_ms': 6 * 3600000}),
          '20:00~02:00',
          ScheduleDevice.cool);
      await check(
          _row('a', 'm', ScheduleAction.mist,
              hour: 8, payload: const {'duration_ms': 5000}),
          '08:00 5초',
          ScheduleDevice.mist);
      await check(_row('a', 'off', ScheduleAction.fanOff, hour: 9),
          '09:00 환기 끄기', ScheduleDevice.fan);
    });
  });

  group('조작', () {
    testWidgets('스위치는 켜고 끄기, 카드는 수정', (tester) async {
      final toggled = <bool>[];
      var edits = 0;
      await _pump(
          tester,
          ScheduleGroupCard.single(
              row: _one(_span('a')),
              onToggle: toggled.add,
              onTap: () => edits++));
      await tester.tap(_switch);
      expect(toggled, [false]);
      expect(edits, 0);
      await tester.tap(find.text('화 수 목'));
      expect(toggled, [false]);
      expect(edits, 1);
    });

    testWidgets('쓰는 중에는 스위치와 수정이 잠긴다', (tester) async {
      var calls = 0;
      await _pump(
          tester,
          ScheduleGroupCard.bulk(
              row: _batch(),
              names: _names,
              isAll: true,
              busy: true,
              onToggle: (_) => calls++,
              onTap: () => calls++));
      expect(find.byType(ControlLoadingOverlay), findsOneWidget);
      await tester.tap(_switch, warnIfMissed: false);
      await tester.tap(find.text('12:00~15:30'), warnIfMissed: false);
      expect(calls, 0);
      // 어느 사육장인지는 쓰는 중에도 볼 수 있다.
      await tester.tap(_details);
      await tester.pump();
      expect(find.text('숨기기'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    });
  });

  testWidgets('겹치는 예약 한 줄 — 시각 · 요일', (tester) async {
    await _pump(tester, const SizedBox());
    expect(scheduleOverlapNote(_one(_span('a')).representative),
        '12:00~15:30 · 화 수 목');
    expect(
        scheduleOverlapNote(_row('a', 'm', ScheduleAction.mist,
            hour: 8, days: const [], payload: const {'duration_ms': 3000})),
        '08:00 3초 · 매일');
  });

  group('Figma 수치 2379:11880', () {
    Color textColor(WidgetTester tester, String text) =>
        tester.widget<Text>(find.text(text)).style!.color!;
    (double, FontWeight) font(WidgetTester tester, String text) {
      final s = tester.widget<Text>(find.text(text)).style!;
      return (s.fontSize!, s.fontWeight!);
    }

    testWidgets('접힘 116 · 펼침 170(두 줄)', (tester) async {
      final row = groupSchedules({
        for (final id in ['a', 'b', 'c', 'd', 'e']) id: _span(id)
      }).single;
      await _pump(
          tester,
          ScheduleGroupCard.bulk(
              row: row,
              names: const {
                ..._names,
                'd': '4번 사육장',
                'e': '5번 사육장',
              },
              isAll: true,
              onToggle: (_) {},
              onTap: () {}));
      final card = find.byType(ScheduleGroupCard);
      expect(tester.getSize(card), const Size(345, 116));
      expect(tester.getRect(find.byType(ScheduleDeviceBadge)),
          const Rect.fromLTWH(16, 16, 40, 40));
      expect(tester.getTopLeft(find.text('12:00~15:30')), const Offset(64, 16));
      expect(tester.getTopLeft(find.text('화 수 목')).dx, 64);
      expect(tester.getTopLeft(find.text('화 수 목')).dy, closeTo(39, .6));
      expect(tester.getRect(_switch), const Rect.fromLTWH(249, 20, 80, 32));
      expect(tester.getRect(_details), const Rect.fromLTWH(0, 72, 345, 44));
      expect(tester.getTopLeft(find.text('전체')).dx, 16);
      expect(tester.getTopRight(find.text('자세히')).dx, closeTo(307, 1));

      expect(font(tester, '12:00~15:30'), (16, FontWeight.w600));
      expect(font(tester, '화 수 목'), (14, FontWeight.w500));
      expect(font(tester, '전체'), (16, FontWeight.w500));
      expect(font(tester, '자세히'), (16, FontWeight.w500));
      expect(textColor(tester, '12:00~15:30'), const Color(0xFF3C3C3C));
      expect(textColor(tester, '화 수 목'), const Color(0xFF3C3C3C));
      expect(textColor(tester, '전체'), const Color(0xFF3C3C3C));
      expect(textColor(tester, '자세히'), const Color(0xFF949090));

      await tester.tap(_details);
      await tester.pumpAndSettle();
      final names = find.textContaining('거실');
      expect(tester.getSize(card).height, 170);
      expect(tester.getTopLeft(names), const Offset(16, 116));
      expect(tester.widget<Text>(names).style!.color, const Color(0xFF626262));
      expect(tester.widget<Text>(names).style!.height! * 16, 21);
    });

    testWidgets('개별 72, 이름 한 줄이면 149', (tester) async {
      await _pump(
          tester,
          ScheduleGroupCard.single(
              row: _one(_span('a')), onToggle: (_) {}, onTap: () {}));
      expect(tester.getSize(find.byType(ScheduleGroupCard)).height, 72);
      await _pump(
          tester,
          width: 369,
          ScheduleGroupCard.bulk(
              row: _batch(),
              names: _names,
              isAll: false,
              onToggle: (_) {},
              onTap: () {}));
      await tester.tap(_details);
      await tester.pumpAndSettle();
      expect(
          tester.getSize(find.byType(ScheduleGroupCard)), const Size(369, 149));
    });
  });

  // 폭 320 화면의 시트 안 폭은 272.
  for (final (name, theme, palette) in [
    ('라이트', AppTheme.light, GlassPalette.light),
    ('다크', AppTheme.dark, GlassPalette.dark),
  ]) {
    testWidgets('$name — 좁은 폭·글자 2배에서 넘치지 않는다', (tester) async {
      await _pump(
          tester,
          width: 272,
          scale: 2,
          theme: theme,
          ScheduleGroupCard.bulk(
              row: _batch(days: const [2, 3, 4, 5, 6, 7]),
              names: _names,
              isAll: true,
              runs: {'b-on': _run('', status: 'no_ack')},
              onToggle: (_) {},
              onTap: () {}));
      await tester.tap(_details);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      // 끝나는 시각이 잘리지 않는다.
      expect(tester.getSize(find.byKey(ScheduleGroupCard.titleKey)).width,
          lessThanOrEqualTo(272 - 16 * 2 - 40 - 8 - 8 - 80));
      expect(tester.widget<Text>(find.text('화 수 목 금 토 일')).style!.color,
          palette.textSecondary);
    });
  }
}
