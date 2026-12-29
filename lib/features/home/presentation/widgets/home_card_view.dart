import 'dart:async';
import 'dart:ui' show ImageFilter;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/glass_palette.dart';
import '../../../../shared/providers/clock_providers.dart';
import '../../../../shared/widgets/figma_icon.dart';
import '../../../../shared/widgets/live_surface.dart';
import '../../../my_cage/domain/actuator_state.dart';
import '../../../my_cage/domain/live_limit.dart';
import '../../../my_cage/domain/terra_camera.dart';
import '../../../my_cage/presentation/my_cage_providers.dart';
import '../../../my_cage/presentation/supabase_module_providers.dart';
import '../../../my_cage/presentation/webrtc_live_controller.dart';
import '../../../my_cage/presentation/widgets/clip_toast.dart';
import '../../../my_cage/presentation/widgets/management_widgets.dart';
import '../../../my_cage/presentation/widgets/motion_clip_thumb.dart';
import '../../../my_cage/presentation/widgets/webrtc_live_view.dart';
import '../../domain/env_realtime_values.dart';
import '../../domain/home_card.dart';
import '../../domain/schedule_device.dart';
import '../cage_control_actions.dart';
import '../control_pending.dart';
import '../env_live_providers.dart';
import '../home_card_providers.dart';
import '../home_control_providers.dart';
import 'bulk_dock_sheet.dart' show deviceGlyph;
import 'control/bulk_general_tab.dart' show bulkDeviceName;
import 'control/control_sheet.dart';
import 'control_loading_overlay.dart';
import 'lcd_name_sync_listener.dart';

/// 카드 홈의 카드 하나(Figma 2305:5642 통합 모듈 · 5610 사육 모듈 · 5674 크레캠).
class HomeCardView extends StatelessWidget {
  const HomeCardView({
    super.key,
    required this.card,
    required this.showPhoto,
    required this.onOpen,
    required this.onExpand,
  });

  final HomeCard card;

  /// 화면에 보인 적이 있다 — 그 전에는 최근 영상을 조회하지 않는다.
  final bool showPhoto;

  /// 이름·온습도 자리를 눌렀다.
  final VoidCallback onOpen;

  /// 이 카드의 카메라를 확대 라이브로 연다.
  final VoidCallback onExpand;

  static const videoAspectRatio = 369 / 271;

  static Key cardKey(String id) => ValueKey('home_card_$id');
  static Key videoKey(String id) => ValueKey('home_card_video_$id');
  static Key expandKey(String id) => ValueKey('home_card_expand_$id');
  static Key boxKey(String id) => ValueKey('home_card_box_$id');
  static Key iconKey(String id, ScheduleDevice d) =>
      ValueKey('home_card_${id}_${d.name}');

  @override
  Widget build(BuildContext context) {
    final device = card.device;
    final body = Material(
      key: cardKey(card.id),
      color: context.glass.surfaceHeader,
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (card.camera case final camera?)
            _Video(
                card: card,
                camera: camera,
                showPhoto: showPhoto,
                onExpand: onExpand),
          _InfoBox(card: card, onTap: onOpen),
          if (device != null) _Icons(deviceId: device.id, name: card.name),
        ],
      ),
    );
    return device == null
        ? body
        : LcdNameSyncListener(deviceId: device.id, child: body);
  }
}

// ── 영상 ──────────────────────────────────────────────────────────────────────

class _Video extends ConsumerWidget {
  const _Video({
    required this.card,
    required this.camera,
    required this.showPhoto,
    required this.onExpand,
  });

