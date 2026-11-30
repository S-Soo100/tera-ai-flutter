import 'package:flutter_test/flutter_test.dart';
import 'package:vivanaut/features/home/domain/fan_timer_duration.dart';
import 'package:vivanaut/features/home/domain/schedule_device.dart';
import 'package:vivanaut/features/my_cage/domain/device.dart';
import 'package:vivanaut/shared/domain/fan_timer_notification_plan.dart';

/// 최종 사양 2026-11-30 — 히터(fan2) 선택지.
void main() {
  group('Device.fan2TimerMaxMs', () {
    Device dev(Object? v) => Device.fromJson({
          'id': 'd1',
          'capabilities': {'hub': true, 'fan2_timer_max_ms': v},
        });

    test('int > 0만 인정한다', () {
      expect(dev(43200000).fan2TimerMaxMs, 43200000);
      expect(dev(28800000).fan2TimerMaxMs, 28800000);
    });

    test('없음·문자열·실수·0·음수 → null(옛 허브)', () {
      expect(Device.fromJson({'id': 'd1'}).fan2TimerMaxMs, isNull);
      expect(dev(null).fan2TimerMaxMs, isNull);
      expect(dev('43200000').fan2TimerMaxMs, isNull);
      expect(dev(43200000.0).fan2TimerMaxMs, isNull);
      expect(dev(0).fan2TimerMaxMs, isNull);
      expect(dev(-1).fan2TimerMaxMs, isNull);
    });
  });

  group('FanTimerDuration.heaterChoices', () {
    test('새 허브 12시간 상한 → 6·8·12시간', () {
      expect(FanTimerDuration.heaterChoices(43200000), [
        FanTimerDuration.h6,
        FanTimerDuration.h8,
        FanTimerDuration.h12,
      ]);
    });

    test('상한 8시간 → 6·8시간만', () {
      expect(FanTimerDuration.heaterChoices(28800000),
          [FanTimerDuration.h6, FanTimerDuration.h8]);
    });

    test('상한이 6시간 미만이면 계속만 남기지 않고 상한 이하 1·2시간', () {
      expect(FanTimerDuration.heaterChoices(7200000),
          [FanTimerDuration.h1, FanTimerDuration.h2]);
      expect(FanTimerDuration.heaterChoices(3600000), [FanTimerDuration.h1]);
    });

    test('상한이 1시간 미만(비정상 보고)이면 빈 목록 대신 1·2시간', () {
      expect(FanTimerDuration.heaterChoices(1800000),
          [FanTimerDuration.h1, FanTimerDuration.h2]);
      expect(FanTimerDuration.heaterChoices(1),
          [FanTimerDuration.h1, FanTimerDuration.h2]);
    });

    test('옛 허브(null) → 1·2시간', () {
      expect(FanTimerDuration.heaterChoices(null),
          [FanTimerDuration.h1, FanTimerDuration.h2]);
    });

    test('새 시간 값의 payload·라벨', () {
      expect(FanTimerDuration.h6.payload, {'duration_ms': 21600000});
      expect(FanTimerDuration.h8.payload, {'duration_ms': 28800000});
      expect(FanTimerDuration.h12.payload, {'duration_ms': 43200000});
      expect(FanTimerDuration.h6.labelKey, 'home_timer_6h');
      expect(FanTimerDuration.h8.labelKey, 'home_timer_8h');
      expect(FanTimerDuration.h12.labelKey, 'home_timer_12h');
    });

    test('환기팬 선택지는 그대로 10분·30분·1시간·2시간', () {
      expect(FanTimerDuration.ventilationChoices, [
        FanTimerDuration.m10,
        FanTimerDuration.m30,
        FanTimerDuration.h1,
        FanTimerDuration.h2,
      ]);
    });
  });

  group('ScheduleDevice.coolDurationsFor', () {
    test('옛 허브 60/120, 새 허브 상한 이하 360/480/720', () {
      expect(ScheduleDevice.coolDurationsFor(null), [60, 120]);
      expect(ScheduleDevice.coolDurationsFor(43200000), [360, 480, 720]);
      expect(ScheduleDevice.coolDurationsFor(28800000), [360, 480]);
    });
  });

  group('fanDoneDurationText', () {
    test('60분 이상은 시간, 미만은 분', () {
      expect(fanDoneDurationText(360).key, 'notif_duration_hours');
      expect(fanDoneDurationText(360).args, ['6']);
      expect(fanDoneDurationText(60).args, ['1']);
      expect(fanDoneDurationText(30).key, 'notif_duration_minutes');
      expect(fanDoneDurationText(30).args, ['30']);
    });

    test('나누어떨어지지 않는 시간은 시간+분', () {
      expect(fanDoneDurationText(90).key, 'notif_duration_hours_minutes');
      expect(fanDoneDurationText(90).args, ['1', '30']);
    });
  });
}
