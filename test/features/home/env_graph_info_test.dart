import 'dart:convert';
import 'dart:io';

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vivanaut/features/home/presentation/widgets/env_graph_info.dart';

/// 온습도 그래프 안내 팝업의 문구와 굵은 부분 — Figma 2668:27865.
void main() {
  final ko = jsonDecode(File('assets/l10n/ko.json').readAsStringSync())
      as Map<String, dynamic>;

  test('문구와 굵은 부분이 Figma와 같다', () {
    expect(ko['env_graph_info_title'], '온습도 그래프 안내');
    expect(ko['env_graph_info_close'], '닫기');
    final span = boldMarkedSpan(ko['env_graph_info_body'] as String);
    expect(
        span.toPlainText(),
        '그래프의 점 하나는 30분 동안의 평균 온습도를 나타냅니다. '
        '따라서 특정 시점의 실제 온습도와 차이가 있을 수 있습니다\n\n'
        '기기 작동 시점의 정확한 온습도는 사육장 제어 기록에서 확인할 수 있습니다');
    expect([
      for (final c in span.children!.cast<TextSpan>())
        if (c.style?.fontWeight == FontWeight.w700) c.text,
    ], ['30분 동안의 평균 온습도', '사육장 제어 기록']);
  });

  test('표시가 없는 문장은 그대로 둔다', () {
    expect(boldMarkedSpan('env_graph_info_body').toPlainText(),
        'env_graph_info_body');
  });
}
