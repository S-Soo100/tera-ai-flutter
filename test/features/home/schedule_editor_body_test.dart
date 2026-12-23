// 예약 편집 본문의 새 화면용 값 — 온열 매트 시작·종료 한 쌍(R24), 예약 기기 줄,
// 다른 화면을 다녀와도 남는 초안. 기본값의 옛 모양은 기존 테스트가 지킨다.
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
import 'package:vivanaut/features/home/domain/schedule.dart';
import 'package:vivanaut/features/home/domain/schedule_device.dart';
import 'package:vivanaut/features/home/presentation/widgets/schedule_editor_sheet.dart';

import 'schedule_fixtures.dart';

const _hour = 3600000;

Schedule _mat({int hour = 20, Map<String, dynamic>? payload}) =>
    fixtureSchedule(
        id: 'm',
        action: ScheduleAction.fan2On,
        hour: hour,
        minute: 30,
        days: const [1, 3],
        payload: payload);

class _Drafts {
  ScheduleDraft? last;
}

Future<_Drafts> _pump(WidgetTester tester,
    {ScheduleDevice? device,
    Schedule? initial,
    SchedulePair? pair,
    ScheduleDraft? draft,
    bool matSpan = true,
    ScheduleEditorLayout layout = ScheduleEditorLayout.sheet,
    ScheduleEditorTargets? targets,
    double width = 345,
    double scale = 1,
    ThemeData? theme}) async {
  final out = _Drafts();
  tester.view.physicalSize = const Size(393, 1400);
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
              child: SizedBox(
                  width: width,
                  child: ScheduleEditorBody(
                      key: UniqueKey(),
                      device: device,
                      initial: initial,
                      initialPair: pair,
                      draft: draft,
                      matSpan: matSpan,
                      layout: layout,
                      targets: targets,
                      onChanged: (d) => out.last = d))))));
  await tester.pump();
  return out;
}

