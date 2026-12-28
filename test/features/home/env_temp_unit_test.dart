import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 주간 큰 온도는 일간·홈과 같은 ℃ (Figma 1610:7454).
void main() {
  test('주간 온도 단위가 일간과 같다', () {
    final ko = jsonDecode(File('assets/l10n/ko.json').readAsStringSync())
        as Map<String, dynamic>;
    expect(ko['env_detail_temp_value'], '{}℃');
    expect(ko['env_detail_temp_value'], ko['home_live_temp_value']);
  });
}
