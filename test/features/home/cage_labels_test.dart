// 요일 문구가 실제로 '매일'·'평일'로 나오는지 보려고 ko.json을 읽는다.
// ignore_for_file: implementation_imports
import 'dart:convert';
import 'dart:io';
import 'dart:ui';

import 'package:easy_localization/src/localization.dart';
import 'package:easy_localization/src/translations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vivanaut/features/home/domain/cage_labels.dart';
import 'package:vivanaut/features/home/domain/schedule.dart';

void main() {
  setUpAll(() {
    final ko = jsonDecode(File('assets/l10n/ko.json').readAsStringSync())
        as Map<String, dynamic>;
    Localization.load(const Locale('ko'), translations: Translations(ko));
  });

  group('shortCageName', () {
    test('띄어쓰기는 세지 않고 6글자까지 보여 준다', () {
      expect(shortCageName('크랑이 사육장'), '크랑이 사육장');
      expect(shortCageName('레오파드 사육장'), '레오파드 사육 ···');
      expect(shortCageName('우리 집 큰 도마뱀'), '우리 집 큰 도마 ···');
    });

    test('6글자 이하는 그대로', () {
      expect(shortCageName('4번 사육장'), '4번 사육장');
      expect(shortCageName('거실'), '거실');
      expect(shortCageName(''), '');
    });

    test('자른 끝이 공백이면 떼고 말줄임을 붙인다', () {
      expect(shortCageName('레오파드집사 큰방'), '레오파드집사 ···');
      expect(shortCageName('레오파드집사 '), '레오파드집사');
    });

    test('이모지를 반으로 자르지 않는다', () {
      expect(shortCageName('게코🦎🦎🦎🦎🦎'), '게코🦎🦎🦎🦎 ···');
    });
  });

  test('targetNames는 줄인 이름을 쉼표로 잇는다', () {
    expect(
        targetNames(['크랑이 사육장', '레오파드 사육장', '거실']), '크랑이 사육장, 레오파드 사육 ···, 거실');
    expect(targetNames(const []), '');
  });

  group('repeatLabel', () {
    test('매일과 월~일은 매일', () {
      expect(repeatLabel(ScheduleKind.daily, const []), '매일');
      expect(repeatLabel(ScheduleKind.weekly, [1, 2, 3, 4, 5, 6, 7]), '매일');
    });

    test('월~금은 평일 — 순서가 섞여도 같다', () {
      expect(repeatLabel(ScheduleKind.weekly, [1, 2, 3, 4, 5]), '평일');
      expect(repeatLabel(ScheduleKind.weekly, [5, 3, 1, 2, 4]), '평일');
    });

    test('나머지는 요일을 월요일부터 띄어 쓴다', () {
      expect(repeatLabel(ScheduleKind.weekly, [2, 3, 4]), '화 수 목');
      expect(repeatLabel(ScheduleKind.weekly, [7, 6]), '토 일');
      expect(repeatLabel(ScheduleKind.weekly, [1, 2, 3, 4, 6]), '월 화 수 목 토');
    });
  });
}
