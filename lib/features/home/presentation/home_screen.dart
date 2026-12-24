import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/router/app_router.dart';
import '../../../core/theme/glass_palette.dart';
import '../../../shared/widgets/glass_dock.dart';
import '../../../shared/widgets/glass_tab_shell.dart';
import '../../../shared/widgets/figma_icon.dart';
import '../../../shared/widgets/redesign_empty_state.dart';
import '../../../shared/widgets/skeleton_loading.dart';
import '../../my_cage/presentation/my_cage_providers.dart';
import '../../my_cage/presentation/supabase_module_providers.dart';
import '../../my_cage/domain/device.dart';
import '../../my_cage/domain/lcd_screen_state.dart';
import '../../my_cage/presentation/widgets/lcd_setting_tile.dart';
import '../domain/enclosure_set.dart';
import 'home_card_providers.dart';
import 'home_set_providers.dart';
import 'integrated_home_view.dart';
import 'widgets/cage_control_grid.dart';
import 'widgets/device_offline_notice.dart';
import 'widgets/env_summary_card.dart';
import 'widgets/home_header_bar.dart';
import 'widgets/lcd_name_sync_listener.dart';
import 'widgets/top_fixed_area.dart';

/// 홈 탭(`/home`). 사육 모듈이 여러 대면 카드 홈([IntegratedHomeView]), 아니면
/// [CageHomeView]다([showsCardHomeProvider]).
class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key, this.covered = false});

  static const scheduleRowKey = Key('home_schedule_row');

  /// 위에 `/home/cage`가 떠 있다. 그 사이 1대로 줄면 두 화면이 같은 기존 홈이라,
  /// 가려진 쪽은 그리지 않는다(라이브를 둘이 잡지 않게).
  final bool covered;

  @override
  Widget build(BuildContext context, WidgetRef ref) =>
      ref.watch(showsCardHomeProvider)
          ? const IntegratedHomeView()
          : covered
              ? const SizedBox.shrink()
              : const _FreshCage(child: CageHomeView());
}

/// 카드 홈에서 연 사육장 하나의 기존 홈(`/home/cage`, Figma 2526:19221). 뒤로가기는
/// 항상 새 홈이다. 카드 홈이 아니게 되면(1대로 줄면) 뒤로가기 없는 기존 홈이고,
/// 시스템 뒤로도 기존 홈처럼 앱을 나간다.
class CageHomeScreen extends ConsumerWidget {
  const CageHomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cardHome = ref.watch(showsCardHomeProvider);
    return PopScope(
      canPop: cardHome,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) SystemNavigator.pop();
      },
      child: _FreshCage(
        child: CageHomeView(
            onBack: cardHome ? () => Navigator.of(context).pop() : null),
      ),
    );
  }
}

/// 카드 홈에서 기존 홈으로 바뀌는 순간 [currentSetProvider]는 앞 사육장을 들고 있다.
/// 그대로 그리면 그 사육장의 라이브가 잠깐 켜져 두 연결이 겹친다 — 새 사육장을 읽을
/// 때까지만 뼈대를 보인다. 한 번 연 뒤에는 끼어들지 않는다.
class _FreshCage extends ConsumerStatefulWidget {
  const _FreshCage({required this.child});
  final Widget child;

  @override
  ConsumerState<_FreshCage> createState() => _FreshCageState();
}

class _FreshCageState extends ConsumerState<_FreshCage> {
  bool _fresh = false;

  bool _isStale() {
    final current = ref.watch(currentSetProvider);
    final selected = ref.watch(selectedHomeDeviceIdProvider);
    final ids = [
      for (final s in ref.watch(homeDeviceSetsProvider).valueOrNull ??
          const <EnclosureSet>[])
        s.device?.id
    ];
    final id = current.valueOrNull?.device?.id;
    return current.isLoading &&
        id != null &&
        (!ids.contains(id) || (id != selected && ids.contains(selected)));
  }

  @override
  Widget build(BuildContext context) {
    _fresh = _fresh || !_isStale();
    return _fresh
        ? widget.child
        : const GlassTabShell(
            child: SkeletonLoading(width: double.infinity, height: 280));
  }
}

