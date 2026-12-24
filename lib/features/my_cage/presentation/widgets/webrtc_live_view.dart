import 'dart:async';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:go_router/go_router.dart';
import 'package:shimmer/shimmer.dart';

import '../../../../core/theme/app_styles.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../shared/domain/keep_all_words.dart';
import '../../../../shared/widgets/word_joiner_span.dart';
import '../../../../shared/widgets/live_surface.dart';
import '../../../../shared/providers/clock_providers.dart';
import '../../../../shared/widgets/viva_modal.dart';
import '../../domain/live_limit.dart';
import '../../domain/sys_health.dart';
import '../live_zoom_providers.dart';
import '../my_cage_providers.dart';
import '../sys_health_controllers.dart';
import '../../../../shared/widgets/keep_screen_on.dart';
import '../../../../shared/widgets/pinch_zoom_view.dart';
import '../webrtc_live_controller.dart';
import 'live_control_rows.dart' show LiveRasterIcon;
import 'sys_health_widgets.dart';

/// WebRTC 라이브 뷰.
///
/// 고객에게 내부 단계(config/offering/ICE)를 나열하지 않는다(2026-09-23 기획 §5):
/// - 연결 중·자동 복구 중: shimmer 스켈레톤 + 한 줄 문구 (CircularProgressIndicator 금지)
/// - streaming/stalled: RTCVideoView (+ 정지·관측 불가 알약)
/// - failed: 사유 + "다시 연결" — 집중 복구 예산이 끝났거나 카메라/망/인증 문제일 때만
/// - limited: 서버 시청 제한(2026-09-30) — 다른 기기 시청 중(확인 모달 + 면
///   안내)·가져가짐·15분 뒤 쉼(카운트다운)·시도 과다. 자동 재시도 없음
/// - rebooting: 카메라 재시작 대기(2026-10-03) — 버튼 없이 문구만, 끝나면 저절로
///   다시 붙는다. 60초가 넘으면 "늦어지고 있어요"
class WebRtcLiveView extends ConsumerStatefulWidget {
  const WebRtcLiveView({
    super.key,
    required this.cameraUuid,
    this.cover = false,
    this.showWifiChange = true,
    this.showReboot = true,
    this.zoomable = false,
    this.zoomResetKey,
    this.zoomLockScope,
    this.quiet = false,
  });

  final String cameraUuid;

  /// 저절로 켜지는 라이브(카드 홈)용. 영상이 나올 때만 그리고 그 밖에는 비워 둔다 —
  /// 사진과 안내는 부른 쪽이 그린다. 다른 기기 시청 중이어도 묻지 않고, 실패해도
  /// 저절로 다시 붙지 않으며, 영상이 나올 때만 화면을 켜 둔다.
  final bool quiet;

  /// 재생 중 영상을 두 손가락으로 확대할 수 있게 한다(2026-11-19) — 확대 라이브
  /// 화면만 켠다. 홈·카메라 탭 미리보기는 스크롤·카메라 넘기기와 겹쳐 끈다.
  /// 안내 알약은 확대하지 않는다. 두 번 탭하면 1배로.
  final bool zoomable;

  /// 이 값이 바뀌면 확대를 1배로 되돌린다 — 확대 라이브 화면은 GlobalKey로 이
  /// 뷰를 세로↔가로로 옮기므로 방향을 넘긴다(옛 화면 크기의 배율·위치가 새 화면에
  /// 그대로 남지 않게). 재연결로는 되돌리지 않는다(배율은 이 뷰가 들고 있다).
  final Object? zoomResetKey;

  /// [zoomable]일 때 두 손가락이 닿았거나 확대 중이면 [liveZoomLockProvider]의
  /// 이 scope를 true로 — 그 화면이 세로 스크롤·카메라 넘기기를 잠근다.
  final String? zoomLockScope;