  final HomeCard card;
  final TerraCamera camera;
  final bool showPhoto;
  final VoidCallback onExpand;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isLive = ref.watch(liveCardIdProvider.select((id) => id == card.id));
    final live =
        isLive ? ref.watch(webrtcLiveControllerProvider(camera.id)) : null;
    final limit = live?.phase == WebRtcLivePhase.limited ? live!.limit : null;
    final failed = live != null &&
        (live.phase == WebRtcLivePhase.failed || live.quietRetry);
    // 다른 기기가 보는 중이면 사진을 눌러도 아무 일이 없다 — 버튼만 가져온다.
    final elsewhere = limit?.kind == LiveLimitKind.inUse ||
        limit?.kind == LiveLimitKind.takenOver;
    WebRtcLiveController controller() =>
        ref.read(webrtcLiveControllerProvider(camera.id).notifier);

    final reason = failed
        ? '${(live.errorKey ?? 'crecam_live_error_failed').tr()}\n'
            '${'home_live_tap_retry'.tr()}'
        : live?.phase == WebRtcLivePhase.rebooting
            ? 'crecam_live_rebooting'.tr()
            : null;
    return AspectRatio(
      aspectRatio: HomeCardView.videoAspectRatio,
      child: Stack(fit: StackFit.expand, children: [
        Semantics(
          button: failed,
          child: GestureDetector(
            key: HomeCardView.videoKey(card.id),
            behavior: HitTestBehavior.opaque,
            // 확대는 아래 버튼이 이름을 갖고 있다.
            excludeFromSemantics: !failed,
            onTap: elsewhere
                ? null
                : failed
                    ? () => unawaited(controller().retry())
                    : onExpand,
            child: Stack(fit: StackFit.expand, children: [
              _Photo(
                  cameraId: camera.id, show: showPhoto, blurred: limit != null),
              if (isLive)
                IgnorePointer(
                    child: WebRtcLiveView(
                        cameraUuid: camera.id, cover: true, quiet: true)),
              if (reason != null) _Reason(reason),
              if (limit != null)
                _Limited(
                    limit: limit,
                    onTakeover: elsewhere
                        ? () => unawaited(controller().takeover())
                        : null),
            ]),
          ),
        ),
        if (live == null || !WebRtcLiveView.isOfflineNotice(live))
          Positioned(
            right: 12,
            bottom: 12,
            child: Semantics(
              button: true,
              label: 'home_live_expand'.tr(args: [card.name]),
              child: Material(
                key: HomeCardView.expandKey(card.id),
                color: AppTheme.liveScrim,
                shape: const CircleBorder(),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: onExpand,
                  child: const SizedBox(
                    width: 32,
                    height: 32,
                    child: Center(
                        child: FigmaIcon.tinted(FigmaIcons.liveExpand,
                            size: 17, color: AppTheme.liveOnDark)),
                  ),
                ),
              ),
            ),
          ),
      ]),
    );
  }
}

/// 최근 영상 사진. 없으면 빈 영상 면이다.
class _Photo extends ConsumerWidget {
  const _Photo(
      {required this.cameraId, required this.show, required this.blurred});

  final String cameraId;
  final bool show;
  final bool blurred;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final clip =
        show ? ref.watch(latestMotionClipProvider(cameraId)).valueOrNull : null;
    // 사진 파일을 푸는 동안 흰 카드가 비치지 않게 면을 늘 깐다.
    return ColoredBox(
      color: AppTheme.liveSurface,
      child: clip == null
          ? null
          : ClipRect(
              // 흐림은 제 자리 밖으로 번져 아래 이름을 덮는다.
              child: ImageFiltered(
                enabled: blurred,
                imageFilter: ImageFilter.blur(
                    sigmaX: 12, sigmaY: 12, tileMode: TileMode.clamp),
                child: MotionClipThumb(
                    clipId: clip.id,
                    cameraId: cameraId,
                    fallbackIconSize: 0,
                    fallbackColor: AppTheme.liveSurface),
              ),
            ),
    );
  }
}

/// 사진 위에 작게 쓰는 사유.
class _Reason extends StatelessWidget {
  const _Reason(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Align(
        alignment: Alignment.bottomLeft,
        child: Container(
          margin: const EdgeInsets.fromLTRB(12, 12, 56, 12),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
              color: AppTheme.liveSurface.withValues(alpha: .7),
              borderRadius: BorderRadius.circular(12)),
          child: Text(text,
              style: managementStyle(context,
                  size: 12, color: AppTheme.liveOnDark)),
        ),
      );
}