/// 사육장 하나의 홈 — Figma `vivanaut app` Home (668:833) **단일 스크롤**.
///
/// PRD 재설계 1단계(2026-09-02, §4.1): 서브탭·타임라인·개체 프로필 분기 폐기.
/// 위→아래(마진 12, 섹션 간격 12):
/// 헤더(44) → 라이브(369×271) → 온습도 요약 카드(탭→`/env-detail`) →
/// 제어 그리드 5타일 → 기기 예약 설정.
///
/// 스크롤은 [SingleChildScrollView] + Column이다 — ListView는 스크롤 아웃된
/// 자식을 dispose하는데, 최상단 라이브([TopFixedArea]/WebRtcLiveView)가
/// dispose되면 재연결(수초)이 걸린다. 홈 콘텐츠는 한 화면 남짓이라 전체
/// keep-alive 비용이 없다.
///
/// [DeviceOfflineNotice]는 **그리드 위**에 남긴다 — 오프라인 사유 고지는 안전
/// 기능이다(회색 버튼만 두면 고장으로 읽힌다). 타이머 진행은 상단 칩 대신
/// 제어 타일 부제 카운트다운으로 보인다(2026-09-16, Figma 1107:7995).
class CageHomeView extends ConsumerWidget {
  const CageHomeView({super.key, this.onBack});

  /// 주면 머리 왼쪽에 뒤로가기가 있다.
  final VoidCallback? onBack;

  /// Figma A.4 좌우 마진·섹션 간격.
  static const double _margin = 12;
  static const double _gap = 12;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sets = ref.watch(homeDeviceSetsProvider);
    final current = ref.watch(currentSetProvider).valueOrNull;
    return GlassTabShell(
      child: Column(
        children: [
          Padding(
            // top 0 — Figma 668:833은 헤더가 status bar 바로 아래 선다
            // (Frame 56 y=62 = status bar 끝, 추가 여백 없음).
            padding: const EdgeInsets.fromLTRB(_margin, 0, _margin, _gap),
            child: HomeHeaderBar(onBack: onBack),
          ),
          Expanded(
            child: sets.when(
                // 세트는 기기·카메라·개체 어느 하나만 바뀌어도 다시 조립된다. 그동안
                // 이전 본문을 유지한다 — 스켈레톤으로 갈아 끼우면 라이브·스크롤이
                // 철거돼 화면 전체가 깜빡인다(CameraLiveArea와 같은 규칙).
                skipLoadingOnReload: true,
                loading: () =>
                    const SkeletonLoading(width: double.infinity, height: 280),
                error: (_, __) => Center(
                    child: TextButton(
                        // 실패는 원천(기기·사육장 목록)에 캐시돼 있다 — 세트만
                        // 다시 조립하면 같은 오류가 다시 나온다(2026-09-25).
                        onPressed: () => ref
                          ..invalidate(deviceListProvider)
                          ..invalidate(enclosuresProvider)
                          ..invalidate(enclosureSetsProvider)
                          ..invalidate(homeDeviceSetsProvider),
                        child: Text('retry'.tr()))),
                data: (items) => items.isEmpty
                    ? RedesignEmptyState(
                        image: FigmaImages.emptyEnclosure,
                        message: 'redesign_empty_enclosure'.tr(),
                        buttonText: 'redesign_device_add'.tr(),
                        onPressed: () => context.push('/devices/add'))
                    : SingleChildScrollView(
                        padding: EdgeInsets.only(
                          // 플로팅 독 높이만큼 비워야 마지막 섹션이 안 가려진다.
                          bottom: glassDockListPadding(context).bottom,
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (current?.camera != null) ...[
                              const Padding(
                                padding:
                                    EdgeInsets.symmetric(horizontal: _margin),
                                child: ClipRRect(
                                  borderRadius:
                                      BorderRadius.all(Radius.circular(12)),
                                  child: TopFixedArea(),
                                ),
                              ),
                              const SizedBox(height: _gap)
                            ],
                            const Padding(
                              padding:
                                  EdgeInsets.symmetric(horizontal: _margin),
                              child: EnvSummaryCard(),
                            ),
                            const SizedBox(height: _gap),
                            // 칩·오프라인 고지는 자체 패딩(16)을 가진 기존 위젯 그대로다.
                            const DeviceOfflineNotice(),
                            const Padding(
                              padding:
                                  EdgeInsets.symmetric(horizontal: _margin),
                              child: CageControlGrid(),
                            ),
                            // Figma 실측 22 — 그리드끝(634)→일정 로우(683) 49에서
                            // 라벨 19·라벨-로우 갭 8을 뺀 값.
                            const SizedBox(height: 24),
                            const Padding(
                              padding:
                                  EdgeInsets.symmetric(horizontal: _margin),
                              child: _ScheduleSection(),
                            ),
                            const SizedBox(height: 24),
                          ],
                        ),
                      )),
          ),
        ],
      ),
    );
  }
}

