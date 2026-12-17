// 둘러보기(데모) 사육장 fixture — 계획서 Task 2 Step 2.
//
// 기준 기록: assets/demo/cage_week.json (KST 2026-10-03~10-09, 기준일 10-09).
// 테스트 환경 시간대가 KST가 아닐 수 있어, 기대 시각은 모두 **로컬** 벽시계
// 기준으로 만든다(rebasedTo는 KST 기준일 자정을 기기 로컬 자정에 맞춘다).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vivanaut/features/demo/domain/demo_fixture.dart';
import 'package:vivanaut/features/demo/domain/demo_media.dart';
import 'package:vivanaut/features/my_cage/domain/telemetry_bucket.dart';
import 'package:vivanaut/shared/domain/actuator_marker.dart';
import 'package:vivanaut/shared/domain/week_range.dart';

/// 10-09 KST 15:00 칸의 SQL 결과값(tools/demo/export_demo_cage.sql, Step 1).
const _t1500 = 25.80744500846;
const _h1500 = 50.7543147208122;
const _tCount1500 = 591;

/// 원본(옮기기 전) 칸의 시각 — KST 벽시계를 UTC 순간으로.
DateTime _kst(int month, int day, int hour, int minute) =>
    DateTime.utc(2026, month, day, hour, minute)
        .subtract(const Duration(hours: 9));

TelemetryBucket _bucketAt(DemoCageFixture fixture, DateTime at) =>
    fixture.buckets.singleWhere((b) => b.bucket.isAtSameMomentAs(at));