  /// true면 영상이 면을 **꽉 채운다**(가장자리 크롭 허용). 홈 풀블리드 면이
  /// 쓴다. 기본 false(contain) — 카메라 상세는 프레임 전체를 보여준다.
  final bool cover;

  /// 카메라 오프라인 안내에 [Wi-Fi 바꾸기]를 둘지 — 가로 전체화면은 끈다.
  final bool showWifiChange;

  /// 실패 안내에 [카메라 재시작]을 둘지 — 세로 확대 화면은 맨 아래에 따로 두어
  /// 끈다(2026-10-03, 버튼 두 개 방지).
  final bool showReboot;

  static const retryButtonKey = Key('webrtc_live_retry');
  static const wifiButtonKey = Key('webrtc_live_wifi_change');
  static const pillKey = Key('webrtc_live_pill');
  static const rebootButtonKey = Key('webrtc_live_reboot');
  static const zoomKey = Key('webrtc_live_zoom');

  /// 카메라 쪽이 멈춘 실패 — 재시작할 수 있는 카메라면 [카메라 재시작]을 준다
  /// (2026-10-03 D1). 망·오프라인·인증 실패는 재시작으로 안 풀려 제외한다.
  /// 멈춤(stalled)은 기존 공유기 안내를 유지하고 버튼만 더한다.
  static const rebootErrorKeys = {
    'crecam_live_error_unresponsive',
    'crecam_live_error_no_video',
    'crecam_live_error_stalled',
  };
  static const limitActionKey = Key('webrtc_live_limit_action');
  static const sleepKey = Key('webrtc_live_sleep');
  static const sleepBodyKey = Key('webrtc_live_sleep_body');
  static const sleepAgainKey = Key('webrtc_live_sleep_again');
  static const offlineKey = Key('webrtc_live_offline');

  static const offlineErrorKey = 'crecam_live_error_camera_offline';

  /// 카메라 오프라인 안내(Figma 1525:10689) 중인지 — 실패 화면이거나 실패 화면을
  /// 유지한 채 뒤에서 다시 확인하는 중. 이때는 확대 버튼도 숨긴다(Figma 메모).
  static bool isOfflineNotice(WebRtcLiveState s) =>
      s.errorKey == offlineErrorKey &&
      (s.phase == WebRtcLivePhase.failed ||
          (s.quietRetry && s.phase.isConnecting));

  /// 영상 위에 얹을 알약 문구 키. 정지가 관측 불가보다 우선한다.
  static String? pillKeyFor(WebRtcLiveState s) {
    if (s.phase == WebRtcLivePhase.stalled) return 'crecam_live_stalled';
    if (s.statsUnknown) return 'crecam_live_stats_unknown';
    return null;
  }

  /// 실패 사유별 "유저가 할 일" 문구 키(2026-09-25) — 전엔 원인이 달라도
  /// "라이브에 연결하지 못했어요"만 반복돼 무엇을 해야 할지 몰랐다.
  static String? hintKeyFor(String errorKey) => switch (errorKey) {
        'crecam_live_error_no_video' ||
        'crecam_live_error_unresponsive' ||
        'crecam_live_error_reboot_timeout' =>
          'crecam_live_hint_power_cycle',
        'crecam_live_error_stalled' => 'crecam_live_hint_stalled',
        'crecam_live_error_ice' => 'crecam_live_hint_network',
        'crecam_live_error_camera_offline' => 'crecam_live_hint_offline',
        'crecam_live_error_failed' => 'crecam_live_hint_generic',
        _ => null,
      };

  @override
  ConsumerState<WebRtcLiveView> createState() => _WebRtcLiveViewState();
}

class _WebRtcLiveViewState extends ConsumerState<WebRtcLiveView> {
  WebRtcLiveController? _controller;
  bool? _visible;

  /// 확대 배율 — 재연결로 영상 면이 다시 만들어져도 유지한다.
  final _zoom = TransformationController();