/// 시청 제한. 다른 기기가 보는 중이면 [onTakeover] 버튼이 있고, 쉬는 시간과 시도
/// 과다는 지금 라이브 면의 문구만 있다.
class _Limited extends ConsumerWidget {
  const _Limited({required this.limit, required this.onTakeover});

  final LiveLimit limit;
  final VoidCallback? onTakeover;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final Widget notice;
    if (onTakeover != null) {
      notice = LiveSurfaceNotice(
          title: 'home_live_watched_elsewhere'.tr(),
          actionLabel: 'home_live_watch_here'.tr(),
          onAction: onTakeover);
    } else {
      final cooldown = limit.kind == LiveLimitKind.cooldown;
      final left = limit.remaining(
          ref.watch(secondTickProvider).valueOrNull ?? DateTime.now());
      notice = LiveSurfaceNotice(
        title: (cooldown
                ? 'crecam_live_cooldown_title'
                : 'crecam_live_rate_limited_title')
            .tr(),
        detail: left > Duration.zero
            ? (cooldown
                    ? 'crecam_live_cooldown_wait'
                    : 'crecam_live_rate_limited_wait')
                .tr(args: [formatCountdown(left)])
            : null,
      );
    }
    return ColoredBox(
        color: AppTheme.liveSurface.withValues(alpha: .5), child: notice);
  }
}

// ── 이름·온습도 ───────────────────────────────────────────────────────────────

class _InfoBox extends ConsumerWidget {
  const _InfoBox({required this.card, required this.onTap});

