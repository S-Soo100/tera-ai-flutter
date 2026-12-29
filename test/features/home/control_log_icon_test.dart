import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vivanaut/core/theme/app_theme.dart';
import 'package:vivanaut/core/theme/glass_palette.dart';
import 'package:vivanaut/features/home/presentation/widgets/control_log_list.dart';
import 'package:vivanaut/shared/domain/actuator_marker.dart';
import 'package:vivanaut/shared/domain/control_log.dart';
import 'package:vivanaut/shared/widgets/figma_icon.dart';

/// 온열 매트(fan2)는 홈 타일과 같은 불꽃 그림을 쓴다 — 기록 36·그래프 28.
void main() {
  for (final (state, asset) in [
    (ControlLogState.on, FigmaIcons.heatOn),
    (ControlLogState.off, FigmaIcons.heatOff),
  ]) {
    for (final size in [36.0, 28.0]) {
      testWidgets('온열 매트 $state $size', (tester) async {
        await tester.pumpWidget(MaterialApp(
          theme: AppTheme.light,
          home: Center(
            child: Builder(
                builder: (c) => controlEntryIcon(
                    ControlLogEntry(
                        kind: MarkerKind.cooling,
                        state: state,
                        at: DateTime(2026, 12, 28)),
                    c.glass,
                    size)),
          ),
        ));
        final icon = tester.widget<FigmaIcon>(find.byType(FigmaIcon));
        expect(icon.name, asset);
        expect(tester.getSize(find.byType(FigmaIcon)), Size(size, size));
      });
    }
  }
}