  /// 잠금 해제는 이 뷰가 해체된 뒤(다음 프레임)에도 와야 한다 — 그때 ref는 못
  /// 쓰니 컨테이너를 들고 있는다(안 풀리면 홈 스크롤이 잠긴 채 남는다).
  ProviderContainer? _container;

  void _setZoomLock(bool locked) {
    final scope = widget.zoomLockScope;
    if (scope == null) return;
    try {
      _container?.read(liveZoomLockProvider(scope).notifier).state = locked;
    } on StateError {
      // 컨테이너째 닫혔다(앱·테스트 종료) — 풀어 줄 화면도 없다.
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _container = ProviderScope.containerOf(context, listen: false);
    _report();
  }

  @override
  void didUpdateWidget(WebRtcLiveView old) {
    super.didUpdateWidget(old);
    if (old.cameraUuid != widget.cameraUuid) _report();
    if (old.cameraUuid != widget.cameraUuid ||
        old.zoomResetKey != widget.zoomResetKey) {
      _zoom.value = Matrix4.identity();
    }
  }

  /// 이 뷰가 화면에 보이는지 컨트롤러에 알린다. 다른 탭(indexedStack)이거나
  /// 불투명한 화면이 위를 덮으면 TickerMode가 꺼진다(2026-09-25).
  void _report() {
    final visible = TickerMode.of(context);
    final controller =
        ref.read(webrtcLiveControllerProvider(widget.cameraUuid).notifier);
    if (identical(controller, _controller) && visible == _visible) return;
    if (!identical(controller, _controller)) _detach();
    _controller = controller;
    _visible = visible;
    // 빌드 중에 컨트롤러 상태를 건드리지 않도록 프레임 뒤에 알린다.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && identical(_controller, controller) && controller.mounted) {
        controller.setViewerVisible(this, visible, quiet: widget.quiet);
      }
    });
  }

  /// 다른 기기 시청 중(409)이면 한 번 묻는다 — 보이는 뷰에서만, 제한당 한 번.
  /// 취소하면 면에 같은 안내와 [이 기기로 시청]이 남는다.
  Future<void> _maybePromptTakeover(WebRtcLiveState s) async {
    if (widget.quiet ||
        s.phase != WebRtcLivePhase.limited ||
        s.limit?.kind != LiveLimitKind.inUse ||
        !TickerMode.of(context)) {
      return;
    }
    final controller =
        ref.read(webrtcLiveControllerProvider(widget.cameraUuid).notifier);
    if (!controller.takeInUsePrompt()) return;
    final ok = await showVivaModal(
      context,
      message: 'crecam_live_in_use_title'.tr(),
      detail: keepAllWords('crecam_live_in_use_body'.tr()),
      headline: true,
      cancelLabel: 'common_cancel'.tr(),
      confirmLabel: 'crecam_live_in_use_confirm'.tr(),
    );
    if (ok && controller.mounted) unawaited(controller.takeover());
  }

  void _detach() {
    final c = _controller;
    _controller = null;
    _visible = null;
    if (c != null && c.mounted) c.removeViewer(this);
  }

  @override
  void dispose() {
    _detach();
    _zoom.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final keepOn = ref.watch(webrtcLiveControllerProvider(widget.cameraUuid)
        .select(
            (s) => widget.quiet ? s.phase.hasVideo : s.phase.keepsScreenOn));
    return KeepScreenOn(active: keepOn, child: _buildLive(context));
  }

  Widget _buildLive(BuildContext context) {
    final cameraUuid = widget.cameraUuid;
    final state = ref.watch(webrtcLiveControllerProvider(cameraUuid));
    ref.listen<WebRtcLiveState>(webrtcLiveControllerProvider(cameraUuid),
        (_, next) => unawaited(_maybePromptTakeover(next)));
    void retry() =>
        ref.read(webrtcLiveControllerProvider(cameraUuid).notifier).retry();

    if (widget.quiet && !state.phase.hasVideo) return const SizedBox.expand();
    // 실패 화면의 저빈도 재시도 중엔 실패 화면을 유지한다(2026-09-25).
    if (state.quietRetry && state.phase.isConnecting) {
      return _FailedView(
          cameraUuid: cameraUuid,
          errorKey: state.errorKey ?? 'crecam_live_error_failed',
          retrying: true,
          showWifiChange: widget.showWifiChange,
          showReboot: widget.showReboot,
          onRetry: retry);
    }
    return switch (state.phase) {
      WebRtcLivePhase.connectingConfig ||
      WebRtcLivePhase.offering ||
      WebRtcLivePhase.connectingIce =>
        const _ConnectingView(labelKey: 'crecam_live_connecting'),
      WebRtcLivePhase.waitingVideo =>
        const _ConnectingView(labelKey: 'crecam_live_loading_video'),
      WebRtcLivePhase.recovering =>
        const _ConnectingView(labelKey: 'crecam_live_recovering'),
      WebRtcLivePhase.rebooting => _ConnectingView(
          labelKey:
              ref.watch(rebootProvider(cameraRebootTarget(cameraUuid))).slow
                  ? 'crecam_live_rebooting_slow'
                  : 'crecam_live_rebooting'),
      WebRtcLivePhase.streaming || WebRtcLivePhase.stalled => _StreamingView(
          renderer: state.renderer!,
          cover: widget.cover,
          zoomable: widget.zoomable,
          zoom: _zoom,
          onZoomLockChanged: _setZoomLock,
          pillLabelKey: WebRtcLiveView.pillKeyFor(state),
        ),
      WebRtcLivePhase.limited => _LimitedView(
          limit: state.limit ?? const LiveLimit(LiveLimitKind.rateLimited),
          onRetry: retry,
          onTakeover: () => ref
              .read(webrtcLiveControllerProvider(cameraUuid).notifier)
              .takeover(),
        ),
      WebRtcLivePhase.failed => _FailedView(
          cameraUuid: cameraUuid,
          errorKey: state.errorKey ?? 'crecam_live_error_failed',
          showWifiChange: widget.showWifiChange,
          showReboot: widget.showReboot,
          onRetry: retry,
        ),
    };
  }
}

