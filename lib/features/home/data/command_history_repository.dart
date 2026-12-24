import 'dart:async';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../shared/domain/actuator_marker.dart';
import '../../../shared/domain/control_log.dart';

typedef CommandHistoryRow = Map<String, Object?>;

class CommandHistoryWindow {
  const CommandHistoryWindow({required this.rows, required this.preceding});
  final List<CommandHistoryRow> rows;

  /// At most one successful command per actuator, including OFF and unknown
  /// direction commands. These supply context and are never displayed as today.
  final List<CommandHistoryRow> preceding;
}

/// Reads commands by their existing TEXT status/result contract, not an assumed
/// JSON result. Every request is bounded and errors propagate to AsyncError.
class CommandHistoryRepository {
  const CommandHistoryRepository(this.client);
  final SupabaseClient client;
  static const pageSize = 500;

  /// 예약이 낸 명령(`source='schedule'`)과 일괄 제어 때문에 서버가 건너뛴 예약
  /// 기록 — 최근 [since]부터, 최신순 최대 200건.
  ///
  /// 건너뛴 기록은 스마트 조건과 같은 `source='guard'`라 `result`로 가린다.
  Future<List<CommandHistoryRow>> recentScheduleRuns(String deviceId,
      {required DateTime since}) async {
    final rows = await client
        .from('commands')
        .select('source_id,status,result,issued_at')
        .eq('device_id', deviceId)
        .or('source.eq.schedule,'
            'and(source.eq.guard,result.eq.bulk_skipped)')
        .gte('issued_at', since.toUtc().toIso8601String())
        .order('issued_at', ascending: false)
        .limit(200);
    return [for (final r in rows) Map<String, Object?>.from(r)];
  }

  Future<List<CommandHistoryRow>> readPeriod(
    String deviceId, {
    required DateTime from,
    required DateTime to,
  }) async {
    if (!from.isBefore(to)) return const [];
    final rows = <CommandHistoryRow>[];
    ({DateTime at, String id})? cursor;
    while (true) {
      // 컬럼을 고르지 않는다 — 자동 명령 원인(`reason`) 컬럼은 서버
      // 마이그레이션 뒤에만 있다. 이름을 박으면 그 전 서버에서 400이 난다
      // (`fetchLinkStatus`와 같은 이유). 파서는 키가 있을 때만 읽는다.
      var query = client
          .from('commands')
          .select()
          .eq('device_id', deviceId)
          .eq('status', 'acked')
          .eq('result', 'ok')
          .inFilter('action', controlLogActions())
          .gte('issued_at', from.toUtc().toIso8601String())
          .lt('issued_at', to.toUtc().toIso8601String());
      if (cursor != null) {
        final time = cursor.at.toUtc().toIso8601String();
        query = query.or(
            'issued_at.gt.$time,and(issued_at.eq.$time,id.gt.${cursor.id})');
      }
      final page = await query
          .order('issued_at', ascending: true)
          .order('id', ascending: true)
          .limit(pageSize);
      // Do not treat a short page as EOF: PostgREST may have a smaller cap.
      if (page.isEmpty) return rows;
      for (final raw in page) {
        final row = Map<String, Object?>.from(raw);
        final next = _cursor(row);
        if (next.at.isBefore(from) ||
            !next.at.isBefore(to) ||
            (cursor != null && _compare(next, cursor) <= 0)) {
          throw const FormatException('Command history cursor did not advance');
        }
        rows.add(row);
        cursor = next;
      }
    }
  }

  Future<CommandHistoryWindow> readWithContext(
    String deviceId, {
    required DateTime from,
    required DateTime to,
  }) async {
    final (rows, preceding) = await (
      readPeriod(deviceId, from: from, to: to),
      readPreceding(deviceId, before: from),
    ).wait;
    return CommandHistoryWindow(rows: rows, preceding: preceding);
  }

  Future<List<CommandHistoryRow>> readPreceding(
    String deviceId, {
    required DateTime before,
  }) async {
    final pages = await Future.wait([
      for (final kind in MarkerKind.values)
        client
            .from('commands')
            .select() // 전체 컬럼 — readPeriod와 같은 이유(reason 유무).
            .eq('device_id', deviceId)
            .eq('status', 'acked')
            .eq('result', 'ok')
            .inFilter('action', controlLogActions(kind))
            .lt('issued_at', before.toUtc().toIso8601String())
            .order('issued_at', ascending: false)
            .order('id', ascending: false)
            .limit(1),
    ]);
    final preceding = <CommandHistoryRow>[];
    for (final page in pages) {
      if (page.isEmpty) continue;
      final row = Map<String, Object?>.from(page.single);
      if (!_cursor(row).at.isBefore(before)) {
        throw const FormatException(
            'Command history context is outside its range');
      }
      preceding.add(row);
    }
    return preceding;
  }

  static ({DateTime at, String id}) _cursor(CommandHistoryRow row) {
    final id = row['id'];
    final stamp = row['issued_at'];
    final at = stamp is String ? DateTime.tryParse(stamp) : null;
    // UUIDs are the deployed ID type. This also prevents values from injecting
    // PostgREST operators into a composite cursor.
    if (id is! String ||
        !RegExp(r'^[a-zA-Z0-9_-]+$').hasMatch(id) ||
        at == null) {
      throw const FormatException('Malformed command history row');
    }
    return (at: at, id: id);
  }

  static int _compare(
      ({DateTime at, String id}) a, ({DateTime at, String id}) b) {
    final time = a.at.compareTo(b.at);
    return time != 0 ? time : a.id.compareTo(b.id);
  }
}
