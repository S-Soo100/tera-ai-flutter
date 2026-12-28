import 'dart:convert';
import 'dart:io';

import 'package:easy_localization/easy_localization.dart';
// ignore: implementation_imports
import 'package:easy_localization/src/localization.dart';
// ignore: implementation_imports
import 'package:easy_localization/src/translations.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vivanaut/features/home/presentation/widgets/env_day_chart.dart';
import 'package:vivanaut/shared/domain/actuator_marker.dart';
import 'package:vivanaut/shared/domain/control_log.dart';
import 'package:vivanaut/shared/domain/env_chart_data.dart';

/// 그래프 위 물방울을 누르면 분무 **직전** 실제 습도가 나온다
/// (2026-12-27 제보 — 40%가 넘는데 자동 분무된 것처럼 보임).
void main() {
  setUpAll(() {
    final ko = jsonDecode(File('assets/l10n/ko.json').readAsStringSync())
        as Map<String, dynamic>;
    EasyLocalization.logger.enableBuildModes = [];
    Localization.load(const Locale('ko'), translations: Translations(ko));
  });

  Future<void> pump(WidgetTester tester, ControlLogEntry entry) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        // 실제 화면처럼 폭을 정하고 손가락 짚기를 켠다 — 그래프가 탭을
        // 가로채면 말풍선이 뜨지 않는다.
        body: SizedBox(
          width: 393,
          child: EnvDayChart(
            data: EnvChartData.from(const [],
                from: DateTime(2026, 12, 27), to: DateTime(2026, 12, 28)),
            log: [entry],
            onScrubChanged: (_) {},
          ),
        ),
      ),
    ));
    await tester.pump();
  }

  final at = DateTime(2026, 12, 27, 2, 16, 33);

  testWidgets('분무를 누르면 직전 실제 습도가 뜬다', (tester) async {
    await pump(
        tester,
        ControlLogEntry(
          kind: MarkerKind.mist,
          state: ControlLogState.ran,
          at: at,
          humidity: 39.6,
          measuredHumidity: 39.6,
        ));
    await tester.tap(find.byType(Tooltip));
    await tester.pumpAndSettle();
    expect(find.text('오전 2:16 분무 · 직전 습도 39.6%'), findsOneWidget);
  });

  testWidgets('30분 평균뿐인 분무는 직전 습도라고 쓰지 않는다', (tester) async {
    await pump(
        tester,
        ControlLogEntry(
          kind: MarkerKind.mist,
          state: ControlLogState.ran,
          at: at,
          humidity: 46.5,
        ));
    expect(tester.widget<Tooltip>(find.byType(Tooltip)).message, '오전 2:16 분무');
  });

  testWidgets('분무가 아닌 기기는 문구가 그대로다', (tester) async {
    await pump(
        tester,
        ControlLogEntry(
          kind: MarkerKind.fan,
          state: ControlLogState.on,
          at: at,
          humidity: 39.6,
          measuredHumidity: 39.6,
        ));
    expect(tester.widget<Tooltip>(find.byType(Tooltip)).message, '오전 2:16 환기팬');
  });
}
