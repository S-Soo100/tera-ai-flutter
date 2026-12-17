import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:video_player/video_player.dart';

import '../../../shared/widgets/keep_screen_on.dart';
import '../../my_cage/presentation/widgets/crecam_detail_top_bar.dart';
import '../domain/demo_media.dart';
import 'demo_camera_tab.dart';

/// 둘러보기 클립 재생(`/demo/clip/:index`) — 번들 영상을 무음으로 반복 재생한다
/// (계획서 선택지 6). 실제 플레이어의 시크바·재생 조작·북마크·숨기기는 두지
/// 않는다 — 시크바 썸·컨트롤러 누수 규칙을 다시 구현하지 않으려는 결정이다.
///
/// - 틀은 실제 세로 플레이어와 같다: 상단부([CrecamDetailHeaderArea] + 닫기)
///   아래 영상 면.
/// - 재생 중에만 화면 꺼짐을 막는다([KeepScreenOnWhilePlaying]). 위에 다른
///   화면이 덮여 `TickerMode`가 꺼지면 멈춘다.
/// - 영상이 없거나 `initialize()`가 실패하면 컨트롤러를 dispose하고 썸네일로
///   폴백한다([DemoLiveLoop]과 같은 소유 방식). 번호가 범위 밖이어도 폴백.
class DemoClipPlayerScreen extends StatefulWidget {
  const DemoClipPlayerScreen({
    super.key,
    required this.index,
    this.clips = DemoMedia.clips,
  });

  /// `buildDemoRoute()`의 `clip/:index`. 숫자가 아니면 -1(폴백).
  factory DemoClipPlayerScreen.fromParam(String? raw) =>
      DemoClipPlayerScreen(index: int.tryParse(raw ?? '') ?? -1);

  /// 재생할 클립 순번([clips] 안).
  final int index;
  final List<({String video, String thumb})> clips;

  /// [index]번째 클립 재생 경로.
  static String pathFor(int index) => '/demo/clip/$index';

  static const closeKey = Key('demo_clip_close');
  static const videoKey = Key('demo_clip_video');
  static const fallbackKey = Key('demo_clip_fallback');

  /// 영상 크기를 알기 전·폴백 면의 비율(실제 플레이어 기본값과 같다).
  static const fallbackAspectRatio = 16 / 9;

  @override
  State<DemoClipPlayerScreen> createState() => _DemoClipPlayerScreenState();
}

class _DemoClipPlayerScreenState extends State<DemoClipPlayerScreen> {
  /// 초기화가 끝난 뒤에만 재생에 쓴다. dispose·실패 경로가 겹치지 않게
  /// 소유권은 이 필드 하나로만 넘긴다(두 번 dispose하면 디버그 assert).
  VideoPlayerController? _controller;
  bool _ready = false;
  bool _visible = true;

  ({String video, String thumb})? get _clip =>
      widget.index >= 0 && widget.index < widget.clips.length
          ? widget.clips[widget.index]
          : null;

  @override
  void initState() {
    super.initState();
    final clip = _clip;
    if (clip != null) _start(clip.video);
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
    // 위에 다른 화면이 덮이면 Overlay가 TickerMode를 끈다.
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
    return Scaffold(
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const CrecamDetailHeaderArea(
            child: CrecamDetailTopBar(
              closeButton: true,
              leadingKey: DemoClipPlayerScreen.closeKey,
            ),
          ),
          Expanded(
            child: SafeArea(
              top: false,
              child: LayoutBuilder(
                builder: (context, outer) => Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // 실제 세로 플레이어와 같은 상단 여백(Figma 941:1834).
                    SizedBox(height: math.min(84, outer.maxHeight * 0.13)),
                    _video(),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _video() {
    final controller = _controller;
    if (!_ready || controller == null) {
      final clip = _clip;
      return AspectRatio(
        key: DemoClipPlayerScreen.fallbackKey,
        aspectRatio: DemoClipPlayerScreen.fallbackAspectRatio,
        child: clip == null
            ? const DemoClipThumbFallback()
            : Image.asset(
                clip.thumb,
                fit: BoxFit.contain,
                errorBuilder: (_, __, ___) => const DemoClipThumbFallback(),
              ),
      );
    }
    final ratio = controller.value.aspectRatio;
    return KeepScreenOnWhilePlaying(
      controller: controller,
      child: AspectRatio(
        aspectRatio: ratio.isFinite && ratio > 0
            ? ratio
            : DemoClipPlayerScreen.fallbackAspectRatio,
        child: VideoPlayer(controller, key: DemoClipPlayerScreen.videoKey),
      ),
    );
  }
}