void main() {
  late DemoCageFixture fixture;

  setUpAll(() {
    fixture = DemoCageFixture.parse(
        File(DemoCageFixture.assetPath).readAsStringSync());
  });

  test('parse keeps values', () {
    expect(fixture.baseDay.isAtSameMomentAs(_kst(10, 9, 0, 0)), isTrue);
    expect(fixture.buckets, hasLength(336));
    expect(fixture.commandRows, hasLength(21));

    final b = _bucketAt(fixture, _kst(10, 9, 15, 0));
    expect(b.tAvg, _t1500);
    expect(b.hAvg, _h1500);
    expect(b.tValidCount, _tCount1500);
    expect(b.hValidCount, isNotNull);
    // id류 칸은 번들에 없다.
    for (final row in fixture.commandRows) {
      expect(row.keys, isNot(contains('device_id')));
    }
  });

  test('rebase moves date only', () {
    final now = DateTime(2026, 12, 17, 15, 10);
    final rebased = fixture.rebasedTo(now);
    final current = rebased.currentBucket(now)!;

    expect(current.bucket.isAtSameMomentAs(DateTime(2026, 12, 17, 15)), isTrue);
    expect(current.tAvg, _t1500);
    expect(current.hAvg, _h1500);
    expect(current.tValidCount, _tCount1500);
    expect(rebased.baseDay.isAtSameMomentAs(DateTime(2026, 12, 17)), isTrue);
    expect(rebased.buckets, hasLength(fixture.buckets.length));
  });

  test('rebase_at_23_59_uses_last_bucket', () {
    final now = DateTime(2026, 12, 17, 23, 59);
    final current = fixture.rebasedTo(now).currentBucket(now)!;
    final original = _bucketAt(fixture, _kst(10, 9, 23, 30));

    expect(
        current.bucket.isAtSameMomentAs(DateTime(2026, 12, 17, 23, 30)), isTrue);
    expect(current.tAvg, original.tAvg);
    expect(current.hAvg, original.hAvg);
  });

  test('at_00_10', () {
    final now = DateTime(2026, 12, 17, 0, 10);
    final current = fixture.rebasedTo(now).currentBucket(now)!;
    final original = _bucketAt(fixture, _kst(10, 9, 0, 0));

    expect(current.bucket.isAtSameMomentAs(DateTime(2026, 12, 17)), isTrue);
    expect(current.tAvg, original.tAvg);
    expect(current.hAvg, original.hAvg);
  });

  test('at_07_40_skips_empty_0730', () {
    final now = DateTime(2026, 12, 17, 7, 40);
    final rebased = fixture.rebasedTo(now);
    final empty = rebased.buckets.singleWhere(
        (b) => b.bucket.isAtSameMomentAs(DateTime(2026, 12, 17, 7, 30)));
    expect(empty.tAvg, isNull); // 전제: 07:30은 빈 칸이다.

    final current = rebased.currentBucket(now)!;
    expect(
        current.bucket.isAtSameMomentAs(DateTime(2026, 12, 17, 7)), isTrue);
    expect(current.tAvg, _bucketAt(fixture, _kst(10, 9, 7, 0)).tAvg);
  });

  test('today is cut at now', () {
    final now = DateTime(2026, 12, 17, 15, 10);
    final today = fixture.rebasedTo(now).bucketsOn(DateTime(2026, 12, 17), now);

    expect(today, hasLength(31));
    expect(today.first.bucket.isAtSameMomentAs(DateTime(2026, 12, 17)), isTrue);
    expect(
        today.last.bucket.isAtSameMomentAs(DateTime(2026, 12, 17, 15)), isTrue);
  });

  test('zero sentinel day stays empty', () {
    final now = DateTime(2026, 12, 17); // 목요일
    final rebased = fixture.rebasedTo(now);
    final saturday = DateTime(2026, 12, 12); // 10-04가 옮겨 온 날
    final ranges =
        weekTempRanges(rebased.buckets, WeekRange.containing(saturday));

    final sat = ranges.singleWhere((r) => r.day == saturday);
    expect(sat.min, isNull);
    expect(sat.max, isNull);
    // 공허한 통과가 아니다 — 하루 전(10-03 → 12-11)은 값이 있다.
    final fri = ranges.singleWhere((r) => r.day == DateTime(2026, 12, 11));
    expect(fri.min, isNotNull);
    expect(fri.max, isNotNull);
  });

  test('log keeps only acked ok', () {
    final now = DateTime(2026, 12, 17, 15, 10);
    final rebased = fixture.rebasedTo(now);

    // 10-03 → 12-11: 12:09:12(result=expired)는 빠진다. 섞였다면 12:09:06
    // 분무에 이어 붙어 3초가 6초가 된다.
    final day1003 = rebased.logOn(DateTime(2026, 12, 11), now);
    expect(day1003.map((e) => (e.at.hour, e.at.minute, e.at.second)),
        [(9, 15, 52), (12, 9, 6)]);
    expect(day1003.last.sprayMs, 3000);

    // 10-08 → 12-16: 08:36 수동 9초 + 이어짐 4초는 한 항목, 그리고 20:15.
    final day1008 = rebased.logOn(DateTime(2026, 12, 16), now);
    expect(day1008, hasLength(2));
    expect(day1008.every((e) => e.kind == MarkerKind.mist), isTrue);
    expect(day1008.map((e) => (e.at.hour, e.at.minute)), [(8, 36), (20, 15)]);
    expect(day1008.first.sprayMs, 9000);

    // 오늘(10-09)은 명령이 없다.
    expect(rebased.logOn(DateTime(2026, 12, 17), now), isEmpty);
  });

  test('media empty is safe', () {
    expect(DemoMedia.firstThumbOf(const []), isNull);
    expect(DemoMedia.firstThumb,
        DemoMedia.clips.isEmpty ? null : DemoMedia.clips.first.thumb);
  });

  test('media paths exist in bundle', () {
    final paths = [
      if (DemoMedia.liveLoop != null) DemoMedia.liveLoop!,
      for (final clip in DemoMedia.clips) ...[clip.video, clip.thumb],
      if (DemoMedia.petPhoto != null) DemoMedia.petPhoto!,
      ...DemoMedia.postPhotos,
    ];
    for (final path in paths) {
      expect(path, startsWith('assets/demo/'));
      expect(File(path).existsSync(), isTrue, reason: path);
    }
  });
}
