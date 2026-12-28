// 겹침 창의 본문 — 종류마다 무슨 말을 하고, 이름과 날짜를 어떻게 적는가.
import 'package:flutter_test/flutter_test.dart';
import 'package:vivanaut/features/home/domain/overlap_notice.dart';
import 'package:vivanaut/features/home/presentation/overlap_notice_text.dart';

import 'control/schedule_sheet_fixtures.dart' show loadKo;

const _names = {'a': '거실', 'b': '크랑이 사육장', 'c': '안방', 'd': '베란다'};
final _now = DateTime(2026, 12, 28, 19, 50);

/// [day]는 오늘에서 며칠 뒤인가.
DateTime _t(int hour, [int minute = 0, int day = 0]) =>
    DateTime(2026, 12, 28 + day, hour, minute);

OverlapNotice _n(OverlapKind kind,
        {String id = 'a', DateTime? at, DateTime? endsAt}) =>
    OverlapNotice(deviceId: id, kind: kind, at: at, endsAt: endsAt);

String _text(List<OverlapNotice> notices, {bool saving = false}) =>
    overlapNoticeText(notices, names: _names, now: _now, saving: saving);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadKo);

  group('종류별 문장', () {
    for (final (what, notice, text) in [
      (
        'unread',
        _n(OverlapKind.unread),
        "'거실'의 예약을 확인하지 못했습니다. 겹치는 예약이 있을 수 있습니다"
      ),
      (
        'takesOver',
        _n(OverlapKind.takesOver, at: _t(19, 45), endsAt: _t(20, 30)),
        "'거실'의 19:45 예약과 시간이 겹칩니다. 예약이 실행되면 20:30에 꺼집니다"
      ),
      (
        'takesOver 끄기 없음',
        _n(OverlapKind.takesOver, at: _t(19, 45)),
        "'거실'의 19:45 예약과 시간이 겹칩니다. 예약이 실행되면 정한 시간에 꺼지지 않습니다"
      ),
      (
        'endsBySchedule',
        _n(OverlapKind.endsBySchedule, endsAt: _t(8, 0, 1)),
        "'거실'의 예약에 따라 내일 08:00에 꺼집니다"
      ),
      (
        'inside',
        _n(OverlapKind.inside, at: _t(19)),
        "'거실'의 19:00 예약 시간 중입니다. 일괄 제어가 끝나면 꺼지고 다음 예약부터 실행됩니다"
      ),
      (
        'skipped',
        _n(OverlapKind.skipped, at: _t(20)),
        "'거실'의 20:00 예약과 시간이 겹칩니다. 이번 예약은 실행되지 않습니다"
      ),
      (
        'offSkipped',
        _n(OverlapKind.offSkipped, at: _t(20)),
        "'거실'의 20:00 끄기 예약과 시간이 겹칩니다. 이번 예약은 실행되지 않습니다"
      ),
      (
        'resumes',
        _n(OverlapKind.resumes, at: _t(20)),
        "'거실'의 20:00 예약과 시간이 겹칩니다. 일괄 제어가 끝나면 예약대로 이어집니다"
      ),
    ]) {
      test(what, () => expect(_text([notice]), text));
    }

    test('저장 창 — 이어짐과 건너뜀', () {
      expect(
          _text([_n(OverlapKind.resumes, at: _t(20), endsAt: _t(20, 50))],
              saving: true),
          "'거실'의 일괄 제어가 20:50까지 작동 중입니다. 일괄 제어가 끝나면 예약대로 이어집니다");
      expect(
          _text([_n(OverlapKind.skipped, at: _t(20), endsAt: _t(20, 50))],
              saving: true),
          "'거실'의 일괄 제어가 20:50까지 작동 중입니다. "
          '오늘 20:00 예약은 실행되지 않고 다음 예약부터 실행됩니다');
      expect(
          _text([
            _n(OverlapKind.skipped, at: _t(0, 30, 1), endsAt: _t(1, 50, 1))
          ], saving: true),
          "'거실'의 일괄 제어가 내일 01:50까지 작동 중입니다. "
          '내일 00:30 예약은 실행되지 않고 다음 예약부터 실행됩니다');
    });
  });

  group('이름', () {
    String line(List<String> ids) => _text([
          for (final id in ids) _n(OverlapKind.skipped, id: id, at: _t(20))
        ]).split(' 20:00').first;

    test('2곳까지 홈 순서로 쓰고 나머지는 센다', () {
      expect(line(['b']), "'크랑이 사육장'의");
      expect(line(['c', 'a']), "'거실', '안방'의");
      expect(line(['c', 'b', 'a']), "'거실', '크랑이 사육장' 외 1곳의");
      expect(line(['d', 'c', 'b', 'a']), "'거실', '크랑이 사육장' 외 2곳의");
    });

    test('종류·시작·끝이 모두 같은 곳만 묶는다', () {
      expect(
          _text([
            _n(OverlapKind.skipped, id: 'a', at: _t(20)),
            _n(OverlapKind.skipped, id: 'b', at: _t(20, 10)),
            _n(OverlapKind.skipped, id: 'c', at: _t(20)),
          ]).split('\n'),
          [
            startsWith("'거실', '안방'의 20:00 예약과"),
            startsWith("'크랑이 사육장'의 20:10 예약과"),
          ]);
      expect(
          _text([
            _n(OverlapKind.takesOver, at: _t(19, 45), endsAt: _t(21)),
            _n(OverlapKind.takesOver, id: 'b', at: _t(19, 45), endsAt: _t(22)),
          ]).split('\n'),
          hasLength(2));
    });

    test('초만 다른 끝 시각은 같은 시각이다', () {
      final end = _t(20, 50);
      expect(
          _text([
            _n(OverlapKind.resumes, at: _t(20), endsAt: end),
            _n(OverlapKind.resumes,
                id: 'c',
                at: _t(20),
                endsAt: end.add(const Duration(seconds: 3))),
          ], saving: true),
          startsWith("'거실', '안방'의 일괄 제어가 20:50까지"));
    });
  });

  test('줄은 종류 순서, 같은 종류는 시각순이다', () {
    final kinds = [...OverlapKind.values];
    final lines = _text([
      _n(OverlapKind.resumes, at: _t(20)),
      _n(OverlapKind.offSkipped, at: _t(20)),
      _n(OverlapKind.skipped, at: _t(21)),
      _n(OverlapKind.skipped, id: 'b', at: _t(20)),
      _n(OverlapKind.inside, at: _t(19)),
      _n(OverlapKind.endsBySchedule, endsAt: _t(23)),
      _n(OverlapKind.takesOver, at: _t(19, 45)),
      _n(OverlapKind.unread),
    ]).split('\n');
    expect(lines, hasLength(kinds.length + 1));
    expect(lines, [
      contains('확인하지 못했습니다'),
      contains('예약이 실행되면'),
      contains('예약에 따라'),
      contains('예약 시간 중입니다'),
      contains("'크랑이 사육장'의 20:00"),
      contains("'거실'의 21:00"),
      contains('끄기 예약과'),
      contains('이어집니다'),
    ]);
  });

  test('날짜 — 지난 시각과 오늘은 시각만, 모레부터는 날짜를 적는다', () {
    String ends(DateTime at) =>
        _text([_n(OverlapKind.endsBySchedule, endsAt: at)]);
    expect(ends(_t(23)), contains('따라 23:00에'));
    expect(ends(_t(0, 0, 1)), contains('따라 내일 00:00에'));
    expect(ends(_t(8, 0, 5)), contains('따라 1월 2일 08:00에'));
    expect(
        _text([
          _n(OverlapKind.skipped, at: _t(23, 55, -1), endsAt: _t(20, 50))
        ], saving: true),
        contains('작동 중입니다. 23:55 예약은'),
        reason: '어제를 오늘이라고 하지 않는다');
    expect(_text([_n(OverlapKind.inside, at: _t(20, 0, -1))]),
        contains("'거실'의 20:00 예약 시간 중"));
  });
}