/// 기기 예약 설정(2026-09-19 '일정 설정'에서 통일, Figma 1107:10445) — Figma A.4 ⑤ (라벨 14 Medium + 로우 h51 surfaceTint radius 12).
class _ScheduleSection extends StatelessWidget {
  const _ScheduleSection();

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
            )),
        const SizedBox(height: 8),
        Material(
          color: glass.surfaceTint,
          borderRadius: BorderRadius.circular(12),
          child: InkWell(
            key: HomeScreen.scheduleRowKey,
            borderRadius: BorderRadius.circular(12),
            onTap: () => context.push('/home/routines'),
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
        // 위 8 간격은 로우가 갖는다 — 숨길 때 간격도 같이 사라진다.
        const HomeLcdRow(),
      ],
    );
  }
}

/// '모듈 화면 설정' 로우(Figma 1659:5675, 2026-11-03 — 구 'LCD 문구' 로우를
/// 대체). 일정 로우와 같은 문법(h51 surfaceTint radius 12), 오른쪽은 지금 LCD
/// 문구. 탭하면 모듈 화면 설정 화면(문구·전원·꺼짐 예약·보호 사진).
///
/// 대상은 현재 세트의 제어 기기 — 기기가 없는 세트, LCD가 없는 허브
/// (`LcdSupport.noLcd`, 기획 §12-4)에서는 로우를 그리지 않는다.
class HomeLcdRow extends ConsumerWidget {
  const HomeLcdRow({super.key});

  static const rowKey = Key('home_lcd_row');

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final device = ref.watch(currentSetProvider).valueOrNull?.device;
    if (device == null) return const SizedBox.shrink();
    return LcdNameSyncListener(
        deviceId: device.id, child: _row(context, ref, device));
  }

  Widget _row(BuildContext context, WidgetRef ref, Device device) {
    // 실시간 능력(OTA 반영) → 목록 스냅샷.
    final support = ref.watch(deviceLinkStatusProvider(device.id)
            .select((s) => s.valueOrNull?.lcdSupport)) ??
        device.lcdSupport;
    if (support == LcdSupport.noLcd) return const SizedBox.shrink();
    final glass = context.glass;
    return Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Material(
          color: glass.surfaceTint,
          borderRadius: BorderRadius.circular(12),
          child: InkWell(
            key: rowKey,
            borderRadius: BorderRadius.circular(12),
            onTap: () => context.push(lcdSettingsPath(device.id)),
            child: SizedBox(
              height: 51,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'redesign_home_lcd_label'.tr(),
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
                    ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 118),
                      // 기기가 띄운 문구(서버 확정값 → 방금 보낸 문구 → 이 폰
                      // 저장값) — 늘 하드웨어 ID만 보여 바꾼 문구가 적용됐는지
                      // 알 수 없었다(2026-09-25, 2026-10-07 서버 값 우선).
                      child: Text(
                          ref.watch(lcdDisplayTextProvider(device.id)) ??
                              device.hardwareId ??
                              '--',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontFamily: 'Pretendard',
                              fontSize: 14,
                              height: 1.193359375,
                              fontWeight: FontWeight.w500,
                              letterSpacing: -.28,
                              color: glass.textTertiary)),
                    ),
                    const SizedBox(width: 8),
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
        ));
  }
}