// ── 알약 (연결 중 문구·영상 위 안내 공용) ──────────────────────────────────────

class _LivePill extends StatelessWidget {
  const _LivePill({required this.labelKey});

  final String labelKey;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: WebRtcLiveView.pillKey,
      padding: const EdgeInsets.symmetric(
        horizontal: AppStyles.spacing12,
        vertical: AppStyles.spacing4,
      ),
      decoration: BoxDecoration(
        color: Colors.black54,
        borderRadius: BorderRadius.circular(AppStyles.chipRadius),
      ),
      child: Text(
        labelKey.tr(),
        style: const TextStyle(
          color: Colors.white,
          fontSize: 12,
          fontWeight: FontWeight.w500,
        ),
      ),
    );
  }
}

// ── 연결 중 (shimmer 스켈레톤 + 한 줄 문구) ───────────────────────────────────

class _ConnectingView extends StatelessWidget {
  const _ConnectingView({required this.labelKey});

  final String labelKey;

  @override
  Widget build(BuildContext context) {
    // 영상 뷰포트는 테마와 무관하게 어둡다. 밝은 회색 스켈레톤을 쓰면
    // 연결 전 화면이 죽은 공백으로 보인다(AppTheme.liveSurface 주석 참조).
    const baseColor = AppTheme.liveSurface;
    final highlightColor = Colors.white.withValues(alpha: 0.06);

    return Stack(
      fit: StackFit.expand,
      children: [
        Shimmer.fromColors(
          baseColor: baseColor,
          highlightColor: highlightColor,
          child: Container(color: baseColor),
        ),
        // 하단이 아니라 **가운데**에 둔다. 하단은 페이지 인디케이터 자리라
        // 겹친다(실기기에서 알약과 점이 포개졌다).
        Center(child: _LivePill(labelKey: labelKey)),
      ],
    );
  }
}