  final HomeCard card;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final glass = context.glass;
    final deviceId = card.device?.id;
    final offline = deviceId != null &&
        ref.watch(moduleLinkProvider(deviceId)) == ModuleLink.offline;
    return Semantics(
      button: true,
      child: InkWell(
        key: HomeCardView.boxKey(card.id),
        onTap: onTap,
        child: Padding(
          padding: EdgeInsets.fromLTRB(16, 16, 16, deviceId == null ? 16 : 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(children: [
                Flexible(
                  child: Text(card.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: managementStyle(context,
                          color: offline
                              ? glass.textTertiary
                              : glass.bodySecondary)),
                ),
                const SizedBox(width: 4),
                FigmaIcon.tinted(FigmaIcons.arrowNext,
                    size: 18, color: glass.textTertiary),
              ]),
              if (deviceId != null) ...[
                const SizedBox(height: 4),
                _Env(deviceId: deviceId),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// 현재 온습도 — 값을 지우지 않고 오래되면 흐리게 하는 규칙은 지금 홈과 같다
/// (`EnvSummaryCard`).
class _Env extends ConsumerWidget {
  const _Env({required this.deviceId});
  final String deviceId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final glass = context.glass;
    final values = ref.watch(envLiveViewProvider(deviceId));
    final caption = envLiveCaption(values);
    final style = managementStyle(context,
        size: 20,
        weight: FontWeight.w600,
        color: switch (values.freshness) {
          EnvFreshness.fresh => glass.textPrimary,
          EnvFreshness.aging => glass.textTertiary,
          EnvFreshness.offline => glass.deviceOff,
        });
    Widget value(double? v, String key) => Expanded(
          child: Text(v == null ? '--' : key.tr(args: [v.toStringAsFixed(1)]),
              maxLines: 1, style: style),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Row(children: [
        value(values.temperature, 'home_live_temp_value'),
        const SizedBox(width: 8),
        value(values.humidity, 'home_live_humid_value'),
      ]),
      if (caption != null) ...[
        const SizedBox(height: 6),
        Text(caption,
            style:
                managementStyle(context, size: 13, color: glass.textTertiary)),
      ],
    ]);
  }
}

// ── 아이콘 4칸 ────────────────────────────────────────────────────────────────

/// 환기팬·분무·온열 매트·LED. 상태와 눌림 규칙은 지금 홈의 제어 타일과 같다
/// (`CageControlGrid`). 릴레이 히터는 여기 없다.
class _Icons extends ConsumerWidget {
  const _Icons({required this.deviceId, required this.name});

  final String deviceId;
  final String name;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final line = context.glass.border;
    const devices = ScheduleDevice.pickable;
    return Container(
      height: 73,
      decoration: BoxDecoration(border: Border(top: BorderSide(color: line))),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, d) in devices.indexed) ...[
            if (i > 0) ColoredBox(color: line, child: const SizedBox(width: 1)),
            Expanded(child: _cell(context, ref, d)),
          ],
        ],
      ),
    );
  }

  Widget _cell(BuildContext context, WidgetRef ref, ScheduleDevice d) {
    final t = ref.watch(telemetryStreamProvider(deviceId)).valueOrNull;
    final pending = ref.watch(controlPendingProvider(deviceId));
    final mistWaiting = ref.watch(mistPendingProvider(deviceId));
    final mist = d == ScheduleDevice.mist;
    final locked = pending != null || mistWaiting;
    final loading = pending?.device == d || (mist && mistWaiting);
    final expected = loading ? pending?.expectOn : null;
    // 연결이 끊기면 마지막 보고는 지금 상태가 아니다 — 켜짐으로 칠하지 않고
    // 흐리게 '상태 모름'으로 둔다(2026-12-29).
    final offline =
        ref.watch(moduleLinkProvider(deviceId)) == ModuleLink.offline;
    final state = expected == null
        ? (offline ? null : actuatorStateOf(t, d))
        : expected
            ? ActuatorState.on
            : ActuatorState.off;
    // 분무는 3초라 보고를 놓칠 수 있어 방금 누른 것도 켜짐으로 본다.
    final on = mist
        ? (!offline && t?.relay == ActuatorState.on) ||
            ref.watch(mistLockProvider(deviceId)).isLocked(DateTime.now())
        : state == ActuatorState.on;

    final cool = d == ScheduleDevice.cool;
    // 연결이 끊겼으면 다른 칸처럼 '상태 모름'이 먼저다.
    final disabled = cool &&
        !offline &&
        !ref.watch(heaterAvailableForProvider(deviceId)) &&
        !on;
    final available =
        !cool || (t != null && t.fan2 != ActuatorState.unavailable);
    final VoidCallback? onTap;
    if (!ref.watch(moduleOnlineProvider(deviceId)) || locked) {
      onTap = null;
    } else if (disabled) {
      onTap = () => showFeatureUnavailableToast(context);
    } else if (available) {
      onTap = () => openControlSheet(context, ref,
          scope: ControlScope.single(deviceId, title: name), device: d);
    } else {
      onTap = null;
    }

    final status = disabled
        ? 'device_state_disabled'
        : mist
            ? (on
                ? 'device_state_running'
                : offline
                    ? 'device_state_unknown'
                    : 'device_state_off')
            : switch (state) {
                ActuatorState.on => 'device_state_on',
                ActuatorState.off => 'device_state_off',
                _ => 'device_state_unknown',
              };
    final cell = Semantics(
      key: HomeCardView.iconKey(deviceId, d),
      button: true,
      enabled: onTap != null,
      label: '${bulkDeviceName(d)}, ${status.tr()}',
      child: InkWell(
        onTap: onTap,
        child: Stack(fit: StackFit.expand, children: [
          Center(child: FigmaIcon.metric(deviceGlyph(d, on: on), size: 40)),
          if (loading)
            const ControlLoadingOverlay(borderRadius: BorderRadius.zero),
        ]),
      ),
    );
    return (locked || offline) && !loading ? Opacity(opacity: .5, child: cell) : cell;
  }
}
