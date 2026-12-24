import 'dart:convert';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/theme/glass_palette.dart';
import '../../../shared/domain/env_extremes.dart';
import '../../../shared/widgets/figma_icon.dart';
import '../../../shared/widgets/glass_dock.dart';
import '../../../shared/widgets/glass_tab_shell.dart';
import '../../../shared/widgets/skeleton_loading.dart';
import '../domain/demo_fixture.dart';
import 'demo_env_detail_screen.dart';
import 'demo_notice.dart';
import 'demo_shell.dart';
import 'demo_state.dart' show demoClockProvider;
import 'widgets/demo_control_grid.dart';
import 'widgets/demo_env_summary_card.dart';
import 'widgets/demo_live_loop.dart';

// [demoClockProvider]는 demo_state.dart에 산다(순환 import 정리) — 기존
// import처는 이 파일에서 그대로 받는다.
export 'demo_state.dart' show demoClockProvider;

/// 번들 데모 사육장 기록(날짜를 옮기기 전 원본).
///
/// `rootBundle.loadString`은 50KB가 넘으면 isolate(`compute`)로 디코드해
/// 위젯 테스트(가짜 시간)에서 끝나지 않는다 — 바이트로 읽어 여기서 디코드한다.
final demoCageFixtureProvider =
    FutureProvider.autoDispose<DemoCageFixture>((ref) async {
  final data = await rootBundle.load(DemoCageFixture.assetPath);
  return DemoCageFixture.parse(utf8.decode(
      data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes)));
});

/// [now]의 날짜로 옮긴 데모 기록. 불러오는 중·실패는 그대로 전한다.
AsyncValue<DemoCageFixture> watchDemoCage(WidgetRef ref, DateTime now) =>
    ref.watch(demoCageFixtureProvider).whenData((f) => f.rebasedTo(now));

/// 둘러보기 홈 탭 — 실제 홈(Figma 668:833)과 같은 단일 스크롤 순서:
/// 헤더 → 라이브(반복 영상) → 온습도 요약 카드(탭 → `/demo/env`) → 제어
/// 그리드 → 기기 예약 설정 줄(가입 유도). LCD 줄은 넣지 않는다(기준 사육장
/// 문구 비공개, 계획서 Task 5).
class DemoHomeTab extends ConsumerWidget {
  const DemoHomeTab({super.key});

  static const scheduleRowKey = Key('demo_home_schedule_row');

  /// Figma A.4 좌우 마진·섹션 간격(실제 홈과 같다).
  static const double _margin = 12;
  static const double _gap = 12;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = ref.watch(demoClockProvider)();
    final cage = watchDemoCage(ref, now);

    Widget envCard(DemoCageFixture? fixture) {
      final current = fixture?.currentBucket(now);
      return DemoEnvSummaryCard(
        temperature: current?.tAvg,
        humidity: current?.hAvg,
        extremes: fixture == null
            ? null
            : EnvExtremes.from(fixture.bucketsOn(now, now)),
        onTap: () => context.push(DemoEnvDetailScreen.path),
      );
    }

    return GlassTabShell(
      child: Column(
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(_margin, 0, _margin, _gap),
            child: DemoTabHeader(),
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: EdgeInsets.only(
                bottom: glassDockListPadding(context).bottom,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: _margin),
                    child: ClipRRect(
                      borderRadius: BorderRadius.all(Radius.circular(12)),
                      child: DemoLiveLoop(),
                    ),
                  ),
                  const SizedBox(height: _gap),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: _margin),
                    child: cage.when(
                      loading: () => const SkeletonLoading(
                          width: double.infinity, height: 69, borderRadius: 12),
                      // 번들 자산이라 실패할 일이 없지만, 나면 값 없이(`--`) 그린다.
                      error: (_, __) => envCard(null),
                      data: envCard,
                    ),
                  ),
                  const SizedBox(height: _gap),
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: _margin),
                    child: DemoControlGrid(),
                  ),
                  const SizedBox(height: 24),
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: _margin),
                    child: _DemoScheduleSection(),
                  ),
                  const SizedBox(height: 24),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 실제 홈 `_ScheduleSection`(Figma A.4 ⑤ — 라벨 14 Medium + 줄 h51
/// surfaceTint r12) 모양. 예약은 계정이 필요해 누르면 가입 유도 모달.
class _DemoScheduleSection extends StatelessWidget {
  const _DemoScheduleSection();

  @override
  Widget build(BuildContext context) {
    final glass = context.glass;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Text(
            'redesign_home_device_settings'.tr(),
            style: TextStyle(
              fontFamily: 'Pretendard',
              fontSize: 14,
              fontWeight: FontWeight.w500,
              letterSpacing: 14 * -0.02,
              color: glass.textTertiary,
              height: 1.193359375,
            ),
          ),
        ),
        const SizedBox(height: 8),
        Material(
          color: glass.surfaceTint,
          borderRadius: BorderRadius.circular(12),
          child: InkWell(
            key: DemoHomeTab.scheduleRowKey,
            borderRadius: BorderRadius.circular(12),
            onTap: () => showDemoSignupModal(context),
            child: SizedBox(
              height: 51,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'redesign_home_schedule_settings'.tr(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: 'Pretendard',
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 16 * -0.02,
                          height: 1.193359375,
                          color: glass.textSecondary,
                        ),
                      ),
                    ),
                    FigmaIcon.tinted(
                      FigmaIcons.arrowNext,
                      size: 24,
                      color: glass.textSecondary,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