// ── 스트리밍 (+ 정지·관측 불가 알약) ─────────────────────────────────────────

class _StreamingView extends StatelessWidget {
  const _StreamingView({
    required this.renderer,
    required this.cover,
    this.zoomable = false,
    this.zoom,
    this.onZoomLockChanged,
    this.pillLabelKey,
  });

  final RTCVideoRenderer renderer;
  final bool cover;
  final bool zoomable;
  final TransformationController? zoom;
  final ValueChanged<bool>? onZoomLockChanged;
  final String? pillLabelKey;

  @override
  Widget build(BuildContext context) {
    final Widget raw = RTCVideoView(
      renderer,
      objectFit: cover
          ? RTCVideoViewObjectFit.RTCVideoViewObjectFitCover
          : RTCVideoViewObjectFit.RTCVideoViewObjectFitContain,
    );
    final video = zoomable
        ? PinchZoomView(
            key: WebRtcLiveView.zoomKey,
            controller: zoom,
            doubleTapToReset: true,
            onGestureLockChanged: onZoomLockChanged,
            child: raw)
        : raw;
    final key = pillLabelKey;
    if (key == null) return video;
    // 라이브 종료 예고 알약은 없앴다(2026-12-03 사용자 결정) — 15분에 끄지 않는
    // 카메라 보드가 나와, 끝낼지는 보드·서버가 정한다. 끊기면 쉼 안내만 뜬다.
    // 영상은 가리지 않는다 — 마지막 장면이 남아 있는 편이 멈춤을 이해하기 쉽다.
    return Stack(
      fit: StackFit.expand,
      children: [
        video,
        Center(child: _LivePill(labelKey: key)),
      ],
    );
  }
}

/// `1:05`·`0:09` — 올림(남은 0.3초도 1초로 보인다, 0이 되는 순간 버튼이 열린다).
String formatCountdown(Duration d) {
  final secs = (d.inMilliseconds / 1000).ceil().clamp(0, 99 * 60);
  return '${secs ~/ 60}:${(secs % 60).toString().padLeft(2, '0')}';
}

// ── 시청 제한 (2026-09-30) ────────────────────────────────────────────────────

class _LimitedView extends ConsumerWidget {
  const _LimitedView({
    required this.limit,
    required this.onRetry,
    required this.onTakeover,
  });

  final LiveLimit limit;
  final VoidCallback onRetry;
  final VoidCallback onTakeover;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final Widget body = switch (limit.kind) {
      LiveLimitKind.inUse => _InUseView(
          titleKey: 'crecam_live_in_use_surface',
          detailKey: 'crecam_live_in_use_surface_detail',
          actionKey: 'crecam_live_in_use_confirm',
          onAction: onTakeover,
        ),
      LiveLimitKind.takenOver => _InUseView(
          titleKey: 'crecam_live_taken_over',
          actionKey: 'crecam_live_watch_again',
          onAction: onRetry,
        ),
      LiveLimitKind.cooldown ||
      LiveLimitKind.rateLimited =>
        Builder(builder: (context) {
          // 기다리는 동안만 1초씩 다시 그린다. 그동안은 버튼이 없다 — 눌러도
          // 서버가 같은 이유로 거절한다.
          final now =
              ref.watch(secondTickProvider).valueOrNull ?? DateTime.now();
          final left = limit.remaining(now);
          final waiting = left > Duration.zero;
          if (limit.kind == LiveLimitKind.cooldown) {
            return _SleepView(
                remaining: waiting ? left : null, onWatchAgain: onRetry);
          }
          return LiveSurfaceNotice(
            title: 'crecam_live_rate_limited_title'.tr(),
            detail: waiting
                ? 'crecam_live_rate_limited_wait'
                    .tr(args: [formatCountdown(left)])
                : null,
            actionLabel: waiting ? null : 'crecam_live_retry'.tr(),
            onAction: waiting ? null : onRetry,
          );
        }),
    };
    return ColoredBox(
      color: AppTheme.liveSurface,
      child: KeyedSubtree(key: WebRtcLiveView.limitActionKey, child: body),
    );
  }
}

