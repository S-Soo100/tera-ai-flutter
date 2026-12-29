// 카드 홈 화면 — 머리·칩·카드·일괄 제어 시트. 라이브는 home_card_live_test.
import 'dart:io';
import 'dart:ui' show Tristate;

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vivanaut/core/theme/viva_colors.dart';
import 'package:vivanaut/features/home/presentation/cage_control_actions.dart';
import 'package:vivanaut/features/home/domain/mist_lock.dart';
import 'package:vivanaut/features/home/domain/env_realtime_values.dart';
import 'package:vivanaut/features/home/domain/schedule_device.dart';
import 'package:vivanaut/features/home/presentation/control_pending.dart';
import 'package:vivanaut/features/home/presentation/home_control_providers.dart';
import 'package:vivanaut/features/home/presentation/home_set_providers.dart';
import 'package:vivanaut/features/home/presentation/integrated_home_view.dart';
import 'package:vivanaut/features/home/presentation/widgets/bulk_dock_sheet.dart';
import 'package:vivanaut/features/home/presentation/widgets/control/control_sheet.dart';
import 'package:vivanaut/features/home/presentation/widgets/control_loading_overlay.dart';
import 'package:vivanaut/features/home/presentation/widgets/device_sheet_parts.dart';
import 'package:vivanaut/features/home/presentation/widgets/home_card_view.dart';
import 'package:vivanaut/features/home/presentation/widgets/home_filter_chips.dart';
import 'package:vivanaut/features/home/presentation/widgets/home_header_bar.dart';
import 'package:vivanaut/features/home/presentation/widgets/running_timer_chip.dart';
import 'package:vivanaut/features/my_cage/domain/actuator_state.dart';
import 'package:vivanaut/features/my_cage/domain/device.dart';
import 'package:vivanaut/core/theme/app_theme.dart';
import 'package:vivanaut/features/my_cage/domain/motion_clip.dart';
import 'package:vivanaut/features/my_cage/domain/telemetry_reading.dart';
import 'package:vivanaut/features/my_cage/presentation/lcd_name_sync_providers.dart';
import 'package:vivanaut/features/my_cage/presentation/supabase_module_providers.dart';
import 'package:vivanaut/shared/widgets/figma_icon.dart';

import '../../helpers/fake_lcd_name_sync.dart';
import 'card_home_fixtures.dart';
import 'control/schedule_sheet_fixtures.dart';
import 'control_sheet_fixtures.dart' show reading;
import 'home_card_fixtures.dart';

const _on = ActuatorState.on;
const _toast = '현재는 사용할 수 없는 기능입니다';

final _all = find.byKey(HomeFilterChips.allKey);
Finder _chip(String id) => find.byKey(HomeFilterChips.chipKey(id));
Finder _card(String id) => find.byKey(HomeCardView.cardKey(id));
Finder _box(String id) => find.byKey(HomeCardView.boxKey(id));
Finder _icon(String id, ScheduleDevice d) =>
    find.byKey(HomeCardView.iconKey(id, d));
Finder _tile(ScheduleDevice d) => find.byKey(BulkDockSheet.tileKey(d));
final _sheet = find.byKey(BulkDockSheet.sheetKey);
final _toggle = find.byKey(BulkDockSheet.toggleKey);

class _Sync extends FakeLcdNameSync {
  final runs = <String>[];
  @override
  Future<void> runOne(String deviceRowId) async => runs.add(deviceRowId);
}

String _status(WidgetTester tester, ScheduleDevice d) => tester
    .widgetList<Text>(
        find.descendant(of: _tile(d), matching: find.byType(Text)))
    .last
    .data!;

String _glyph(WidgetTester tester, Finder within) => tester
    .widget<FigmaIcon>(
        find.descendant(of: within, matching: find.byType(FigmaIcon)))
    .name;

Rect _textRect(WidgetTester tester, Finder within, String text) =>
    tester.getRect(find.descendant(of: within, matching: find.text(text)));

Color? _textColor(WidgetTester tester, Finder within, String text) => tester
    .widget<Text>(find.descendant(of: within, matching: find.text(text)))
    .style
    ?.color;

Future<void> _tap(WidgetTester tester, Finder f) async {
  await tester.tap(f);
  await waitFor(tester, 600);
}

