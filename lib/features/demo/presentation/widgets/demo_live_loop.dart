import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../../../../core/theme/app_styles.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/glass_palette.dart';
import '../../../../shared/widgets/keep_screen_on.dart';
import '../../../../shared/widgets/live_surface.dart';
import '../../domain/demo_media.dart';

/// 둘러보기 라이브 자리 — 번들 영상([DemoMedia.liveLoop])을 무음으로 반복
/// 재생한다. 실제 홈 라이브 면과 같은 비율(Figma 369×271)이다.
///
/// - 재생 중에만 화면 꺼짐을 막는다([KeepScreenOnWhilePlaying]).
/// - 보이지 않는 탭(`TickerMode` 꺼짐)이면 멈추고, 다시 보이면 이어 튼다.
/// - 영상이 없거나 `initialize()`가 실패하면 컨트롤러를 dispose하고 팔레트
///   면으로 폴백한다(LIVE 표시 없음 — 재생하지 않는 것을 라이브라고 하지
///   않는다). 위젯 테스트에서는 비디오 플랫폼이 없어 `initialize()`가 첫
///   pump 안에 `UnimplementedError`로 끝난다(2026-12-17 확인).
class DemoLiveLoop extends StatefulWidget {
  const DemoLiveLoop({super.key, this.asset = DemoMedia.liveLoop});

  /// 재생할 번들 영상. null이면 폴백.
  final String? asset;

  /// 실제 홈 라이브 면 비율(`TopFixedArea.aspectRatio`와 같은 값).
  static const aspectRatio = 369 / 271;

  static const videoKey = Key('demo_live_video');
  static const fallbackKey = Key('demo_live_fallback');
  static const badgeKey = Key('demo_live_badge');

  @override
  State<DemoLiveLoop> createState() => _DemoLiveLoopState();
}

class _DemoLiveLoopState extends State<DemoLiveLoop> {
  /// 초기화가 끝난 뒤에만 null이 아니다. dispose·실패 경로가 서로 겹치지 않게
  /// 소유권은 이 필드 하나로만 넘긴다(두 번 dispose하면 디버그 assert).
  VideoPlayerController? _controller;
  bool _ready = false;
  bool _visible = true;

  @override
  void initState() {
    super.initState();
    final asset = widget.asset;
    if (asset != null) _start(asset);
  }

  Future<void> _start(String asset) async {
    final controller = VideoPlayerController.asset(asset,
        // 무음 반복이라 듣던 음악을 끊지 않는다.
        videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true));
    _controller = controller;
    try {
      await controller.initialize();
      if (!identical(_controller, controller)) return; // 그새 dispose됨.
      await controller.setLooping(true);
      await controller.setVolume(0);
      if (!mounted || !identical(_controller, controller)) return;
      setState(() => _ready = true);
      _syncPlayback();
    } catch (_) {
      // 실패한 컨트롤러도 dispose한다(메모리 project_video_player_controller_leak).
      if (identical(_controller, controller)) {
        _controller = null;
        controller.dispose();
      }
      if (mounted) setState(() => _ready = false);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // 숨긴 탭은 TickerMode(false) — 데모 셸이 탭마다 감싼다.
    _visible = TickerMode.of(context);
    _syncPlayback();
  }

  void _syncPlayback() {
    final controller = _controller;
    if (!_ready || controller == null) return;
    if (_visible) {
      controller.play();
    } else {
      controller.pause();
    }
  }

  @override
  void dispose() {
    final controller = _controller;
    _controller = null;
    controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    if (!_ready || controller == null) {
      return AspectRatio(
        key: DemoLiveLoop.fallbackKey,
        aspectRatio: DemoLiveLoop.aspectRatio,
        child: ColoredBox(color: context.glass.surfaceTint),
      );
    }
    final size = controller.value.size;
    return KeepScreenOnWhilePlaying(
      controller: controller,
      child: LiveSurface(
        aspectRatio: DemoLiveLoop.aspectRatio,
        status: const _LiveBadge(),
        child: ClipRect(
          child: FittedBox(
            fit: BoxFit.cover,
            child: SizedBox(
              width: size.width > 0 ? size.width : 1,
              height: size.height > 0 ? size.height : 1,
              child: VideoPlayer(controller, key: DemoLiveLoop.videoKey),
            ),
          ),
        ),
      ),
    );
  }
}

/// 좌상단 LIVE 표시 — 라이브 면 위 스크림 알약(실제 라이브 확대 버튼과 같은 색).
class _LiveBadge extends StatelessWidget {
  const _LiveBadge();

  @override
  Widget build(BuildContext context) {
    return Container(
      key: DemoLiveLoop.badgeKey,
      padding: const EdgeInsets.symmetric(
        horizontal: AppStyles.spacing8,
        vertical: AppStyles.spacing4,
      ),
      decoration: BoxDecoration(
        color: AppTheme.liveScrim,
        borderRadius: BorderRadius.circular(AppStyles.chipRadius),
      ),
      child: Text(
        'demo_live_badge'.tr(),
        style: const TextStyle(
          fontFamily: 'Pretendard',
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: AppTheme.liveOnDark,
        ),
      ),
    );
  }
}