String _text(WidgetTester tester, String key) =>
    tester.widget<Text>(find.byKey(Key(key))).data!;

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

  group('온열 매트 시작·종료', () {
    testWidgets('새 예약 — 휠 두 개, 켜기·끄기 한 쌍, 시간 없음', (tester) async {
      final out = await _pump(tester, device: ScheduleDevice.cool);
      expect(find.byKey(const Key('routine_end_hour')), findsOneWidget);
      expect(find.byKey(const Key('routine_after_60')), findsNothing);
      await tester.tap(find.byKey(const Key('routine_end_minute_up')));
      await tester.pump();
      final d = out.last!;
      expect((d.action, d.offAction, d.payload),
          (ScheduleAction.fan2On, ScheduleAction.fan2Off, null));
      expect((d.hour, d.minute, d.endHour, d.endMinute), (12, 0, 14, 10));
    });

    testWidgets('옛 단건 — 시작 + 기존 시간이 종료', (tester) async {
      final out = await _pump(tester,
          initial: _mat(payload: const {'duration_ms': 6 * _hour}));
      final d = out.last!;
      expect(d.isSpan, isTrue);
      expect((d.hour, d.minute, d.endHour, d.endMinute), (20, 30, 2, 30));
      expect((d.offAction, d.payload), (ScheduleAction.fan2Off, null));
      expect(d.daysOfWeek, [1, 3]);
      expect(_text(tester, 'routine_end_hour'), '2');
    });

    testWidgets('한 쌍으로 저장된 예약은 끄는 시각 그대로', (tester) async {
      final out = await _pump(tester,
          pair: SchedulePair(
              on: _mat(),
              off: fixtureSchedule(
                  id: 'o',
                  action: ScheduleAction.fan2Off,
                  hour: 23,
                  minute: 40)));
      expect((out.last!.endHour, out.last!.endMinute), (23, 40));
    });

    testWidgets('길이를 모르는 켜기 낱개는 종료를 지어내지 않는다', (tester) async {
      final out = await _pump(tester, initial: _mat());
      expect(out.last!.isSpan, isFalse);
      expect(find.byKey(const Key('routine_end_hour')), findsNothing);
    });

    testWidgets('꺼 두면 지금처럼 단건', (tester) async {
      final out = await _pump(tester,
          device: ScheduleDevice.cool,
          matSpan: false,
          layout: ScheduleEditorLayout.classic);
      expect(out.last!.isSpan, isFalse);
      expect(out.last!.payload, {'duration_ms': _hour});
      expect(find.byKey(const Key('routine_after_60')), findsOneWidget);
    });
  });

  group('초안 지키기', () {
    testWidgets('구간 — 시각·요일이 새로 그려도 남는다', (tester) async {
      final first = await _pump(tester, device: ScheduleDevice.cool);
      await tester.tap(find.byKey(const Key('routine_start_am')));
      await tester.tap(find.byKey(const Key('routine_end_hour_up')));
      await tester.tap(find.byKey(const Key('routine_day_5')));
      await tester.pump();
      final kept = first.last!;
      final again =
          await _pump(tester, device: ScheduleDevice.cool, draft: kept);
      final d = again.last!;
      expect((d.hour, d.minute, d.endHour, d.endMinute, d.kind),
          (0, 0, 15, 0, ScheduleKind.weekly));
      expect(d.daysOfWeek, [5]);
    });

    testWidgets('수정 중이던 값이 저장된 값보다 먼저다', (tester) async {
      final initial = _mat(payload: const {'duration_ms': 6 * _hour});
      final first = await _pump(tester, initial: initial);
      await tester.tap(find.byKey(const Key('routine_end_hour_up')));
      await tester.tap(find.byKey(const Key('routine_day_1')));
      await tester.pump();
      final again = await _pump(tester, initial: initial, draft: first.last);
      expect(again.last!.endHour, 3);
      expect(again.last!.daysOfWeek, [3]);
    });

    testWidgets('LED 밝기·분무 시간', (tester) async {
      final led = await _pump(tester,
          device: ScheduleDevice.led,
          draft: const ScheduleDraft(
              action: ScheduleAction.ledOn,
              offAction: ScheduleAction.ledOff,
              kind: ScheduleKind.daily,
              hour: 8,
              minute: 0,
              endHour: 9,
              endMinute: 0,
              daysOfWeek: [],
              payload: {'brightness': 80}));
      expect(led.last!.payload, {'brightness': 80});
      final mist = await _pump(tester,
          device: ScheduleDevice.mist,
          draft: const ScheduleDraft(
              action: ScheduleAction.mist,
              kind: ScheduleKind.daily,
              hour: 8,
              minute: 0,
              daysOfWeek: [],
              payload: {'duration_ms': 5000}));
      expect(mist.last!.payload, {'duration_ms': 5000});
    });

    testWidgets('못 고르는 옛 분무 시간은 초안을 거쳐도 그대로', (tester) async {
      final initial = fixtureSchedule(
          id: 'x',
          action: ScheduleAction.mist,
          payload: const {'duration_ms': 1000});
      final first = await _pump(tester, initial: initial);
      final again = await _pump(tester, initial: initial, draft: first.last);
      expect(again.last!.payload, {'duration_ms': 1000});
    });
  });

  group('예약 기기 줄', () {
    testWidgets('없으면 그리지 않는다', (tester) async {
      await _pump(tester, device: ScheduleDevice.fan);
      expect(find.text('예약 기기'), findsNothing);
    });

    testWidgets('1대는 이름, 여러 대는 전체·n개와 이름 목록', (tester) async {
      var taps = 0;
      ScheduleEditorTargets targets(List<String> names, {bool isAll = false}) =>
          ScheduleEditorTargets(
              names: names, isAll: isAll, onTap: () => taps++);
      await _pump(tester,
          device: ScheduleDevice.fan, targets: targets(['레오파드 사육장']));
      expect(find.text('레오파드 사육장'), findsOneWidget);
      await tester.tap(find.text('예약 기기'));
      expect(taps, 1);

      await _pump(tester,
          device: ScheduleDevice.fan,
          targets: targets(['레오파드 사육장', '거실'], isAll: true));
      expect(find.text('전체'), findsOneWidget);
      expect(find.text('레오파드 사육 ···, 거실'), findsOneWidget);

      await _pump(tester,
          device: ScheduleDevice.fan, targets: targets(['레오파드 사육장', '거실']));
      expect(find.text('2개'), findsOneWidget);
    });

    testWidgets('onTap이 없으면 눌리지 않는다', (tester) async {
      await _pump(tester,
          device: ScheduleDevice.fan,
          targets: const ScheduleEditorTargets(
              names: ['거실'], isAll: false, onTap: null));
      await tester.tap(find.text('예약 기기'));
      expect(tester.takeException(), isNull);
    });
  });

  group('Figma 수치', () {
    double top(WidgetTester t, Finder f) => t.getTopLeft(f).dy;

    testWidgets('2481:14933 시트 — 137·16·137·16·71·16·110', (tester) async {
      await _pump(tester,
          device: ScheduleDevice.fan,
          targets: ScheduleEditorTargets(
              names: const ['크랑이 사육장', '레오파드 사육장', '거실', '4번 사육장', '5번 사육장'],
              isAll: true,
              onTap: () {}));
      expect(tester.getTopLeft(find.text('시작')), const Offset(12, 0));
      // 라벨 19 바로 아래에서 휠이 시작한다.
      expect(top(tester, find.byKey(const Key('routine_start_hour_up'))),
          closeTo(19, .6));
      expect(top(tester, find.text('종료')), closeTo(153, .8));
      expect(top(tester, find.text('반복')), closeTo(306, 1));
      final day = tester.getRect(find.byKey(const Key('routine_day_1')));
      expect(day.top, closeTo(333, 1));
      expect((day.left, day.height), (0, 44));
      expect(day.width, closeTo(45.9, .1));
      final card = tester.getRect(find.byKey(ScheduleEditorBody.targetsKey));
      expect(card.top, closeTo(393, 1));
      expect((card.width, card.height), (345, 110));
      expect(tester.getTopLeft(find.text('예약 기기')).dx, 16);
      expect(tester.getTopRight(find.text('전체')).dx, closeTo(307, 1));
      final names = tester.widget<Text>(find.textContaining('4번')).style!;
      expect(names.color, const Color(0xFF626262));
      expect(names.height! * 16, 21);
      final value = tester.widget<Text>(find.text('전체')).style!;
      expect((value.fontSize, value.fontWeight, value.color),
          (16, FontWeight.w500, const Color(0xFF949090)));
    });

    testWidgets('2481:16790 — 1대는 44 한 줄', (tester) async {
      await _pump(tester,
          device: ScheduleDevice.fan,
          targets: ScheduleEditorTargets(
              names: const ['크랑이 사육장'], isAll: false, onTap: () {}));
      expect(tester.getSize(find.byKey(ScheduleEditorBody.targetsKey)),
          const Size(345, 44));
    });

    testWidgets('2379:11597 전체 화면 — 라벨 4, 사이 20, 휠 120', (tester) async {
      await _pump(tester,
          device: ScheduleDevice.fan,
          width: 369,
          layout: ScheduleEditorLayout.screen,
          targets: ScheduleEditorTargets(
              names: const ['가', '나', '다'], isAll: false, onTap: () {}));
      final up = tester.getRect(find.byKey(const Key('routine_start_hour_up')));
      expect((up.left, up.width), (106, 120));
      expect(up.top, closeTo(23, .6));
      expect(
          tester.getRect(find.byKey(const Key('routine_start_minute_up'))).left,
          249);
      expect(top(tester, find.text('종료')), closeTo(161, .8));
      expect(top(tester, find.text('반복')), closeTo(322, 1));
      final card = tester.getRect(find.byKey(ScheduleEditorBody.targetsKey));
      expect(card.top, closeTo(413, 1));
      expect(card.height, 89);
    });
  });

  for (final (name, theme) in [
    ('라이트', AppTheme.light),
    ('다크', AppTheme.dark),
  ]) {
    testWidgets('$name — 폭 272(320 화면)·글자 2배에서 넘치지 않는다', (tester) async {
      for (final d in ScheduleDevice.pickable) {
        await _pump(tester,
            device: d,
            width: 272,
            scale: 2,
            theme: theme,
            targets: ScheduleEditorTargets(
                names: const ['아주아주 긴 사육장 이름', '거실'],
                isAll: false,
                onTap: () {}));
        expect(tester.takeException(), isNull, reason: d.name);
      }
    });
  }
}