// ── 실패 ─────────────────────────────────────────────────────────────────────

class _FailedView extends ConsumerWidget {
  const _FailedView(
      {required this.cameraUuid,
      required this.errorKey,
      required this.onRetry,
      this.retrying = false,
      this.showWifiChange = true,
      this.showReboot = true});
  final bool showWifiChange;
  final bool showReboot;

  final String cameraUuid;
  final String errorKey;
  final VoidCallback onRetry;

  /// 뒤에서 자동으로 다시 확인하는 중.
  final bool retrying;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hintKey = WebRtcLiveView.hintKeyFor(errorKey);
    String? hint = hintKey?.tr();
    final offline = errorKey == WebRtcLiveView.offlineErrorKey;
    final camera = ref
        .watch(camerasProvider)
        .valueOrNull
        ?.where((c) => c.id == cameraUuid)
        .firstOrNull;
    if (offline) {
      // Figma 오프라인 안내(1525:10689) — 아이콘·문구·[카메라 재연결]·[네트워크
      // 변경]. 공유기를 바꿨다면 지우지 말고 Wi-Fi만 바꾼다(2026-09-28 A1).
      final wifiCamera = showWifiChange ? camera : null;
      return _OfflineView(
        onRetry: onRetry,
        onWifiChange: wifiCamera == null
            ? null
            // 네트워크 관리(2026-11-19) — 그 카메라를 미리 체크해 연다.
            : () => context.push('/devices/network', extra: wifiCamera.id),
      );
    }
    // 카메라 쪽이 멈췄고 재시작할 수 있는 카메라면 재시작을 준다. 방금 보냈거나
    // 60초 재입력 금지 중이면 숨긴다 — 눌러도 "잠시 후 다시"만 나온다.
    final reboot = ref.watch(rebootProvider(cameraRebootTarget(cameraUuid)));
    // 버튼을 맨 아래에 따로 두는 화면([showReboot] false)도 안내는 재시작을
    // 권한다 — 그 버튼을 가리킨다.
    final canReboot = WebRtcLiveView.rebootErrorKeys.contains(errorKey) &&
        cameraRebootCapable(camera) &&
        !reboot.sending &&
        !reboot.rebooting &&
        !reboot.coolingDown(DateTime.now());
    final rebootable = showReboot && canReboot;
    // 멈춤은 약한 Wi-Fi 탓이 많아 공유기 안내를 그대로 두고 버튼만 더한다.
    if (canReboot && errorKey != 'crecam_live_error_stalled') {
      hint = 'crecam_live_hint_reboot'.tr();
    }
    final detail = [
      if (hint != null) hint,
      if (retrying) 'crecam_live_quiet_retry'.tr(),
    ].join('\n');
    // 영상 면은 실패해도 어둡다. 여기서 테마 surface를 쓰면 밝은 회색이 되어
    // 위아래 어두운 덩어리가 깨진다(실기기에서 제어 바만 검게 떠 있었다).
    return ColoredBox(
      color: AppTheme.liveSurface,
      child: LiveSurfaceNotice(
        key: WebRtcLiveView.retryButtonKey,
        title: errorKey.tr(),
        detail: detail.isEmpty ? null : detail,
        actionLabel: 'crecam_live_retry'.tr(),
        onAction: onRetry,
        // 오프라인([Wi-Fi 바꾸기])은 위 [_OfflineView]가 맡는다.
        secondaryLabel: rebootable ? 'crecam_live_reboot_action'.tr() : null,
        secondaryKey: WebRtcLiveView.rebootButtonKey,
        onSecondary: rebootable
            ? () => confirmAndRequestReboot(
                context, ref, cameraRebootTarget(cameraUuid))
            : null,
      ),
    );
  }
}

