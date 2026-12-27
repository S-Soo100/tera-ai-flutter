// 예약 탭 테스트의 가짜 세계 — [BulkWorld]의 기기에 [ScheduleServer]의 예약을
// 얹는다. 겹침·끄기·저장 순서는 진짜 `ScheduleActions`와 `BulkControl`을 지나고,
// REST와 명령이 [server]의 log 한 곳에 순서대로 남는다. 밖으로는 아무것도 안 간다.
// ignore_for_file: implementation_imports
import 'dart:convert';
import 'dart:io';

import 'package:clock/clock.dart';
import 'package:easy_localization/src/localization.dart';
import 'package:easy_localization/src/translations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vivanaut/core/config/feature_flags.dart';
import 'package:vivanaut/core/theme/app_theme.dart';
import 'package:vivanaut/features/home/data/schedule_notification_sync.dart';
import 'package:vivanaut/features/home/domain/all_schedules.dart';
import 'package:vivanaut/features/home/domain/schedule.dart';
import 'package:vivanaut/features/home/domain/schedule_device.dart';
import 'package:vivanaut/features/home/domain/schedule_last_run.dart';
import 'package:vivanaut/features/home/presentation/schedule_providers.dart';
import 'package:vivanaut/features/home/presentation/widgets/control/control_sheet.dart';
import 'package:vivanaut/features/home/presentation/widgets/control/device_picker_page.dart';
import 'package:vivanaut/features/home/presentation/widgets/control_feedback.dart';

import '../schedule_server.dart';
import 'bulk_sheet_fixtures.dart';

export '../schedule_server.dart';
export 'bulk_sheet_fixtures.dart';

/// 2026-12-23은 수요일.
final kWedNoon = DateTime(2026, 12, 23, 12);

const kNames = {'a': '크랑이 사육장', 'b': '레오파드 사육장', 'c': '거실'};

class _NoSync implements ScheduleNotificationSync {
  @override
  Future<void> syncAll(AllSchedules schedules) async {}
  @override
  Future<void> sync(String deviceId, List<Schedule> schedules) async {}
  @override
  Future<void> cancelSchedules() async {}
  @override
  Future<bool> pruneExcept(Set<String> deviceIds) async => false;
  @override
  Future<bool> isFull() async => false;
}

class ScheduleWorld {
  ScheduleWorld([List<String> ids = const ['a', 'b', 'c']])
      : bulk = BulkWorld(ids) {
    bulk.names.addAll(kNames);
    bulk.onSend = server.log.add;
  }

  final BulkWorld bulk;
  final server = ScheduleServer();
  final runs = <String, Map<String, ScheduleLastRun>>{};

  ProviderContainer get container => bulk.container;
  List<String> get log => server.log;

  /// 켜는 예약 [scheduleId]가 [ago] 전에 켜서 돌고 있다.
  void running(String id, String scheduleId,
          {ScheduleDevice device = ScheduleDevice.fan,
          Duration ago = const Duration(hours: 1),
          Duration? timer}) =>
      bulk.turnedOn(id, device,
          ago: ago, duration: timer, source: 'schedule', sourceId: scheduleId);

  List<Override> get overrides => [
        ...bulk.overrides,
        scheduleRepositoryProvider.overrideWithValue(server),
        scheduleNotificationSyncProvider.overrideWithValue(_NoSync()),
        scheduleLastRunsForProvider
            .overrideWith((ref, id) async => runs[id] ?? const {}),
        integratedControlProvider.overrideWithValue(true),
      ];
}

Future<void> loadKo() async {
  final fonts = FontLoader('Pretendard');
  for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
    fonts.addFont(rootBundle.load('assets/fonts/Pretendard-$w.otf'));
  }
  await fonts.load();
  final ko = jsonDecode(File('assets/l10n/ko.json').readAsStringSync())
      as Map<String, dynamic>;
  Localization.load(const Locale('ko'), translations: Translations(ko));
}

/// 수요일 정오에 시작해 테스트 시간만큼 흐르는 시계로 돈다.
void scheduleTest(
        String name, Future<void> Function(WidgetTester tester) body) =>
    testWidgets(name, (tester) async {
      final start = tester.binding.clock.now();
      await withClock(
          Clock(
              () => kWedNoon.add(tester.binding.clock.now().difference(start))),
          () async {
        await body(tester);
        ControlFeedback.hideCurrent();
        await drainBulk(tester);
      });
    });

/// [child]를 여는 화면. 루트 컨테이너를 [ScheduleWorld.bulk]에 넣는다.
Future<void> pumpHost(WidgetTester tester, ScheduleWorld w,
    void Function(BuildContext context, WidgetRef ref) onOpen,
    {Size size = const Size(393, 852),
    double scale = 1,
    bool dark = false}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
      overrides: w.overrides,
      child: MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: dark ? AppTheme.dark : AppTheme.light,
          builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                  padding: const EdgeInsets.only(top: 62, bottom: 34),
                  textScaler: TextScaler.linear(scale)),
              child: child!),
          home: Scaffold(
              body: Consumer(
                  builder: (context, ref, _) => TextButton(
                      onPressed: () => onOpen(context, ref),
                      child: const Text('open')))))));
  w.bulk.container =
      ProviderScope.containerOf(tester.element(find.text('open')));
}

/// 예약 탭으로 시트를 연다. [deviceId]가 null이면 일괄.
Future<void> openSchedules(
  WidgetTester tester,
  ScheduleWorld w, {
  String? deviceId,
  ScheduleDevice device = ScheduleDevice.fan,
  Size size = const Size(393, 852),
  double scale = 1,
  bool dark = false,
}) async {
  await pumpHost(
      tester,
      w,
      (context, ref) => openControlSheet(context, ref,
          scope: deviceId == null
              ? const ControlScope.bulk()
              : ControlScope.single(deviceId),
          device: device,
          initialTab: DeviceControlTab.scheduled),
      size: size,
      scale: scale,
      dark: dark);
  await tester.tap(find.text('open'));
  await tester.pump();
  await settleSheet(tester);
}

/// 쓰기와 기기 확인이 끝날 때까지.
Future<void> waitWrites(WidgetTester tester, [int seconds = 3]) async {
  for (var i = 0; i < seconds * 10; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

Future<void> tapOn(WidgetTester tester, Finder f) async {
  await tester.ensureVisible(f);
  await tester.pump();
  await tester.tap(f);
  await settleSheet(tester);
}

Finder pickerRow(String id) => find.byKey(DevicePickerPage.rowKey(id));
final modalConfirm = find.byKey(const Key('viva_modal_confirm'));
final modalCancel = find.byKey(const Key('viva_modal_cancel'));
String modalDetail(WidgetTester tester) => tester
    .widget<Text>(find.byKey(const Key('viva_modal_detail')))
    .textSpan!
    .toPlainText()
    .replaceAll('\u2060', '');

final feedbackBar = find.byKey(const Key('control_feedback_bar'));

/// 떠 있는 안내 글. 없으면 null.
String? feedbackText(WidgetTester tester) => feedbackBar.evaluate().isEmpty
    ? null
    : tester
        .widget<Text>(
            find.descendant(of: feedbackBar, matching: find.byType(Text)).first)
        .data;

/// 안내가 뜰 때까지. 거절을 다시 보내는 시간이 있어 길게 걸릴 수 있다.
Future<void> waitFeedback(WidgetTester tester) async {
  for (var i = 0; i < 600 && feedbackBar.evaluate().isEmpty; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}
