import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../../../../core/theme/glass_palette.dart';
import '../../../../shared/domain/env_extremes.dart';
import '../../../../shared/domain/num_format.dart';
import '../../../../shared/widgets/figma_icon.dart';

/// 둘러보기 온습도 요약 카드 — 실제 홈 `EnvSummaryCard`(Figma A.4 ③, 369×69,
/// surfaceTint r12) 모양 복제. 실제 카드는 실시간 provider를 읽어 데모에서
/// 쓸 수 없다.
///
/// 값은 호출부가 데모 기록에서 넘긴다. null·0 이하는 `--`다 — 값을 지어내지
/// 않는다. 숫자 형식은 실제 카드와 같은 [formatCompact].
class DemoEnvSummaryCard extends StatelessWidget {
  const DemoEnvSummaryCard({
    super.key,
    required this.temperature,
    required this.humidity,
    required this.extremes,
    this.onTap,
  });

  /// 현재 온도(℃)·습도(%) — 기록의 지금 칸 평균.
  final double? temperature;
  final double? humidity;

  /// 오늘(자정~지금) 최고·최저.
  final EnvExtremes? extremes;
  final VoidCallback? onTap;

  static const cardKey = Key('demo_env_summary_card');

  static bool _valid(double? v) => v != null && v.isFinite && v > 0;

  static String _fmt(double? v) => _valid(v) ? formatCompact(v!) : '--';

  @override
  Widget build(BuildContext context) {
    final glass = context.glass;
    final ex = extremes;
    final t = temperature;
    final h = humidity;
    return Material(
      key: cardKey,
      color: glass.surfaceTint,
      borderRadius: BorderRadius.circular(12),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          child: Row(
            children: [
              Expanded(
                child: _EnvColumn(
                  value: _valid(t)
                      ? 'home_live_temp_value'.tr(args: [formatCompact(t!)])
                      : '--',
                  minMax: 'home_env_minmax_temp'
                      .tr(args: [_fmt(ex?.tempMax), _fmt(ex?.tempMin)]),
                ),
              ),
              Expanded(
                child: _EnvColumn(
                  value: _valid(h)
                      ? 'home_live_humid_value'.tr(args: [formatCompact(h!)])
                      : '--',
                  minMax: 'home_env_minmax_humid'
                      .tr(args: [_fmt(ex?.humidMax), _fmt(ex?.humidMin)]),
                ),
              ),
              FigmaIcon.tinted(FigmaIcons.arrowNext,
                  color: glass.textSecondary, size: 18),
            ],
          ),
        ),
      ),
    );
  }
}

/// 실제 카드의 `_EnvColumn`과 같은 글자 규격(20 SemiBold / 14 Medium).
class _EnvColumn extends StatelessWidget {
  const _EnvColumn({required this.value, required this.minMax});

  final String value;
  final String minMax;

  @override
  Widget build(BuildContext context) {
    final glass = context.glass;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          value,
          style: TextStyle(
            fontFamily: 'Pretendard',
            fontSize: 20,
            height: 1.193359375,
            fontWeight: FontWeight.w600,
            letterSpacing: 20 * -0.02,
            color: glass.textPrimary,
          ),
        ),
        const SizedBox(height: 4),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            minMax,
            maxLines: 1,
            softWrap: false,
            style: TextStyle(
              fontFamily: 'Pretendard',
              fontSize: 14,
              height: 1.193359375,
              fontWeight: FontWeight.w500,
              letterSpacing: 14 * -0.02,
              color: glass.textTertiary,
            ),
          ),
        ),
      ],
    );
  }
}