// ── 어두운 안내 면 (오프라인·절전 모드 공용) ─────────────────────────────────

const _darkNoticeText = TextStyle(
    fontFamily: 'Pretendard',
    fontSize: 14,
    height: 19.6 / 14,
    fontWeight: FontWeight.w500,
    letterSpacing: -0.28,
    color: AppTheme.liveOfflineText);

const _darkNoticeTitle = TextStyle(
    fontFamily: 'Pretendard',
    fontSize: 16,
    height: 22.4 / 16,
    fontWeight: FontWeight.w500,
    letterSpacing: -0.32,
    color: AppTheme.liveSleepTitle);

/// 면이 낮거나(홈 369:271) 글자가 크면 안에서 스크롤 — 버튼을 줄이지 않는다
/// ([LiveSurfaceNotice]와 같은 문법). 넉넉하면 minHeight로 세로 가운데.
class _DarkNoticeSurface extends StatelessWidget {
  const _DarkNoticeSurface({required this.surfaceKey, required this.child});

  final Key surfaceKey;
  final Widget child;

  @override
  Widget build(BuildContext context) => ColoredBox(
        key: surfaceKey,
        color: AppTheme.liveOfflineSurface,
        child: LayoutBuilder(
            builder: (context, constraints) => SingleChildScrollView(
                physics: const ClampingScrollPhysics(),
                child: ConstrainedBox(
                    constraints: BoxConstraints(
                        minWidth: constraints.maxWidth,
                        minHeight: constraints.hasBoundedHeight
                            ? constraints.maxHeight
                            : 0),
                    child: Center(child: child)))),
      );
}

// ── 다른 기기에서 시청 중 (Figma 1582:6806) ───────────────────────────────────

/// 제목 16/500 → 4 → 안내 14/500 → 24 → 버튼 175×44. 시청이 다른 기기로 넘어간
/// 뒤(그림 없음)도 같은 모양이고 안내 줄만 없다.
class _InUseView extends StatelessWidget {
  const _InUseView({
    required this.titleKey,
    this.detailKey,
    required this.actionKey,
    required this.onAction,
  });

  static const surfaceKey = Key('webrtc_live_in_use');
  static const buttonKey = Key('webrtc_live_in_use_action');

  final String titleKey;
  final String? detailKey;
  final String actionKey;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) => _DarkNoticeSurface(
        surfaceKey: surfaceKey,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(keepAllWords(titleKey.tr()),
                textAlign: TextAlign.center, style: _darkNoticeTitle),
            if (detailKey case final key?) ...[
              const SizedBox(height: 4),
              Text(keepAllWords(key.tr()),
                  textAlign: TextAlign.center, style: _darkNoticeText),
            ],
            const SizedBox(height: 24),
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              _OfflineView._button(buttonKey, actionKey, onAction),
            ]),
          ]),
        ),
      );
}

// ── 라이브 절전 모드 (Figma 2619:28928) ───────────────────────────────────────

/// 면 #1E1E1E 위 세로 가운데: 아이콘 62 → 8 → 제목 16/500 → 4 → 안내 14/500 두
/// 줄. 쉬는 시간이 끝나면 남은 시간 줄 대신 [다시 보기]가 나온다(Figma에 없는
/// 상태라 오프라인 면의 버튼 모양을 쓴다). 저절로 다시 연결하지 않는다.
class _SleepView extends StatelessWidget {
  const _SleepView({required this.remaining, required this.onWatchAgain});

  /// 다시 볼 수 있을 때까지 남은 시간. null이면 끝났다.
  final Duration? remaining;
  final VoidCallback onWatchAgain;

