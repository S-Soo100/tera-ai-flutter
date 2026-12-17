import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../../../core/theme/glass_palette.dart';
import '../../../shared/widgets/figma_icon.dart';
import '../domain/demo_media.dart';
import 'demo_notice.dart';
import 'demo_shell.dart';

/// 둘러보기 마이크레 탭 — 실제 마이크레(`MyCreActivityScreen`)와 같은 틀:
/// 고정 헤더 → 스크롤(여백 12·12·12·100) 안 개체 프로필 카드.
///
/// - 개체는 '크레'·크레스티드 게코(2026-12-17 사용자 결정). 성별·모프·몸무게·
///   입양일은 정해 주지 않아 비워 둔다 — 성별 칩은 실제 앱의 '미확인'.
/// - 실제 카드는 종 대신 모프·몸무게 줄을 쓰지만, 데모 개체는 그 값이 없어 그
///   자리에 종을 보인다.
/// - 활동 그래프는 넣지 않는다(계획서 선택지 7 — 클립 계정과 온습도 계정이
///   달라 활동 귀속이 섞인다).
/// - 개체 수정(⋯)은 계정이 필요해 가입 유도 모달을 연다.
class DemoPetsTab extends StatelessWidget {
  const DemoPetsTab({super.key, this.photo = DemoMedia.petPhoto});

  /// 개체 사진(번들 경로). null이면 실제 앱의 자리표시.
  final String? photo;

  static const profileKey = Key('demo_pets_profile');
  static const editKey = Key('demo_pets_edit');
  static const photoKey = Key('demo_pets_photo');
  static const placeholderKey = Key('demo_pets_placeholder');

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 12),
              child: DemoTabHeader(),
            ),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(12, 12, 12, 100),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _DemoPetHeader(
                      photo: photo,
                      onEdit: () => showDemoSignupModal(context),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 실제 `ActivityPetHeader`(Figma 765:4988: 최소 높이 112, 안쪽 16, 사진 80
/// r4, 카드 r12) 모양 복제. 실제 위젯은 번들 asset 사진을 그리지 못하고
/// (네트워크·파일만) 데모 밖 패키지(cached_network_image)에 닿아 쓰지 않는다.
class _DemoPetHeader extends StatelessWidget {
  const _DemoPetHeader({required this.photo, required this.onEdit});

  final String? photo;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final glass = context.glass;
    final theme = Theme.of(context);
    const placeholder = Image(
      key: DemoPetsTab.placeholderKey,
      image: FigmaImages.petPlaceholder,
      fit: BoxFit.contain,
    );
    final path = photo;
    final Widget image = path == null || path.isEmpty
        ? placeholder
        : Image.asset(
            path,
            key: DemoPetsTab.photoKey,
            fit: BoxFit.cover,
            errorBuilder: (_, __, ___) => placeholder,
          );
    return Container(
      key: DemoPetsTab.profileKey,
      constraints: const BoxConstraints(minHeight: 112),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
          color: glass.overlay, borderRadius: BorderRadius.circular(12)),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: SizedBox(
            width: 80,
            height: 80,
            child: ColoredBox(color: glass.surfaceHeader, child: image),
          ),
        ),
        const SizedBox(width: 16),
        Expanded(
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 80),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Row(children: [
                  Flexible(
                    child: Text(
                      'demo_pet_name'.tr(),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodyMedium?.copyWith(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -.32,
                          color: glass.textSecondary),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                        color: glass.surfaceHeader,
                        borderRadius: BorderRadius.circular(12)),
                    child: Text(
                      'activity_sex_unknown'.tr(),
                      style: theme.textTheme.bodyMedium?.copyWith(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -.28,
                          color: glass.bodySecondary),
                    ),
                  ),
                ]),
                const SizedBox(height: 8),
                Text(
                  'demo_pet_species'.tr(),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(
                      fontSize: 14,
                      fontWeight: FontWeight.w500,
                      letterSpacing: -.28,
                      color: glass.textSecondary),
                ),
              ],
            ),
          ),
        ),
        SizedBox(
          width: 24,
          height: 24,
          child: IconButton(
            key: DemoPetsTab.editKey,
            padding: EdgeInsets.zero,
            tooltip: 'activity_edit_pet'.tr(),
            onPressed: onEdit,
            icon: FigmaIcon.tinted(FigmaIcons.more,
                size: 24, color: glass.bodySecondary),
          ),
        ),
      ]),
    );
  }
}