/// Figma 2303:19441과 같은 카드 — 통합 모듈, 사육 모듈, 크레캠, 사육 모듈 둘.
CardHome _figma() => CardHome()
  ..w.bulk.ids.remove('e')
  ..paired['a'] = cardCamera('cam-a', day: 1)
  ..alone.add(cardCamera('cam', day: 2, name: '거실'))
  ..order.values['u'] = ['a', 'b', 'cam', 'c', 'd'];

void main() {
  setUpAll(loadKo);

  group('Figma 좌표', () {
    scheduleTest('머리와 칩(2303:19441)', (tester) async {
      await pumpCardHome(tester, _figma());
      final title = tester.getRect(find.text('Home'));
      expect(title.left, 20);
      expect(title.center.dy, closeTo(84, .6));
      expect(tester.getRect(find.byKey(HomeHeaderBar.addButtonKey)),
          const Rect.fromLTWH(281, 62, 44, 44));
      expect(tester.getRect(find.byKey(HomeHeaderBar.personButtonKey)),
          const Rect.fromLTWH(337, 62, 44, 44));

      final all = tester.getRect(_all);
      expect(all.topLeft, const Offset(12, 114));
      expect(all.height, 44);
      expect(all.width, closeTo(80, 1));
      final first = tester.getRect(_chip('a'));
      expect(first.left, closeTo(all.right + 8, .01));
      expect(first.top, 114);
      expect(first.width, closeTo(129, 1.5));
      expect(tester.getRect(_chip('b')).left, closeTo(first.right + 8, .01));
    });

    scheduleTest('카드 세 종류(2305:5642·5610·5674)', (tester) async {
      await pumpCardHome(tester, _figma());
      final a = tester.getRect(_card('a'));
      expect(a.topLeft, const Offset(12, 170));
      expect(a.width, 369);
      expect(a.height, closeTo(419, .1));
      final video = tester.getRect(find.byKey(HomeCardView.videoKey('a')));
      expect(video.size.height, closeTo(271, .01));
      final expand = tester.getRect(find.byKey(HomeCardView.expandKey('a')));
      expect(expand.size, const Size(32, 32));
      expect(video.right - expand.right, 12);
      expect(video.bottom - expand.bottom, closeTo(12, .01));

      final b = tester.getRect(_card('b'));
      expect(b.top, closeTo(a.bottom + 12, .01));
      expect(b.height, closeTo(148, .1));
      final cam = tester.getRect(_card('cam'));
      expect(cam.top, closeTo(b.bottom + 12, .01));
      expect(cam.height, closeTo(322, .1));

      final box = tester.getRect(_box('a'));
      expect(box.height, closeTo(75, .1));
      expect(box.top, closeTo(441, .1));
      final name = _textRect(tester, _box('a'), '크랑이네 사육장');
      expect(name.topLeft.dx, 28);
      expect(name.top - box.top, closeTo(16, .1));
      final temp = _textRect(tester, _box('a'), '32.1℃');
      expect(temp.left, 28);
      expect(temp.top - box.top, closeTo(39, .5));
      expect(_textRect(tester, _box('a'), '60.0%').left, 200.5);
      for (final (d, center) in [
        (ScheduleDevice.fan, 57.75),
        (ScheduleDevice.mist, 149.75),
        (ScheduleDevice.cool, 242.75),
        (ScheduleDevice.led, 335.25),
      ]) {
        final icon = tester.getRect(find.descendant(
            of: _icon('a', d), matching: find.byType(FigmaIcon)));
        expect(icon.size, const Size(40, 40));
        expect(icon.center.dx, closeTo(center, .6));
        expect(icon.top - a.top, closeTo(533 - 170, .1));
      }
    });

    scheduleTest('일괄 제어 시트 펼침·접힘(2303:19829)', (tester) async {
      await pumpCardHome(tester, _figma());
      final open = tester.getRect(_sheet);
      expect(open, rectMoreOrLessEquals(const Rect.fromLTWH(0, 615, 393, 237)));
      expect(_textRect(tester, _sheet, '일괄 제어').topLeft,
          within(distance: 1, from: const Offset(28, 639)));
      final schedule = _textRect(tester, _sheet, '예약 설정');
      expect(schedule.left, closeTo(285, 1.5));
      expect(tester.getRect(_tile(ScheduleDevice.fan)),
          rectMoreOrLessEquals(const Rect.fromLTWH(24, 676, 168.5, 72)));
      expect(tester.getRect(_tile(ScheduleDevice.mist)),
          rectMoreOrLessEquals(const Rect.fromLTWH(200.5, 676, 168.5, 72)));
      expect(tester.getRect(_tile(ScheduleDevice.cool)),
          rectMoreOrLessEquals(const Rect.fromLTWH(24, 756, 168.5, 72)));
      final fan = _tile(ScheduleDevice.fan);
      expect(
          tester.getRect(
              find.descendant(of: fan, matching: find.byType(FigmaIcon))),
          const Rect.fromLTWH(40, 692, 40, 40));
      expect(_textRect(tester, fan, '환기팬').left, 88);
      expect(_textRect(tester, fan, '환기팬').top, closeTo(692, .5));
      expect(_textRect(tester, fan, '전체 꺼짐').top, closeTo(715, .5));

      await _tap(tester, _toggle);
      expect(tester.getRect(_sheet),
          rectMoreOrLessEquals(const Rect.fromLTWH(0, 783, 393, 69)));
    });
  });

  scheduleTest('화살표는 그림에서 잰 #949090, 사진을 읽는 동안 영상 자리는 어두운 면이다', (tester) async {
    final h = CardHome()..paired['a'] = cardCamera('cam-a', day: 1);
    // 파일이 아직 풀리지 않은 사진 — 테스트에서는 끝까지 그려지지 않는다.
    h.photos['cam-a'] = MotionClip(
        id: 'clip',
        cameraId: 'cam-a',
        startedAt: DateTime(2026, 12, 23),
        durationSec: 10);
    h.photoFiles['clip'] = File('assets/images/logo.png');
    await pumpCardHome(tester, h);
    final arrows = tester
        .widgetList<FigmaIcon>(find.byType(FigmaIcon))
        .where((i) => i.name == FigmaIcons.arrowNext);
    expect(arrows.length, 6); // 카드 5 + 예약 설정
    expect(arrows.map((i) => i.color).toSet(), {VivaColors.labelQuaternary});
    final video = find.byKey(HomeCardView.videoKey('a'));
    expect(find.descendant(of: video, matching: find.byType(Image)),
        findsOneWidget);
    expect(
        find.descendant(
            of: video,
            matching: find.byWidgetPredicate(
                (w) => w is ColoredBox && w.color == AppTheme.liveSurface)),
        findsOneWidget);
  });

  group('칩', () {
    CardHome world() => CardHome()
      ..alone.add(cardCamera('cam', day: 1, name: '거실'))
      ..w.bulk.state['a'] = reading(fan: _on, fan2: ActuatorState.off, led: _on)
      ..w.bulk.state['b'] =
          reading(fan: _on, fan2: ActuatorState.off, led: ActuatorState.off);

    scheduleTest('고르고 더하고 모두 풀면 전체이며 일괄 시트는 그대로다', (tester) async {
      final h = world();
      await pumpCardHome(tester, h);
      void sheetUnchanged() {
        expect(_sheet, findsOneWidget);
        expect(_status(tester, ScheduleDevice.fan), '2/5 켜짐');
      }

      expect(find.byType(HomeCardView), findsNWidgets(6));
      sheetUnchanged();
      await revealChip(tester, _chip('cam'));
      await _tap(tester, _chip('cam'));
      expect(find.byType(HomeCardView), findsOneWidget);
      expect(_card('cam'), findsOneWidget);
      sheetUnchanged();
      await revealChip(tester, _chip('b'));
      await _tap(tester, _chip('b'));
      expect(find.byType(HomeCardView), findsNWidgets(2));
      sheetUnchanged();
      await _tap(tester, _tile(ScheduleDevice.fan));
      expect(find.byType(BulkControlSheet), findsOneWidget);
      expect(find.text('전체 기기'), findsOneWidget);
      await tester.tapAt(const Offset(196, 80));
      await waitFor(tester, 600);
      await revealChip(tester, _chip('b'));
      await _tap(tester, _chip('b'));
      await revealChip(tester, _chip('cam'));
      await _tap(tester, _chip('cam'));
      expect(find.byType(HomeCardView), findsNWidgets(6));
      sheetUnchanged();
    });

    scheduleTest('전체 — 골라 둔 동안은 전체 보기, 전체일 때는 순서 변경', (tester) async {
      final semantics = tester.ensureSemantics();
      final h = world();
      await pumpCardHome(tester, h);
      expect(find.bySemanticsLabel('전체 보기'), findsNothing);
      expect(
          tester.getSemantics(find.bySemanticsLabel('전체, 기기 순서 변경')),
          matchesSemantics(
              label: '전체, 기기 순서 변경',
              isButton: true,
              hasSelectedState: true,
              isSelected: true,
              hasTapAction: true,
              isFocusable: true,
              hasFocusAction: true));
      await _tap(tester, _chip('a'));
      expect(find.bySemanticsLabel('전체, 기기 순서 변경'), findsNothing);
      await _tap(tester, find.bySemanticsLabel('전체 보기'));
      expect(find.byType(HomeCardView), findsNWidgets(6));
      expect(h.path, '/home');
      await _tap(tester, _all);
      expect(h.path, '/home/order');
      semantics.dispose();
    });

    scheduleTest('전체는 왼쪽에 남고 다른 칩이 그 밑으로 지나간다(2377:9021)', (tester) async {
      await pumpCardHome(tester, world());
      expect(find.byKey(HomeFilterChips.fadeKey), findsNothing);
      await tester.drag(_chip('b'), const Offset(-150, 0));
      await waitFor(tester, 600);
      expect(tester.getRect(_all).left, 12);
      expect(tester.getRect(_chip('a')).left, lessThan(0));
      expect(tester.getRect(find.byKey(HomeFilterChips.fadeKey)).topLeft,
          const Offset(0, 114));
      expect(tester.getRect(find.byKey(HomeFilterChips.fadeKey)).width,
          closeTo(120, 1));
      // 겹친 자리를 누르면 '전체'다.
      final h = tester.getCenter(_all);
      await tester.tapAt(h);
      await waitFor(tester, 600);
      expect(find.byType(IntegratedHomeView), findsNothing);
    });

    scheduleTest('선택은 검은 바탕 흰 글자 600, 나머지는 흰 바탕 500', (tester) async {
      await pumpCardHome(tester, world());
      await _tap(tester, _chip('a'));
      Material material(Finder f) =>
          tester.widget(f.evaluate().single.widget is Material
              ? f
              : find.descendant(of: f, matching: find.byType(Material)).first);
      expect(material(_chip('a')).color, VivaColors.labelPrimary);
      expect(material(_chip('b')).color, Colors.white);
      expect(_textColor(tester, _chip('a'), kCardNames['a']!),
          VivaColors.fillBack);
      TextStyle style(String id) => tester
          .widget<Text>(find.descendant(
              of: _chip(id), matching: find.text(kCardNames[id]!)))
          .style!;
      expect(style('a').fontWeight, FontWeight.w600);
      expect(style('b').fontWeight, FontWeight.w500);
      expect(style('b').color, VivaColors.labelSecondary);
      expect(style('b').fontSize, 16);
    });
  });

  group('카드', () {
    scheduleTest('값은 지금 홈과 같은 규칙 — 없으면 --, 오프라인이면 흐린 값과 안내', (tester) async {
      final h = _figma()
        ..env['a'] = CardHome.envOf(null, null)
        ..env['b'] = CardHome.envOf(31, 55.5,
            freshness: EnvFreshness.offline, at: DateTime(2026, 12, 23, 9, 5))
        ..w.bulk.link['b'] = ModuleLink.offline;
      await pumpCardHome(tester, h);
      expect(find.descendant(of: _box('a'), matching: find.text('--')),
          findsNWidgets(2));
      expect(_textColor(tester, _box('a'), kCardNames['a']!),
          VivaColors.labelTertiary);
      expect(_textColor(tester, _box('b'), kCardNames['b']!),
          VivaColors.labelQuaternary);
      expect(_textColor(tester, _box('b'), '31.0℃'), VivaColors.fillIcon);
      expect(_textRect(tester, _box('b'), '55.5%').left, 200.5);
      expect(
          find.descendant(
              of: _box('b'), matching: find.text('오프라인 · 09:05 기준')),
          findsOneWidget);
    });

    scheduleTest('오프라인 값이 오늘 것이 아니면 날짜도 보인다', (tester) async {
      final h = _figma()
        ..env['b'] = CardHome.envOf(31, 55.5,
            freshness: EnvFreshness.offline,
            age: const Duration(days: 4),
            at: DateTime(2026, 12, 25, 22, 34))
        ..w.bulk.link['b'] = ModuleLink.offline;
      await pumpCardHome(tester, h);
      expect(find.text('오프라인 · 12/25 22:34 기준'), findsOneWidget);
    });

    scheduleTest('온도 글자를 눌러도 그 사육장의 기존 홈이 열린다', (tester) async {
      final h = CardHome();
      await pumpCardHome(tester, h);
      await _tap(
          tester, find.descendant(of: _box('b'), matching: find.text('32.1℃')));
      expect(h.path, '/home/cage');
      expect(h.container.read(selectedHomeDeviceIdProvider), 'b');
    });

    scheduleTest('아이콘 — 누른 카드의 시트가 열리고 명령도 그 기기로 간다', (tester) async {
      final h = CardHome();
      await pumpCardHome(tester, h);
      final selected = h.container.read(selectedHomeDeviceIdProvider);
      await _tap(tester, _icon('b', ScheduleDevice.fan));
      final sheet = find.byType(ControlSheet);
      expect(find.descendant(of: sheet, matching: find.text(kCardNames['b']!)),
          findsOneWidget);
      await tester.tap(find.byKey(DeviceSheetKeys.powerSwitch));
      await waitFor(tester, 1500);
      expect(h.w.bulk.sent.map((c) => c.id).toSet(), {'b'});
      expect(h.container.read(selectedHomeDeviceIdProvider), selected);
      expect(h.path, '/home');
    });

    scheduleTest('아이콘 색과 낭독기 이름은 상태를 따른다', (tester) async {
      final semantics = tester.ensureSemantics();
      final h = CardHome()
        ..w.bulk.state['a'] =
            reading(fan: _on, fan2: _on, led: ActuatorState.off, relay: _on);
      await pumpCardHome(tester, h);
      expect(_glyph(tester, _icon('a', ScheduleDevice.fan)), FigmaIcons.fanOn);
      expect(
          _glyph(tester, _icon('a', ScheduleDevice.mist)), FigmaIcons.mistOn);
      expect(
          _glyph(tester, _icon('a', ScheduleDevice.cool)), FigmaIcons.heatOn);
      expect(_glyph(tester, _icon('a', ScheduleDevice.led)), FigmaIcons.ledOff);
      expect(_glyph(tester, _icon('b', ScheduleDevice.fan)), FigmaIcons.fanOff);
      Finder inCard(String id, String label) => find.descendant(
          of: _card(id), matching: find.bySemanticsLabel(label));
      expect(inCard('a', '환기팬, 켜짐'), findsOneWidget);
      expect(inCard('a', '분무, 작동 중'), findsOneWidget);
      expect(inCard('a', '온열 매트, 켜짐'), findsOneWidget);
      expect(inCard('a', 'LED, 꺼짐'), findsOneWidget);
      expect(inCard('b', '환기팬, 꺼짐'), findsOneWidget);
      semantics.dispose();
    });

    scheduleTest('연결이 끊긴 카드는 마지막 상태를 켜짐으로 칠하지 않는다', (tester) async {
      final semantics = tester.ensureSemantics();
      final h = CardHome()
        ..w.bulk.state['a'] = reading(fan: _on, fan2: _on, led: _on, relay: _on)
        ..w.bulk.link['a'] = ModuleLink.offline;
      await pumpCardHome(tester, h);
      for (final (d, off, label) in [
        (ScheduleDevice.fan, FigmaIcons.fanOff, '환기팬, 상태 모름'),
        (ScheduleDevice.mist, FigmaIcons.mistOff, '분무, 상태 모름'),
        (ScheduleDevice.cool, FigmaIcons.heatOff, '온열 매트, 상태 모름'),
        (ScheduleDevice.led, FigmaIcons.ledOff, 'LED, 상태 모름'),
      ]) {
        expect(_glyph(tester, _icon('a', d)), off);
        expect(
            find.ancestor(
                of: _icon('a', d),
                matching: find.byWidgetPredicate(
                    (w) => w is Opacity && w.opacity == .5)),
            findsOneWidget);
        expect(
            find.descendant(
                of: _card('a'), matching: find.bySemanticsLabel(label)),
            findsOneWidget);
      }
      semantics.dispose();
    });

    scheduleTest('연결이 끊기면 매트를 못 쓰는 기기도 비활성화가 아니라 상태 모름', (tester) async {
      final semantics = tester.ensureSemantics();
      final h = CardHome()
        ..w.bulk.link['a'] = ModuleLink.offline
        ..w.bulk.caps['a'] = const {'hub': false}
        ..w.bulk.caps['b'] = const {'hub': false};
      await pumpCardHome(tester, h);
      Finder inCard(String id, String label) => find.descendant(
          of: _card(id), matching: find.bySemanticsLabel(label));
      expect(inCard('a', '온열 매트, 상태 모름'), findsOneWidget);
      expect(inCard('b', '온열 매트, 비활성화'), findsOneWidget);
      semantics.dispose();
    });

    scheduleTest('연결 끊김은 안 눌리고, 매트를 못 쓰면 준비 중 안내', (tester) async {
      final h = CardHome()
        ..w.bulk.link['a'] = ModuleLink.offline
        ..w.bulk.caps['b'] = const {'hub': false};
      await pumpCardHome(tester, h);
      await _tap(tester, _icon('a', ScheduleDevice.fan));
      await _tap(tester, _icon('a', ScheduleDevice.cool));
      expect(find.byType(ControlSheet), findsNothing);
      expect(find.text(_toast), findsNothing);
      await _tap(tester, _icon('b', ScheduleDevice.cool));
      expect(find.byType(ControlSheet), findsNothing);
      expect(find.text(_toast), findsOneWidget);
    });

    scheduleTest('확인 대기 중에는 그 카드만 잠기고 누른 칸이 목표 상태로 빛난다', (tester) async {
      final h = CardHome();
      await pumpCardHome(tester, h);
      h.container
          .read(controlPendingProvider('a').notifier)
          .begin(ScheduleDevice.fan, true);
      await tester.pump();
      expect(
          find.descendant(
              of: _icon('a', ScheduleDevice.fan),
              matching: find.byType(ControlLoadingOverlay)),
          findsOneWidget);
      expect(find.byType(ControlLoadingOverlay), findsOneWidget);
      expect(_glyph(tester, _icon('a', ScheduleDevice.fan)), FigmaIcons.fanOn);
      await tester.tap(_icon('a', ScheduleDevice.led));
      await waitFor(tester, 600);
      expect(find.byType(ControlSheet), findsNothing);
      await tester.tap(_icon('b', ScheduleDevice.led));
      await waitFor(tester, 600);
      expect(find.byType(ControlSheet), findsOneWidget);
    });

    scheduleTest('릴레이 히터가 켜져 잠겨 있어도 히터는 보이지 않는다', (tester) async {
      final base = reading(fan2: ActuatorState.off, led: ActuatorState.off);
      final h = _figma()
        ..w.bulk.state['a'] = TelemetryReading(
            deviceId: 'a',
            tA: 30,
            hA: 50,
            aOk: true,
            tB: null,
            hB: null,
            bOk: false,
            relay: base.relay,
            fan: base.fan,
            fan2: base.fan2,
            heaterState: _on,
            heaterLocked: true,
            ts: base.ts,
            led: base.led,
            ledBrightness: null);
      await pumpCardHome(tester, h);
      expect(find.textContaining('히터'), findsNothing);
      for (final d in ScheduleDevice.pickable) {
        await _tap(tester, _icon('a', d));
        expect(find.textContaining('히터'), findsNothing);
        await tester.tapAt(const Offset(196, 80));
        await waitFor(tester, 600);
      }
      expect(h.w.bulk.actions.where((a) => a.contains('heater')), isEmpty);
    });

    scheduleTest('오프라인이던 사육장이 켜지면 대기 중인 이름을 한 번 보낸다', (tester) async {
      final h = CardHome();
      final sync = _Sync();
      await pumpCardHome(tester, h,
          extra: [lcdNameSyncProvider.overrideWithValue(sync)]);
      h.linkStatus['b']!
          .add(const DeviceLinkStatus(isOnline: false, lastSeenAt: null));
      await waitFor(tester, 300);
      expect(sync.runs, isEmpty);
      h.linkStatus['b']!
          .add(const DeviceLinkStatus(isOnline: true, lastSeenAt: null));
      await waitFor(tester, 300);
      expect(sync.runs, ['b']);
    });
  });

  group('일괄 제어 시트', () {
    scheduleTest('개수 — 전체 꺼짐·일부·전체 켜짐, 끊긴 사육장은 세지 않는다', (tester) async {
      final h = CardHome();
      for (final id in ['b', 'c', 'd', 'e']) {
        h.w.bulk.caps[id] = const {'hub': false};
      }
      h.w.bulk
        ..state['a'] = reading(fan: _on, fan2: _on, led: _on)
        ..state['b'] = reading(fan: _on, led: _on)
        ..state['c'] = reading(fan: _on, led: _on)
        // LED가 없는 사육장은 m에서 뺀다.
        ..state['d'] = reading()
        ..state['e'] = reading()
        ..link['c'] = ModuleLink.offline;
      await pumpCardHome(tester, h);
      expect(_status(tester, ScheduleDevice.fan), '2/5 켜짐');
      expect(_status(tester, ScheduleDevice.mist), '전체 꺼짐');
      expect(_status(tester, ScheduleDevice.cool), '전체 켜짐');
      expect(_status(tester, ScheduleDevice.led), '2/3 켜짐');
      expect(_glyph(tester, _tile(ScheduleDevice.fan)), FigmaIcons.fanOn);
      expect(_glyph(tester, _tile(ScheduleDevice.mist)), FigmaIcons.mistOff);
      expect(_textColor(tester, _tile(ScheduleDevice.mist), '전체 꺼짐'),
          VivaColors.labelQuaternary);
      expect(_textColor(tester, _tile(ScheduleDevice.fan), '2/5 켜짐'),
          VivaColors.labelSecondary);
      expect(_textColor(tester, _tile(ScheduleDevice.cool), '온열 매트'),
          VivaColors.labelSecondary);
    });

    scheduleTest('분무 중 — 보고를 놓쳐도 카드와 바가 함께 켜지고 함께 꺼진다', (tester) async {
      final h = CardHome()..w.bulk.link['c'] = ModuleLink.offline;
      await pumpCardHome(tester, h);
      expect(_status(tester, ScheduleDevice.mist), '전체 꺼짐');
      void lock(String id, DateTime? until) => h.container
          .read(mistLockProvider(id).notifier)
          .state = MistLock(lockedUntil: until);
      final until = DateTime.now().add(const Duration(minutes: 1));
      for (final id in ['a', 'c']) {
        lock(id, until);
      }
      await waitFor(tester, 300);
      expect(_glyph(tester, _icon('a', ScheduleDevice.mist)), FigmaIcons.mistOn);
      expect(_status(tester, ScheduleDevice.mist), '1/5 켜짐',
          reason: '끊긴 사육장은 세지 않는다');
      expect(_glyph(tester, _tile(ScheduleDevice.mist)), FigmaIcons.mistOn);
      expect(_status(tester, ScheduleDevice.fan), '전체 꺼짐');
      lock('a', null);
      await waitFor(tester, 300);
      expect(_status(tester, ScheduleDevice.mist), '전체 꺼짐');
    });

    scheduleTest('쓸 수 있는 매트가 없으면 비활성화와 준비 중 안내', (tester) async {
      final h = CardHome();
      for (final id in h.w.bulk.ids) {
        h.w.bulk.caps[id] = const {'hub': false};
      }
      await pumpCardHome(tester, h);
      expect(_status(tester, ScheduleDevice.cool), '비활성화');
      await _tap(tester, _tile(ScheduleDevice.cool));
      expect(find.byType(BulkControlSheet), findsNothing);
      expect(find.text(_toast), findsOneWidget);
    });

    scheduleTest('아직 모르면 꺼졌다고 하지 않는다', (tester) async {
      final h = CardHome()..w.bulk.link['c'] = ModuleLink.unknown;
      await pumpCardHome(tester, h);
      expect(_status(tester, ScheduleDevice.fan), '확인 중');
      h.w.bulk.setLink('c', ModuleLink.offline);
      await waitFor(tester, 300);
      expect(_status(tester, ScheduleDevice.fan), '전체 꺼짐');
    });

    scheduleTest('카드와 시트만 떠 있을 때 commands를 읽지 않는다', (tester) async {
      final h = _figma();
      await pumpCardHome(tester, h);
      await waitFor(tester, 5000);
      expect(h.commandReads, isEmpty);
      expect(h.container.exists(commandUpdatesProvider), isFalse);
      expect(h.container.exists(runningTimersProvider), isFalse);
      for (final d in ScheduleDevice.pickable) {
        expect(h.container.exists(bulkTargetsProvider(d)), isFalse);
      }
    });

    scheduleTest('앱을 켜면 접혀 있고, 누르면 펼쳐진다', (tester) async {
      final h = CardHome();
      await pumpCardHome(tester, h, bottom: 34, dockExpanded: null);
      expect(tester.getRect(_sheet).height, closeTo(79, .1));
      await _tap(tester, _toggle);
      await waitFor(tester, 600);
      expect(tester.getRect(_sheet).height, closeTo(247, .1));
    });

    scheduleTest('밀거나 눌러 접고, 화면을 다녀와도 그대로다', (tester) async {
      final semantics = tester.ensureSemantics();
      final h = CardHome();
      await pumpCardHome(tester, h, bottom: 34);
      expect(tester.getRect(_sheet).height, closeTo(247, .1));
      await tester.drag(find.text('일괄 제어'), const Offset(0, 120));
      await waitFor(tester, 600);
      expect(tester.getRect(_sheet).height, closeTo(79, .1));
      expect(find.bySemanticsLabel(RegExp('환기팬, 전체 꺼짐')), findsNothing);
      await _tap(tester, _all);
      expect(h.path, '/home/order');
      await tester.binding.handlePopRoute();
      await waitFor(tester, 600);
      expect(tester.getRect(_sheet).height, closeTo(79, .1));
      // 조금만 밀면 제자리로 돌아온다.
      await tester.timedDrag(find.text('일괄 제어'), const Offset(0, -40),
          const Duration(milliseconds: 800));
      await waitFor(tester, 600);
      expect(tester.getRect(_sheet).height, closeTo(79, .1));
      final node = tester.getSemantics(find.bySemanticsLabel('일괄 제어'));
      expect(node.flagsCollection.isExpanded, Tristate.isFalse);
      node.owner!.performAction(node.id, SemanticsAction.tap);
      await waitFor(tester, 600);
      expect(tester.getRect(_sheet).height, closeTo(247, .1));
      expect(
          tester
              .getSemantics(find.bySemanticsLabel('일괄 제어'))
              .flagsCollection
              .isExpanded,
          Tristate.isTrue);
      semantics.dispose();
    });

    scheduleTest('예약 설정은 일괄 예약 화면을 연다', (tester) async {
      final h = CardHome();
      await pumpCardHome(tester, h);
      await _tap(tester, find.byKey(BulkDockSheet.scheduleKey));
      expect(h.path, '/home/routines');
      expect(h.router.routerDelegate.currentConfiguration.last.matchedLocation,
          contains('/home/routines'));
      expect(find.text('일괄 예약'), findsWidgets);
    });

    scheduleTest('마지막 카드가 시트 위로 다 올라온다', (tester) async {
      await pumpCardHome(tester, CardHome());
      await tester.drag(_card('a'), const Offset(0, -3000));
      await waitFor(tester, 600);
      expect(tester.getRect(_card('e')).bottom,
          closeTo(tester.getRect(_sheet).top - 12, .5));
    });
  });

  for (final dark in [false, true]) {
    for (final scale in [1.0, 2.0]) {
      scheduleTest('320 폭 · 글자 $scale배 · 다크 $dark에서 넘치지 않는다', (tester) async {
        final h = _figma()
          ..env['b'] = CardHome.envOf(31.5, 100,
              freshness: EnvFreshness.offline, at: DateTime(2026, 12, 23, 9))
          ..w.bulk.state['a'] =
              reading(fan: _on, fan2: _on, led: _on, relay: _on);
        await pumpCardHome(tester, h,
            size: const Size(320, 700), scale: scale, dark: dark, bottom: 34);
        expect(tester.takeException(), isNull);
        await waitFor(tester, 3000);
        expect(tester.takeException(), isNull);
        final sheet = tester.getRect(_sheet);
        for (final d in ScheduleDevice.pickable) {
          final tile = tester.getRect(_tile(d));
          expect(sheet.contains(tile.topLeft), isTrue);
          for (final t in tester.widgetList<Text>(
              find.descendant(of: _tile(d), matching: find.byType(Text)))) {
            expect(t.overflow, isNot(TextOverflow.ellipsis));
          }
        }
        await _tap(tester, _toggle);
        await tester.drag(
            find.byType(HomeCardView).first, const Offset(0, -3000));
        await waitFor(tester, 600);
        expect(tester.takeException(), isNull);
        expect(tester.getRect(_card('d')).bottom,
            lessThan(tester.getRect(_sheet).top));
      });
    }
  }
}