  @override
  Widget build(BuildContext context) {
    return _DarkNoticeSurface(
      surfaceKey: WebRtcLiveView.sleepKey,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const LiveRasterIcon('energy_program_saving',
              size: 62, color: AppTheme.liveSleepIcon),
          const SizedBox(height: 8),
          Text('crecam_live_cooldown_title'.tr(),
              textAlign: TextAlign.center, style: _darkNoticeTitle),
          const SizedBox(height: 4),
          Text.rich(
              wordJoinerSpan(keepAllWords('crecam_live_cooldown_body'.tr())),
              key: WebRtcLiveView.sleepBodyKey,
              textAlign: TextAlign.center,
              style: _darkNoticeText),
          if (remaining case final left?)
            Text('crecam_live_cooldown_wait'.tr(args: [formatCountdown(left)]),
                textAlign: TextAlign.center,
                style: _darkNoticeText.copyWith(
                    fontFeatures: const [FontFeature.tabularFigures()]))
          else ...[
            const SizedBox(height: 16),
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              _OfflineView._button(WebRtcLiveView.sleepAgainKey,
                  'crecam_live_watch_again', onWatchAgain),
            ]),
          ],
        ]),
      ),
    );
  }
}

// ── 카메라 오프라인 (Figma 1525:10689 카메라 탭 · 1523:5213 확대 세로) ─────────

/// 면 #1E1E1E(라이브 면 크기 그대로, 모서리는 감싸는 면이 r12로 자른다) 위에
/// 세로 가운데: 꺼짐 아이콘 62 → 8 → 문구 14/500 → 24 → 버튼 154.5×44 둘(간격
/// 12, 각 최대 175 — Figma 메모). [onWifiChange]가 null이면(가로 전체화면)
/// [카메라 재연결] 하나만.
/// 디자인 테스트 대조용 — 오프라인 안내를 실제 위젯 그대로 띄운다.
Widget debugLiveOfflineView(
        {required VoidCallback onRetry, VoidCallback? onWifiChange}) =>
    _OfflineView(onRetry: onRetry, onWifiChange: onWifiChange);

class _OfflineView extends StatelessWidget {
  const _OfflineView({required this.onRetry, this.onWifiChange});

  final VoidCallback onRetry;
  final VoidCallback? onWifiChange;

  static const double _buttonMaxWidth = 175;

  @override
  Widget build(BuildContext context) {
    final content = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 24),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        const LiveRasterIcon('videocam_alert',
            size: 62, color: AppTheme.liveOfflineText),
        const SizedBox(height: 8),
        Text.rich(
            wordJoinerSpan(keepAllWords('crecam_live_offline_title'.tr())),
            textAlign: TextAlign.center,
            style: _darkNoticeText),
        const SizedBox(height: 24),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          _button(
              WebRtcLiveView.retryButtonKey, 'crecam_live_reconnect', onRetry),
          if (onWifiChange != null) ...[
            const SizedBox(width: 12),
            _button(WebRtcLiveView.wifiButtonKey, 'crecam_live_network_change',
                onWifiChange!),
          ],
        ]),
      ]),
    );
    return _DarkNoticeSurface(
        surfaceKey: WebRtcLiveView.offlineKey, child: content);
  }

  static Widget _button(Key key, String labelKey, VoidCallback onTap) =>
      Flexible(
        child: ConstrainedBox(
          constraints:
              const BoxConstraints(maxWidth: _buttonMaxWidth, minHeight: 44),
          child: SizedBox(
            width: double.infinity,
            child: Material(
              key: key,
              color: AppTheme.liveOfflineButton,
              borderRadius: BorderRadius.circular(12),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: onTap,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 44),
                  child: Padding(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                    // 큰 글자에서 154.5 폭을 넘으면 한 줄 안에서 줄인다(잘림 방지
                    // 축소 — 글자 크기 자체는 Figma 값).
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(labelKey.tr(),
                          maxLines: 1,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                              fontFamily: 'Pretendard',
                              fontSize: 16,
                              height: 28 / 16,
                              fontWeight: FontWeight.w600,
                              letterSpacing: -0.32,
                              color: AppTheme.liveOfflineButtonText)),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
}
