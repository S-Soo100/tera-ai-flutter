// 둘러보기(데모) 사육장 fixture — 계획서 Task 2 Step 2.
//
// 기준 기록: assets/demo/cage_month.json — 합성 30일(KST 2026-11-01~11-30,
// 기준일 11-30, 생성기 tools/demo/generate_demo_cage.py). 계획서 Task 5b.
// 테스트 환경 시간대가 KST가 아닐 수 있어, 기대 시각은 모두 **로컬** 벽시계
// 기준으로 만든다(rebasedTo는 KST 기준일 자정을 기기 로컬 자정에 맞춘다).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:vivanaut/features/demo/domain/demo_fixture.dart';
import 'package:vivanaut/features/demo/domain/demo_media.dart';
import 'package:vivanaut/features/home/domain/mist_duration.dart';
import 'package:vivanaut/features/my_cage/domain/telemetry_bucket.dart';
import 'package:vivanaut/shared/domain/actuator_marker.dart';

/// 기준일(KST 11-30) 15:00 칸의 번들 값(계획서 Task 5b "Must know").
const _t1500 = 26.035;
const _h1500 = 58.601;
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
    expect(fixture.baseDay.isAtSameMomentAs(_kst(11, 30, 0, 0)), isTrue);
    expect(fixture.buckets, hasLength(1440));
    expect(fixture.commandRows, hasLength(67));

    final b = _bucketAt(fixture, _kst(11, 30, 15, 0));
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
    final original = _bucketAt(fixture, _kst(11, 30, 23, 30));

    expect(current.bucket.isAtSameMomentAs(DateTime(2026, 12, 17, 23, 30)),
        isTrue);
    expect(original.tAvg, 23.458);
    expect(original.hAvg, 69.101);
    expect(current.tAvg, original.tAvg);
    expect(current.hAvg, original.hAvg);
  });

  test('at_00_10', () {
    final now = DateTime(2026, 12, 17, 0, 10);
    final current = fixture.rebasedTo(now).currentBucket(now)!;
    final original = _bucketAt(fixture, _kst(11, 30, 0, 0));

    expect(current.bucket.isAtSameMomentAs(DateTime(2026, 12, 17)), isTrue);
    expect(original.tAvg, 23.452);
    expect(original.hAvg, 68.895);
    expect(current.tAvg, original.tAvg);
    expect(current.hAvg, original.hAvg);
  });

  test('at_07_40_uses_0730', () {
    // 합성 기록엔 빈 칸이 없다 — 07:40이면 07:30 칸.
    final now = DateTime(2026, 12, 17, 7, 40);
    final current = fixture.rebasedTo(now).currentBucket(now)!;
    final original = _bucketAt(fixture, _kst(11, 30, 7, 30));

    expect(
        current.bucket.isAtSameMomentAs(DateTime(2026, 12, 17, 7, 30)), isTrue);
    expect(current.tAvg, original.tAvg);
    expect(current.hAvg, original.hAvg);
  });

  test('today is cut at now', () {
    final now = DateTime(2026, 12, 17, 15, 10);
    final today = fixture.rebasedTo(now).bucketsOn(DateTime(2026, 12, 17), now);

    expect(today, hasLength(31));
    expect(today.first.bucket.isAtSameMomentAs(DateTime(2026, 12, 17)), isTrue);
    expect(
        today.last.bucket.isAtSameMomentAs(DateTime(2026, 12, 17, 15)), isTrue);
  });

  test('no empty bucket in fixture', () {
    // 합성 30일은 빈 칸 0 — 1440칸 모두 온도·습도 평균이 유효하다.
    bool valid(double? v) => v != null && v.isFinite && v > 0;
    expect(fixture.buckets, hasLength(30 * 48));
    for (final b in fixture.buckets) {
      expect(valid(b.tAvg), isTrue, reason: '${b.bucket} temp');
      expect(valid(b.hAvg), isTrue, reason: '${b.bucket} humid');
    }
  });

  test('log shows one entry per mist', () {
    final now = DateTime(2026, 12, 17, 15, 10);
    final rebased = fixture.rebasedTo(now);

    // 기준일 전날(11-29 → 12-16): 08:17:54 3초, 20:22:32 9초(명령 한 번씩).
    final yesterday = rebased.logOn(DateTime(2026, 12, 16), now);
    expect(yesterday.every((e) => e.kind == MarkerKind.mist), isTrue);
    expect(yesterday.map((e) => (e.at.hour, e.at.minute, e.at.second)),
        [(8, 17, 54), (20, 22, 32)]);
    expect(yesterday.map((e) => e.sprayMs), [3000, 9000]);

    // 기준일(11-30 → 12-17) 15:10: 08:31:22 한 항목만(20:19는 아직 오지 않았다).
    final today = rebased.logOn(DateTime(2026, 12, 17), now);
    expect(
        today.map((e) => (e.at.hour, e.at.minute, e.at.second)), [(8, 31, 22)]);
    expect(today.single.kind, MarkerKind.mist);
    expect(today.single.sprayMs, 3000);
  });

  test('mist lengths are ones the app offers', () {
    // 앱에서 고를 수 없는 "분무 6초 작동"이 보였다(3초 × 2를 묶은 것, 2026-12-21).
    final now = DateTime(2026, 12, 17, 23, 59);
    final rebased = fixture.rebasedTo(now);
    final offered = {for (final d in MistDuration.values) d.milliseconds};
    final seen = <int?>{};
    for (var d = 0; d < 30; d++) {
      for (final e in rebased.logOn(DateTime(2026, 12, 17 - d), now)) {
        if (e.kind == MarkerKind.mist) seen.add(e.sprayMs);
      }
    }
    expect(seen, isNotEmpty);
    expect(offered, containsAll(seen));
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

    // 순번 표 무결성(계획서 2026-12-17-demo-clips 선택지 1 표).
    const clips = DemoMedia.clips;
    expect(clips, hasLength(9));
    // 하이라이트·북마크는 영상 경로로 가리킨다 — 모든 경로가 목록에 있다.
    for (final v in [
      ...DemoMedia.highlightVideos,
      ...DemoMedia.bookmarkVideos
    ]) {
      expect(clips.any((c) => c.video == v), isTrue, reason: v);
    }
    for (final (name, indexes) in [
      ('highlightIndexes', DemoMedia.highlightIndexes),
      ('bookmarkIndexes', DemoMedia.bookmarkIndexes),
    ]) {
      for (final i in indexes) {
        expect(i, inInclusiveRange(0, clips.length - 1), reason: '$name $i');
      }
      expect(indexes.toSet(), hasLength(indexes.length),
          reason: '$name 안에 중복이 없다');
    }

    // 촬영 시각은 시간대 없는 벽시계 문자열이고, 목록은 촬영 최신순이다.
    for (final clip in clips) {
      expect(DateTime.tryParse(clip.shotAt), isNotNull, reason: clip.shotAt);
    }
    for (var i = 1; i < clips.length; i++) {
      expect(
        DemoMedia.shotTimeOf(clips[i - 1])!
            .isAfter(DemoMedia.shotTimeOf(clips[i])!),
        isTrue,
        reason: '${clips[i - 1].shotAt} > ${clips[i].shotAt}',
      );
    }

    // 하이라이트는 실제 정책처럼 밤(20:00~08:00) 영상만.
    for (final i in DemoMedia.highlightIndexes) {
      final hour = DemoMedia.shotTimeOf(clips[i])!.hour;
      expect(hour >= 20 || hour < 8, isTrue, reason: clips[i].shotAt);
    }
  });
}
