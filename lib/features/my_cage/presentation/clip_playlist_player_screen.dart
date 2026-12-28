import '../domain/highlight_publication.dart';
import 'highlight_read_providers.dart';
import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:video_player/video_player.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/theme/glass_palette.dart';
import '../../../shared/widgets/figma_icon.dart';
import 'player_view_providers.dart';
import '../domain/clip_playlist_args.dart';
import '../domain/motion_clip_page.dart';
export '../domain/clip_playlist_args.dart';
import 'widgets/clip_filmstrip.dart';
import '../../../shared/domain/am_pm_time.dart';
import '../../../shared/widgets/skeleton_loading.dart';
import '../../../shared/widgets/video_seek_bar.dart';
import '../domain/clip_playback.dart';
import '../domain/motion_clip.dart';
import '../domain/player_speed.dart';
import 'my_cage_providers.dart';
import 'bookmark_controller.dart';
import '../../auth/presentation/auth_providers.dart';
import 'widgets/crecam_detail_top_bar.dart';
import 'widgets/clip_memo_editor.dart';
import 'widgets/clip_toast.dart';
import 'clip_memo_providers.dart';
import 'clip_visibility_providers.dart';
import 'widgets/clip_hide_dialog.dart';
import '../../../shared/widgets/arc_spinner.dart';
import '../../../shared/widgets/keep_screen_on.dart';
import '../../../shared/widgets/pinch_zoom_view.dart';
import '../domain/player_entry.dart';
import '../domain/recording_item.dart';
import 'live_recording_actions.dart';
import 'recording_library_providers.dart';

/// 세로 재생목록 플레이어 (Figma 668:743, 카메라 탭 재설계 T1).
///
/// 카메라 탭 계열은 세로로 진입하고 전용 버튼으로 가로/세로를 전환한다.
/// 회전 중 같은 VideoPlayerController와 재생 위치를 유지한다.
/// GoRouter extra로 재생목록(`List<String>` clip id 순서)을 받고, 없으면
/// (딥링크 등) 단일 클립만 재생한다.
///
/// 이전/다음은 스와이프·화살표·중앙 필름스트립, 단일 탭은 조작계 표시,
/// 양쪽 더블탭은 ±10초.
/// 하이라이트만 끝에서 자동으로 다음 클립(마지막이면 정지 상태 유지).
///
/// 재생목록 항목은 [PlayerEntry.key] 문자열이다. 보관함(북마크 화면)·카메라
/// 탭 목록에서 열면 직접 녹화(이 폰 `rec:<id>` / 서버에만 있는
/// `rec:srv:<id>`)가 섞여 같은 화면에서 넘긴다(2026-10-21 사용자 결정 —
/// `/crecam/recordings/:id`도 이 화면). 녹화는 폰 파일이 있으면 그것으로,
/// 없으면 서버 URL로 재생·저장·공유하고, 휴지통은 숨기기 대신 녹화 삭제,
/// 북마크는 늘 켜진 모양(보관함에만 있어 해제 대상이 아님), 메모는 항목 키.
/// 더블탭 ±10초 피드백(초 단위 부호 값). 화면 인스턴스별.
final _seekFeedbackProvider =
    StateProvider.autoDispose.family<int?, Object>((ref, key) => null);

/// 머리글·가로 알약 날짜 — Figma 플레이어 프레임 4곳(941:1834·941:1928·
/// 1689:5305·1689:5647) 모두 "2026. 8.28"(월·일 0 채움 없음, 일 앞 공백 없음).
const _kDateFormat = 'yyyy. M.d';

class ClipPlaylistPlayerScreen extends ConsumerStatefulWidget {
  const ClipPlaylistPlayerScreen({
    super.key,
    required this.clipId,
    this.playlist,
    this.playFromSec = const {},
    this.source = ClipPlaybackSource.single,
    this.cameraId,
    this.rangeStart,
    this.rangeEndExclusive,
    this.nextCursor,
    this.hasMore = false,
    this.highlightBatchId,
    this.feedFloor,
  });

  final String clipId;

  /// 카메라 탭 목록이 불러온 가장 오래된 일반 영상 시각 — 다음 페이지를 붙일
  /// 때 녹화를 어디까지 끼울지의 경계([appendFeedPage]).
  final DateTime? feedFloor;
  final ClipPlaybackSource source;
  final String? cameraId, highlightBatchId;
  final DateTime? rangeStart, rangeEndExclusive;
  final MotionClipCursor? nextCursor;
  final bool hasMore;
  final List<String>? playlist;

  /// clip id → 재생 시작점(초). [ClipPlaylistArgs.playFromSec].
  final Map<String, double> playFromSec;

  /// 테스트용 — 페이지네이션 세그먼트 식별.
  static const paginationKey = Key('crecam_player_pagination');

  /// 테스트용 — 이전/다음 화살표와 위치 카운터를 검증한다.
  static const prevArrowKey = Key('crecam_player_prev_arrow');
  static const nextArrowKey = Key('crecam_player_next_arrow');
  static const navigationActionsKey = Key('crecam_player_navigation_actions');
  static const actionPillKey = Key('crecam_player_action_pill');
  static const counterKey = Key('crecam_player_counter');

  /// 테스트용 — 알약의 북마크 버튼.
  static const bookmarkKey = Key('crecam_player_bookmark');

  /// 테스트용 — "처음부터" 컨트롤(중간 시작 클립에서만 노출).
  static const fromStartKey = Key('crecam_player_from_start');

  @override
  ConsumerState<ClipPlaylistPlayerScreen> createState() =>
      _ClipPlaylistPlayerScreenState();
}

class _ClipPlaylistPlayerScreenState
    extends ConsumerState<ClipPlaylistPlayerScreen> {
  final _orientationKey = Object();
  HighlightPlaybackTracker _readTracker = HighlightPlaybackTracker();
  String? _readOwner;
  int _seekOperations = 0;
  late final PlayerPlaylistSeed _playlistSeed;
  late final PlayerFilmstripSeed _filmstripSeed;
  late final ScrollController _filmstripController;
  bool _filmstripProgrammatic = false;
  List<String> get _playlist => ref.read(playerPlaylistProvider(_playlistSeed));
  set _playlist(List<String> value) =>
      ref.read(playerPlaylistProvider(_playlistSeed).notifier).state = value;
  int get _index => ref.read(playerIndexProvider(_playlistSeed));
  set _index(int value) =>
      ref.read(playerIndexProvider(_playlistSeed).notifier).state = value;

  VideoPlayerController? _controller;
  bool _initialized = false;
  String? _error;
  bool _busy = false; // 저장/공유/즐겨찾기 진행 중
  bool _downloading = false; // 기기 저장 진행 중 — 흰 dim + 스피너(1106:3659)
  bool _isPlaying = false;
  bool _autoAdvanced = false; // 클립당 자동 다음 1회 가드
  MotionClipCursor? _nextCursor;
  late bool _hasMore;
  DateTime? _feedFloor;

  static const _prefetchThreshold = 12;

  /// 현재 클립이 서버 시작점(`play_from_sec`)으로 중간에서 시작했는지 —
  Future<void> _seekTo(Duration position) async {
    final controller = _controller;
    if (controller == null) return;
    _seekOperations++;
    try {
      await controller.seekTo(position);
    } finally {
      if (mounted && identical(controller, _controller)) {
        _readTracker.resetPosition(controller.value.position);
      }
      _seekOperations--;
    }
  }

  /// "처음부터" 컨트롤 노출 조건. seek은 클립 로드당 1회만이고, 사용자가
  /// 타임라인을 옮겨도 다시 당기지 않는다.
  bool _startedMidway = false;

  /// 컨트롤러 교체 경합 가드 — 빠르게 이전/다음을 누르면 늦게 끝난 옛
  /// initialize()가 새 컨트롤러를 덮어쓸 수 있다. 시퀀스가 다르면 버린다.
  int _loadSeq = 0;

  /// presign URL 캐시(클립별, 발급 시각 포함) — 같은 클립의 저장/공유/
  /// 즐겨찾기가 재발급 없이 쓴다. **TTL을 넘기면 버린다**(리뷰 2026-09-04):
  /// 서버 presign TTL은 1시간(backend-reply 2026-08-31 §presigned GET) —
  /// 만료 URL을 계속 쓰면 저장/공유가 재시도해도 영구 실패한다.
  final Map<String, ({String url, DateTime issuedAt})> _urlCache = {};

  /// 서버 TTL(1h)보다 여유 있게 짧은 로컬 만료.
  static const _urlTtl = Duration(minutes: 50);

  String get _currentClipId => _playlist[_index];

  /// 현재 항목 — 움직임 영상 또는 직접 녹화.
  PlayerEntry get _currentEntry => PlayerEntry.parse(_currentClipId);

  @override
  void initState() {
    super.initState();
    _readOwner = ref.read(currentUserProvider)?.id;
    final list = widget.playlist;
    final ids = list == null || list.isEmpty || !list.contains(widget.clipId)
        ? <String>[widget.clipId]
        : List<String>.unmodifiable(list);
    _playlistSeed =
        (route: _orientationKey, ids: ids, index: ids.indexOf(widget.clipId));
    final initialIndex = ids.indexOf(widget.clipId);
    _nextCursor = widget.nextCursor;
    _hasMore = widget.hasMore;
    _feedFloor = widget.feedFloor;
    _filmstripSeed = (route: _orientationKey, initialIndex: initialIndex);
    _filmstripController = ScrollController(
      initialScrollOffset: ClipFilmstrip.offsetForIndex(initialIndex),
    );
    _load();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _loadMoreIfNearEnd(initialIndex);
    });
  }

  @override
  void dispose() {
    _seekFeedbackTimer?.cancel();
    _controller?.removeListener(_onTick);
    _controller?.dispose();
    _filmstripController.dispose();
    super.dispose();
  }

  void _loadMoreIfNearEnd(int index) {
    if (_hasMore && _playlist.length - index <= _prefetchThreshold) {
      unawaited(_loadMoreFeedPlaylist());
    }
  }

  /// 사진 앱처럼 필름스트립 끝에 가까워졌을 때 다음 페이지를 붙인다.
  /// 기간 미선택은 전체 기간, 기간 선택은 그 범위 전체다.
  Future<void> _loadMoreFeedPlaylist() async {
    final owner = ref.read(currentUserProvider)?.id;
    final cameraId = widget.cameraId;
    if (widget.source != ClipPlaybackSource.feed ||
        owner == null ||
        cameraId == null ||
        !_hasMore ||
        _nextCursor == null) {
      return;
    }
    if (ref.read(playerPlaylistLoadingProvider(_orientationKey))) return;
    ref.read(playerPlaylistLoadingProvider(_orientationKey).notifier).state =
        true;
    ref.read(playerPlaylistErrorProvider(_orientationKey).notifier).state =
        false;
    try {
      final query = (
        ownerId: owner,
        cameraId: cameraId,
        range: widget.rangeStart != null && widget.rangeEndExclusive != null
            ? (
                start: widget.rangeStart!,
                endExclusive: widget.rangeEndExclusive!
              )
            : null
      );
      final page = await ref.read(playerFeedPageLoaderProvider(query))(
        _nextCursor,
      );
      if (!mounted || ref.read(currentUserProvider)?.id != owner) return;
      final current = _playlist.isEmpty ? null : _currentClipId;
      final hidden = ref.read(currentClipVisibilityProvider).hiddenIds;
      // 카메라 탭 목록과 같은 경계로 그 카메라의 직접 녹화를 시각순으로 끼운다.
      final recordings = recordingsForFeed(
          ref.read(recordingLibraryProvider).valueOrNull ?? const [],
          cameraId,
          query.range);
      final appended = appendFeedPage(
          existing: _playlist,
          pageClips: page.items,
          hasMore: page.hasMore,
          floor: _feedFloor,
          recordings: recordings);
      _feedFloor = appended.floor;
      final expanded = appended.keys
          .where((id) => !hidden.contains(id))
          .toList(growable: false);
      _playlist = expanded;
      _index = current == null ? 0 : math.max(0, expanded.indexOf(current));
      _nextCursor = page.nextCursor;
      _hasMore = page.hasMore;
      _setFilmstripPreview(_index);
      _centerFilmstrip(_index, animate: false);
      if (current == null && expanded.isNotEmpty) unawaited(_load());
    } catch (_) {
      if (mounted) {
        ref.read(playerPlaylistErrorProvider(_orientationKey).notifier).state =
            true;
      }
    } finally {
      if (mounted) {
        ref
            .read(playerPlaylistLoadingProvider(_orientationKey).notifier)
            .state = false;
      }
    }
  }

  /// [serverRecordingId]가 있으면 서버 녹화 재생 URL(`/recordings/{id}/url`),
  /// 없으면 움직임 영상 URL. 캐시 키는 항목 키([clipId]).
  Future<String> _presignedUrl(String clipId,
      {bool refresh = false, String? serverRecordingId}) async {
    final cached = _urlCache[clipId];
    final stale =
        cached == null || DateTime.now().difference(cached.issuedAt) > _urlTtl;
    if (refresh || stale) {
      _urlCache.remove(clipId);
      // provider도 무효화해야 한다 — non-refresh stale 경로에서도 provider
      // 캐시(autoDispose지만 이 화면이 살아 있는 동안 유지)가 옛 URL을 준다.
      final String url;
      if (serverRecordingId case final id?) {
        ref.invalidate(serverRecordingUrlProvider(id));
        url = await ref.read(serverRecordingUrlProvider(id).future);
      } else {
        ref.invalidate(motionClipUrlProvider(clipId));
        url = await ref.read(motionClipUrlProvider(clipId).future);
      }
      _urlCache[clipId] = (url: url, issuedAt: DateTime.now());
      return url;
    }
    return cached.url;
  }

  Future<void> _load({bool isRetry = false}) async {
    final seq = ++_loadSeq;
    _readTracker = HighlightPlaybackTracker();
    final clipId = _currentClipId;
    final old = _controller;
    old?.removeListener(_onTick);
    setState(() {
      _controller = null;
      _initialized = false;
      _error = null;
      _isPlaying = false;
      _startedMidway = false;
    });
    await old?.dispose();

    VideoPlayerController? controller;
    try {
      final owner = ref.read(clipVisibilityAccountProvider);
      if (owner != null) {
        final visibility = ref.read(clipVisibilityProvider(owner).notifier);
        await visibility.ready();
        if (!mounted ||
            seq != _loadSeq ||
            ref.read(clipVisibilityAccountProvider) != owner) {
          return;
        }
        if (visibility.hiddenIds.contains(clipId)) {
          _applyHiddenClips(visibility.hiddenIds);
          return;
        }
      }
      // 직접 녹화는 폰 파일(없으면 서버 URL), 움직임 영상은 즐겨찾기(로컬
      // 파일) 우선 — 오프라인 재생 가능.
      final src = await _source(clipId, refresh: isRetry);
      if (!mounted || seq != _loadSeq) return;
      if (src.file case final file?) {
        controller = VideoPlayerController.file(file);
      } else {
        controller = VideoPlayerController.networkUrl(Uri.parse(src.url!));
      }
      await controller.initialize();
      if (!mounted || seq != _loadSeq) {
        // 화면 이탈/클립 전환 뒤 늦게 도착 — 반드시 dispose(네이티브 누수 방지)
        await controller.dispose();
        return;
      }
      // 서버 시작점(하이라이트 play_from_sec)으로 첫 재생 전에 1회 seek —
      // setState(스켈레톤 해제) 전에 당겨 0초 프레임이 튀지 않게 한다.
      final startAt = initialClipSeek(
          widget.playFromSec[clipId], controller.value.duration);
      if (startAt != null) {
        await controller.seekTo(startAt);
        if (!mounted || seq != _loadSeq) {
          await controller.dispose();
          return;
        }
      }
      _readTracker.resetPosition(controller.value.position);
      controller.addListener(_onTick);
      setState(() {
        _controller = controller;
        _initialized = true;
        _startedMidway = startAt != null;
      });
      await controller.setPlaybackSpeed(ref.read(playerSpeedProvider));
      controller.play();
      // 다음 클립 메타 선읽기 — 전환 직후 상단바 날짜가 비고 북마크 버튼이
      // 잠시 무력화되는 공백을 줄인다(리뷰 2026-09-04). keepAliveFor 유예
      // 캐시가 받아두고, 실패는 무시(전환 시 어차피 다시 읽는다).
      if (_index + 1 < _playlist.length &&
          PlayerEntry.parse(_playlist[_index + 1]) is ClipEntry) {
        unawaited(ref
            .read(motionClipProvider(_playlist[_index + 1]).future)
            .then<MotionClip?>((c) => c, onError: (_) => null));
      }
    } catch (e) {
      await controller?.dispose();
      if (!mounted || seq != _loadSeq) return;
      if (!isRetry) {
        await _load(isRetry: true);
        return;
      }
      setState(() => _error = e.toString());
    }
  }

  void _onTick() {
    final controller = _controller;
    if (controller == null || !mounted) return;
    final v = controller.value;
    final playing = v.isPlaying;
    final owner = _readOwner;
    final camera = widget.cameraId;
    final batch = widget.highlightBatchId;
    if (widget.source == ClipPlaybackSource.highlight &&
        owner != null &&
        camera != null &&
        batch != null &&
        ref.read(currentUserProvider)?.id == owner &&
        _readTracker.observe(
            position: v.position,
            playing: playing,
            buffering: v.isBuffering,
            seeking: _seekOperations > 0)) {
      unawaited(ref
          .read(highlightReadProvider(
              (ownerId: owner, cameraId: camera, batchId: batch)).notifier)
          .markRead()
          .catchError((Object _) {}));
    }
    // 영상 끝 → 자동 다음 (마지막 클립이면 정지 상태 유지)
    if (widget.source == ClipPlaybackSource.highlight &&
        !_autoAdvanced &&
        v.isInitialized &&
        v.duration > Duration.zero &&
        !playing &&
        v.position >= v.duration) {
      _autoAdvanced = true;
      if (_index < _playlist.length - 1) {
        _go(1);
        return;
      }
    }
    if (playing != _isPlaying) {
      setState(() => _isPlaying = playing);
    }
  }

  void _go(int delta) {
    final next = _index + delta;
    if (next < 0 || next >= _playlist.length) return;
    _selectClip(next);
  }

  void _selectClip(int next, {bool centerFilmstrip = true}) {
    if (next < 0 || next >= _playlist.length) return;
    _setFilmstripPreview(next);
    _loadMoreIfNearEnd(next);
    if (centerFilmstrip) _centerFilmstrip(next);
    if (next == _index) return;
    _index = next;
    _autoAdvanced = false;
    _load();
  }

  void _setFilmstripPreview(int index) {
    final provider = playerFilmstripPreviewIndexProvider(_filmstripSeed);
    if (ref.read(provider) == index) return;
    ref.read(provider.notifier).state = index;
  }

  Future<void> _centerFilmstrip(int index, {bool animate = true}) async {
    if (!_filmstripController.hasClients) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_centerFilmstrip(index, animate: animate));
      });
      return;
    }
    final target = ClipFilmstrip.offsetForIndex(index)
        .clamp(0.0, _filmstripController.position.maxScrollExtent);
    _filmstripProgrammatic = true;
    try {
      if (animate) {
        await _filmstripController.animateTo(
          target,
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
        );
      } else {
        _filmstripController.jumpTo(target);
      }
    } finally {
      _filmstripProgrammatic = false;
    }
  }

  void _previewFilmstrip(int index) {
    if (_filmstripProgrammatic) return;
    _setFilmstripPreview(index);
    _loadMoreIfNearEnd(index);
  }

  Future<void> _settleFilmstrip(int index) async {
    if (_filmstripProgrammatic) return;
    await _centerFilmstrip(index);
    if (!mounted) return;
    _selectClip(index, centerFilmstrip: false);
  }

  void _togglePlay() {
    final controller = _controller;
    if (controller == null || !_initialized) return;
    controller.value.isPlaying ? controller.pause() : controller.play();
  }

  Timer? _seekFeedbackTimer;

  void _seekBy(Duration delta) {
    final controller = _controller;
    if (controller == null || !_initialized) return;
    final v = controller.value;
    var pos = v.position + delta;
    if (pos < Duration.zero) pos = Duration.zero;
    if (pos > v.duration) pos = v.duration;
    unawaited(_seekTo(pos));
    // Figma 941:1928 Toast_V — 탭한 쪽에 ±10s 칩을 잠깐 띄운다.
    ref.read(_seekFeedbackProvider(_orientationKey).notifier).state =
        delta.inSeconds;
    _seekFeedbackTimer?.cancel();
    _seekFeedbackTimer = Timer(const Duration(milliseconds: 800), () {
      if (mounted) {
        ref.read(_seekFeedbackProvider(_orientationKey).notifier).state = null;
      }
    });
  }

  /// "처음부터" — 서버 시작점으로 중간에서 시작한 클립을 0초부터 다시 본다.
  void _restartFromZero() {
    final controller = _controller;
    if (controller == null || !_initialized) return;
    unawaited(_seekTo(Duration.zero));
    controller.play();
  }

  /// 로컬 파일 있으면 그걸, 없으면 presigned URL을 확보해 재생·저장·공유에
  /// 넘긴다. 직접 녹화는 폰 파일 → 서버 녹화 URL 순.
  Future<({File? file, String? url})> _source(String clipId,
      {bool refresh = false}) async {
    if (PlayerEntry.parse(clipId).isRecording) {
      final src = await ref.read(recordingSourceResolverProvider)(clipId);
      if (src.file case final file?) return (file: file, url: null);
      final url = await _presignedUrl(clipId,
          refresh: refresh, serverRecordingId: src.serverId);
      return (file: null, url: url);
    }
    final f = ref.read(favoriteClipRepositoryProvider).getLocalFile(clipId);
    if (f != null) return (file: f, url: null);
    final url = await _presignedUrl(clipId, refresh: refresh);
    return (file: null, url: url);
  }

  Future<void> _save() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _downloading = true;
    });
    final clipId = _currentClipId; // 진행 중 클립 전환에도 대상 고정
    final messenger = ScaffoldMessenger.of(context);
    try {
      final src = await _source(clipId);
      await ref.read(videoExportServiceProvider).saveToGallery(
            exportFileName(clipId),
            localFile: src.file,
            presignedUrl: src.url,
          );
      if (!mounted) return;
      setState(() => _downloading = false);
      // Figma 1106:3584 — 완료만 토스트. 실패는 아래 별도 스낵바(완료 오인 금지).
      showClipToast(context, text: 'clip_download_done'.tr());
    } catch (_) {
      messenger.showSnackBar(SnackBar(content: Text('clip_save_failed'.tr())));
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _downloading = false;
        });
      }
    }
  }

  Future<void> _share() async {
    if (_busy) return;
    setState(() => _busy = true);
    final clipId = _currentClipId;
    try {
      final src = await _source(clipId);
      await ref.read(videoExportServiceProvider).share(
            exportFileName(clipId),
            localFile: src.file,
            presignedUrl: src.url,
          );
    } catch (_) {
      // 공유 취소/실패는 조용히 무시
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _toggleFavorite(MotionClip? clip) {
    toggleClipBookmark(context, ref, _currentClipId, canAdd: clip != null);
  }

  void _editMemo() {
    final owner = ref.read(clipMemoAccountProvider);
    if (owner == null) return;
    showClipMemoEditor(context, key: (ownerId: owner, clipId: _currentClipId));
  }

  void _hideCurrentClip() {
    if (_playlist.isEmpty) return;
    if (_currentEntry.isRecording) {
      unawaited(_deleteRecording(_currentClipId));
      return;
    }
    final owner = ref.read(clipVisibilityAccountProvider);
    if (owner == null) return;
    showClipHideDialog(context, ownerId: owner, clipId: _currentClipId);
  }

  /// 직접 녹화 삭제 — 확인 뒤 대기열에 맡기고(메모도 함께 지운다) 재생목록에서
  /// 뺀다. 마지막 항목이었으면 화면을 닫는다.
  Future<void> _deleteRecording(String key) async {
    if (!await confirmLiveRecordingDelete(context) || !mounted) return;
    final item = ref.read(recordingItemByKeyProvider(key));
    if (item != null) {
      // 서버에만 있는 녹화는 서버 DELETE 결과를 기다린다(다시 지울 자리가
      // 폰에 없다). 실패하면 재생목록에 남긴다.
      final ok = await ref.read(recordingItemDeleterProvider)(item);
      if (!mounted) return;
      if (!ok) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('live_recording_delete_failed'.tr())));
        return;
      }
    }
    if (!_playlist.contains(key)) return;
    if (_playlist.length == 1) {
      await _controller?.pause();
      if (mounted) context.pop();
      return;
    }
    _applyHiddenClips({key});
  }

  void _applyHiddenClips(Set<String> hiddenIds) {
    if (!mounted || _playlist.isEmpty) return;
    final current = _currentClipId;
    final oldIndex = _index;
    final visible = _playlist
        .where((id) => !hiddenIds.contains(id))
        .toList(growable: false);
    if (visible.length == _playlist.length) return;
    _urlCache.removeWhere((id, _) => hiddenIds.contains(id));
    _playlist = visible;
    _index = visible.contains(current)
        ? visible.indexOf(current)
        : math.min(oldIndex, math.max(0, visible.length - 1));
    if (visible.isEmpty) {
      _loadSeq++;
      final controller = _controller;
      controller?.removeListener(_onTick);
      _controller = null;
      _initialized = false;
      _isPlaying = false;
      unawaited(controller?.dispose());
      if (_hasMore) unawaited(_loadMoreFeedPlaylist());
      return;
    }
    _setFilmstripPreview(_index);
    _centerFilmstrip(_index, animate: false);
    _loadMoreIfNearEnd(_index);
    if (current != _currentClipId) {
      _autoAdvanced = false;
      unawaited(_load());
    }
  }

  @override
  Widget build(BuildContext context) {
    final glass = context.glass;
    // 카메라 탭에서 열었으면 다음 페이지에 끼울 직접 녹화 목록을 살려 둔다.
    if (widget.source == ClipPlaybackSource.feed) {
      ref.watch(recordingLibraryProvider);
    }
    ref.watch(playerPlaylistProvider(_playlistSeed));
    ref.watch(playerIndexProvider(_playlistSeed));
    // 방향·조작부 표시는 아래 로딩·빈 목록 분기보다 먼저 구독한다. 앱 복귀(회전
    // 때도 온다) 뒤 숨김 목록을 다시 불러오는 한 프레임만 구독이 빠져도
    // autoDispose로 폐기돼 가로가 세로로 되돌아갔다(2026-11-04 실측).
    final landscape = ref.watch(playerOrientationProvider(_orientationKey));
    final controlsVisible =
        ref.watch(playerControlsVisibleProvider(_orientationKey));
    final visibility = ref.watch(currentClipVisibilityProvider);
    ref.listen(currentClipVisibilityProvider.select((value) => value.hiddenIds),
        (_, hidden) {
      WidgetsBinding.instance
          .addPostFrameCallback((_) => _applyHiddenClips(hidden));
    });
    ref.listen(clipVisibilityAccountProvider, (previous, next) {
      if (previous != null && previous != next) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _applyHiddenClips(_playlist.toSet());
        });
      }
    });
    if (visibility.loading) {
      return const Scaffold(
          body: Center(
              child: SkeletonLoading(width: double.infinity, height: 224)));
    }
    if (_playlist.isEmpty) {
      return Scaffold(
          body: SafeArea(
              child: Column(children: [
        CrecamDetailTopBar(closeButton: true),
        Expanded(
            child: Center(
                child: ref.watch(playerPlaylistLoadingProvider(_orientationKey))
                    ? const SkeletonLoading(width: double.infinity, height: 224)
                    : Text('clip_hide_empty'.tr()))),
      ])));
    }
    if (visibility.hiddenIds.contains(_currentClipId)) {
      WidgetsBinding.instance
          .addPostFrameCallback((_) => _applyHiddenClips(visibility.hiddenIds));
      return const Scaffold(body: SizedBox.shrink());
    }
    final currentId = _currentClipId;
    final MotionClip? clip;
    final bool isFav;
    final DateTime? startedAt;
    switch (_currentEntry) {
      case RecordingEntry() || ServerRecordingEntry():
        // 직접 녹화는 보관함에만 있다 — 북마크는 늘 켜진 모양.
        clip = null;
        isFav = true;
        startedAt = ref.watch(recordingItemByKeyProvider(currentId))?.startedAt;
      case ClipEntry():
        clip = ref.watch(motionClipProvider(currentId)).valueOrNull;
        final owner = ref.watch(currentUserProvider)?.id;
        final bookmark = owner == null
            ? null
            : ref.watch(bookmarkControllerProvider(
                (ownerId: owner, clipId: currentId)));
        isFav = bookmark?.desired ??
            ref.watch(isFavoriteProvider(currentId)) ??
            false;
        // 온라인은 clip 메타, 오프라인 즐겨찾기는 로컬 메타에서 시각을 얻는다.
        startedAt = clip?.startedAt ??
            ref.watch(favoriteClipMetaProvider(currentId))?.startedAt;
    }

    if (landscape) {
      // Figma 941:1928 / 1081:6895 — 영상 위 overlay chrome. 여백 좌우 48·
      // 상 24·하 20은 SafeArea 최소값(노치 기기는 더 큰 쪽을 쓴다).
      return Scaffold(
          // 영상 좌우 바탕은 라이브 가로와 같은 회색(2026-10-21 사용자 결정 —
          // Figma 941:1928은 흰 바탕이지만 모든 가로 화면을 회색으로 통일).
          backgroundColor: AppTheme.landscapeBackdrop,
          body: Stack(fit: StackFit.expand, children: [
            _videoArea(glass, BoxConstraints.tight(MediaQuery.sizeOf(context)),
                fill: true),
            if (controlsVisible) ...[
              Positioned(
                  left: 0,
                  right: 0,
                  bottom: 0,
                  height: 156,
                  child: IgnorePointer(
                      child: DecoratedBox(
                          decoration: BoxDecoration(
                              gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  // 조작부를 읽히게 까는 바닥 흐림(Figma
                                  // Rectangle 113) — 바탕과 같은 회색.
                                  colors: [
                        AppTheme.landscapeBackdrop.withValues(alpha: 0),
                        AppTheme.landscapeBackdrop.withValues(alpha: 0.9),
                      ]))))),
              SafeArea(
                  minimum: const EdgeInsets.fromLTRB(48, 24, 48, 20),
                  child: Stack(children: [
                    Positioned(
                        left: 0,
                        right: 0,
                        top: 0,
                        child: Center(child: _datePill(glass, startedAt))),
                    Positioned(
                        left: 0,
                        top: 0,
                        child: _circleButton(
                            key: const Key('player_landscape_close'),
                            asset: FigmaIcons.close,
                            tooltip: MaterialLocalizations.of(context)
                                .closeButtonTooltip,
                            onTap: () => context.pop())),
                    Positioned(
                        right: 0,
                        top: 0,
                        child: _landscapeActions(glass, clip, isFav)),
                    Positioned(
                        left: 0,
                        right: 0,
                        bottom: 0,
                        child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              SizedBox(
                                  height: 16,
                                  child: VideoSeekBar(
                                      controller:
                                          _initialized ? _controller : null,
                                      onSeek: _seekTo,
                                      figma: FigmaSeekBar.landscape)),
                              const SizedBox(height: 4),
                              _controlRow(glass, padded: false),
                              const SizedBox(height: 4),
                              if (_playlist.length > 1)
                                Align(
                                    alignment: Alignment.centerLeft,
                                    child: LayoutBuilder(
                                        builder: (context, c) => SizedBox(
                                            width: math.min(510, c.maxWidth),
                                            child: _thumbnailStrip()))),
                              if (ref.watch(
                                  playerPlaylistErrorProvider(_orientationKey)))
                                _playlistRetry(),
                            ])),
                  ])),
            ],
            if (_downloading) const _DownloadOverlay(),
          ]));
    }
    return Scaffold(
        body: Stack(fit: StackFit.expand, children: [
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        CrecamDetailHeaderArea(child: _topBar(glass, startedAt)),
        Expanded(
            child: SafeArea(
                top: false,
                child: LayoutBuilder(
                    builder: (context, outer) => Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            SizedBox(
                                height: math.min(84, outer.maxHeight * 0.13)),
                            _videoArea(glass, outer),
                            SizedBox(
                                height: 16,
                                child: VideoSeekBar(
                                    onSeek: _seekTo,
                                    controller:
                                        _initialized ? _controller : null,
                                    figma: FigmaSeekBar.portrait)),
                            Visibility(
                                visible: controlsVisible,
                                maintainSize: true,
                                maintainState: true,
                                maintainAnimation: true,
                                child: _controlRow(glass)),
                            const Spacer(),
                            _navigationActions(glass, clip, isFav),
                            if (_playlist.length > 1) ...[
                              const SizedBox(height: 12),
                              _thumbnailStrip()
                            ],
                            if (ref.watch(
                                playerPlaylistErrorProvider(_orientationKey)))
                              _playlistRetry(),
                            // Figma 941:1834 — 스트립 하단 y764, 홈 인디케이터 위 54
                            // (본문 712 기준 7.6%). 작은 화면(320×568)은 비율로
                            // 줄여 11px overflow를 막는다(회귀 2026-09-16).
                            SizedBox(
                                height: math.min(54, outer.maxHeight * 0.076)),
                          ],
                        )))),
      ]),
      if (_downloading) const _DownloadOverlay(),
    ]));
  }

  Widget _navigationActions(GlassPalette glass, MotionClip? clip, bool isFav,
      {bool showArrows = true}) {
    final hasNavigation = showArrows && _playlist.length > 1;
    // Use this row's actual constraints: split views and rotation can narrow
    // its layout independently of the enclosing MediaQuery viewport.
    return LayoutBuilder(builder: (context, constraints) {
      final arrowGap = ((constraints.maxWidth - 312) / 2).clamp(0.0, 24.0);
      return Align(
        alignment: Alignment.center,
        child: Row(
            key: ClipPlaylistPlayerScreen.navigationActionsKey,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (hasNavigation) ...[
                if (_index > 0)
                  _navArrow(
                    key: ClipPlaylistPlayerScreen.prevArrowKey,
                    asset: FigmaIcons.arrowPrevious,
                    tooltip:
                        MaterialLocalizations.of(context).previousPageTooltip,
                    onTap: () => _go(-1),
                  )
                else
                  const SizedBox.square(dimension: 48),
                SizedBox(width: arrowGap),
              ],
              Column(mainAxisSize: MainAxisSize.min, children: [
                _actionPill(glass, clip, isFav),
                if (ref.watch(currentUserProvider)?.id case final owner?)
                  if (_currentEntry is ClipEntry &&
                      ref
                              .watch(bookmarkControllerProvider(
                                  (ownerId: owner, clipId: _currentClipId)))
                              .error !=
                          null)
                    TextButton(
                        onPressed: () => ref
                            .read(bookmarkControllerProvider(
                                    (ownerId: owner, clipId: _currentClipId))
                                .notifier)
                            .retry(),
                        child: Text('retry'.tr())),
              ]),
              if (hasNavigation) ...[
                SizedBox(width: arrowGap),
                if (_index < _playlist.length - 1)
                  _navArrow(
                    key: ClipPlaylistPlayerScreen.nextArrowKey,
                    asset: FigmaIcons.arrowNext,
                    tooltip: MaterialLocalizations.of(context).nextPageTooltip,
                    onTap: () => _go(1),
                  )
                else
                  const SizedBox.square(dimension: 48),
              ],
            ]),
      );
    });
  }

  Widget _navArrow({
    required Key key,
    required String asset,
    required String tooltip,
    required VoidCallback onTap,
  }) =>
      Tooltip(
        message: tooltip,
        child: SizedBox.square(
          key: key,
          dimension: 48,
          child: Material(
            color: context.glass.surfaceTint,
            shape: const CircleBorder(),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: onTap,
              child: Center(
                child: FigmaIcon.tinted(
                  asset,
                  size: 24,
                  color: context.glass.textSecondary,
                ),
              ),
            ),
          ),
        ),
      );

  Widget _playlistRetry() => TextButton(
      onPressed: _loadMoreFeedPlaylist,
      child: Text('crecam_playlist_retry'.tr()));

  Widget _thumbnailStrip() => Semantics(
        key: ClipPlaylistPlayerScreen.counterKey,
        label:
            '${_index + 1} / ${_playlist.length}${(_hasMore || ref.watch(playerPlaylistLoadingProvider(_orientationKey)) || ref.watch(playerPlaylistErrorProvider(_orientationKey))) ? '+' : ''}',
        child: ClipFilmstrip(
          listKey: ClipPlaylistPlayerScreen.paginationKey,
          controller: _filmstripController,
          clipIds: _playlist,
          cameraId: widget.cameraId ?? '',
          previewIndex:
              ref.watch(playerFilmstripPreviewIndexProvider(_filmstripSeed)),
          onPreviewChanged: _previewFilmstrip,
          onSettled: (index) => unawaited(_settleFilmstrip(index)),
          onSelected: _selectClip,
          fadeColor: ref.watch(playerOrientationProvider(_orientationKey))
              ? AppTheme.landscapeBackdrop
              : null,
        ),
      );

  Widget _topBar(GlassPalette glass, DateTime? startedAt) {
    // 공용 상단바(마진 12·back 44) + 중앙 2줄(날짜/시각 — Figma 668:743,
    // 행간 19/17px 고정: 기본 행간이면 44를 넘친다. 시뮬 실측 리뷰 이력).
    //
    // 접근성(2026-09-07 A8): 시스템 글자 확대에서 2줄이 44pt 바를 넘치므로
    // 이 바만 스케일을 1.2로 클램프한다(19×1.2 + 17×1.2 = 43.2 < 44).
    // 날짜·시각은 본문이 아니라 크롬이라 클램프가 관례에 맞다.
    return CrecamDetailTopBar(
      closeButton: true,
      trailing: SizedBox.square(
          dimension: 44,
          child: IconButton(
              key: const Key('clip_hide_button'),
              padding: EdgeInsets.zero,
              tooltip: _trashTooltip,
              onPressed: _hideCurrentClip,
              // 44 프레임 export(글리프 17×19 가운데) — 예약 목록과 같은 파일이라
              // 같은 44로 그린다. 24로 그리면 글리프가 11pt로 쪼그라든다.
              icon: FigmaIcon.tinted(FigmaIcons.trash,
                  size: 44, color: glass.textPrimary))),
      titleWidget: startedAt == null
          ? null
          : MediaQuery.withClampedTextScaling(
              maxScaleFactor: 1.2,
              // Figma 1689:5774 — 날짜 y64(19) → 2 → 시각 y85(17). 글자를 키워
              // 44를 넘으면 그만큼만 줄인다.
              child: FittedBox(
                  key: const Key('player_header_date'),
                  fit: BoxFit.scaleDown,
                  child: Padding(
                      padding: const EdgeInsets.only(bottom: 2),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            DateFormat(_kDateFormat)
                                .format(startedAt.toLocal()),
                            style: TextStyle(
                              fontFamily: 'Pretendard',
                              fontSize: 16,
                              // Figma 668:764 — Bold + #1E1E1E (2026-09-07 재대조).
                              fontWeight: FontWeight.w700,
                              letterSpacing: -0.32, // 16 × -2%
                              height: 19 / 16,
                              color: glass.textPrimary,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            formatAmPmTime(startedAt.toLocal()),
                            style: TextStyle(
                              fontFamily: 'Pretendard',
                              fontSize: 14,
                              // Figma Final Design 세로 플레이어(941:1834 외 5곳) — SemiBold
                              // #626262. 옛 시안 668:765의 #545454에서 바뀌었다(2026-10-20 대조).
                              fontWeight: FontWeight.w600,
                              letterSpacing: -0.28, // 14 × -2%
                              height: 17 / 14,
                              color: glass.bodySecondary,
                            ),
                          ),
                        ],
                      ))),
            ),
    );
  }

  /// 휴지통 뜻 — 움직임 영상은 숨기기, 직접 녹화는 삭제.
  String get _trashTooltip => (_currentEntry.isRecording
          ? 'live_recording_delete_confirm'
          : 'clip_hide_action')
      .tr();

  /// 두 번 탭의 두 번째 누름 위치 — 빌드 사이에도 남도록 상태에 둔다(그 사이
  /// 다시 그려지면 지역 변수는 사라져 왼쪽 탭이 +10초로 갔다).
  Offset? _doubleTapAt;

  Widget _videoArea(GlassPalette glass, BoxConstraints outer,
      {bool fill = false}) {
    final ar = _initialized ? _controller?.value.aspectRatio ?? 16 / 9 : 16 / 9;
    final ratio = ar.isFinite && ar > 0 ? ar : 16 / 9;
    final height = fill
        ? outer.maxHeight
        : math.min(
            outer.maxWidth / ratio, math.max(80.0, outer.maxHeight - 260));
    void toggleControls() {
      final provider = playerControlsVisibleProvider(_orientationKey);
      ref.read(provider.notifier).state = !ref.read(provider);
    }

    // 두 손가락 확대(2026-11-19). 좌우 넘기기는 확대 면이 1배일 때만 받는다 —
    // 바깥 가로 드래그가 있으면 두 손가락 확대를 빼앗긴다. 탭·두 번 탭은 확대와
    // 상관없이 화면 기준 왼쪽/오른쪽 절반으로 판정한다.
    return SizedBox(
        height: height,
        child: LayoutBuilder(builder: (context, box) {
          return Stack(fit: StackFit.expand, children: [
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _initialized ? toggleControls : null,
              onDoubleTapDown:
                  _initialized ? (d) => _doubleTapAt = d.localPosition : null,
              onDoubleTap: _initialized
                  ? () {
                      final left =
                          (_doubleTapAt?.dx ?? box.maxWidth) < box.maxWidth / 2;
                      _seekBy(Duration(seconds: left ? -10 : 10));
                    }
                  : null,
              child: PinchZoomView(
                  key: ValueKey(
                      'player_zoom_${_currentEntry.key}_${fill ? 'l' : 'p'}'),
                  onSwipe: _go,
                  child: _video(glass)),
            ),
            if (ref.watch(_seekFeedbackProvider(_orientationKey))
                case final seconds?)
              IgnorePointer(
                  child: Align(
                      alignment: Alignment(seconds < 0 ? -0.5 : 0.5, 0),
                      child: _SeekFeedbackChip(seconds: seconds))),
          ]);
        }));
  }

  Widget _video(GlassPalette glass) {
    if (_error != null) {
      return Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.error_outline,
              size: 40, color: Theme.of(context).colorScheme.error),
          const SizedBox(height: 8),
          Text(
              (_currentEntry.isRecording
                      ? 'live_recording_load_failed'
                      : 'error_generic')
                  .tr(),
              style: TextStyle(fontSize: 14, color: glass.textSecondary)),
          const SizedBox(height: 8),
          TextButton(
            onPressed: () => _load(isRetry: true),
            child: Text('retry'.tr()),
          ),
        ],
      );
    }
    if (!_initialized || _controller == null) {
      return const SkeletonLoading(
          width: double.infinity, height: double.infinity, borderRadius: 0);
    }
    // cover — 박스 세로가 잘렸을 때(세로 영상이 maxH에 걸림) 가로를 유지한
    // 채 상하만 크롭. 박스 비율 = 영상 비율이면 크롭 없이 정확히 맞는다.
    final size = _controller!.value.size;
    if (size.width <= 0 || size.height <= 0) {
      return KeepScreenOnWhilePlaying(
          controller: _controller!, child: VideoPlayer(_controller!));
    }
    return FittedBox(
      fit: BoxFit.contain,
      clipBehavior: Clip.hardEdge,
      child: SizedBox(
        width: size.width,
        height: size.height,
        child: KeepScreenOnWhilePlaying(
            controller: _controller!, child: VideoPlayer(_controller!)),
      ),
    );
  }

  /// Figma "배속 버튼 수정 261103"(1689:5771) — 높이 36, 왼쪽 재생 원 36 + 8 +
  /// 시간 알약, 오른쪽 배속 알약 81 + 8 + 확대 원 36. 모두 회색 면(#F4F4F4)
  /// 위라 가로에서도 진한 글자. 세로는 좌우 16 안쪽, 가로는 SafeArea 여백 그대로.
  ///
  /// 시간 알약은 나머지 고정 폭(재생 36·8·간격 8·배속 81·8·확대 36 = 177)을 뺀
  /// 만큼까지만 넓어지고, 넘치면 글자를 줄인다 — 작은 화면에서 휴대폰 글자를
  /// 키우면 배속·확대 버튼이 밀려나던 문제(리뷰 2026-11-04).
  Widget _controlRow(GlassPalette glass, {bool padded = true}) {
    final speed = ref.watch(playerSpeedProvider);
    final landscape = ref.watch(playerOrientationProvider(_orientationKey));
    final controller = _controller;
    final fg = glass.textPrimary;
    return Padding(
        padding: EdgeInsets.symmetric(horizontal: padded ? 16 : 0),
        child: SizedBox(
            height: 36,
            child: LayoutBuilder(
                builder: (context, constraints) => Row(children: [
                      _roundButton36(glass,
                          key: const Key('player_play_pause'),
                          onTap: _togglePlay,
                          child: FigmaIcon.tinted(
                              _isPlaying ? FigmaIcons.pause : FigmaIcons.play,
                              size: 36,
                              color: fg)),
                      const SizedBox(width: 8),
                      if (controller != null)
                        _timePill(glass, controller,
                            maxWidth: math.max(0, constraints.maxWidth - 177)),
                      if (_startedMidway)
                        Flexible(
                            child: Padding(
                                padding:
                                    EdgeInsets.only(left: landscape ? 8 : 0),
                                child: TextButton(
                                    key: ClipPlaylistPlayerScreen.fromStartKey,
                                    onPressed: _restartFromZero,
                                    // 가로는 회색 바탕 위라 다른 조작부처럼 회색 알약에
                                    // 진한 글자(남색 글자는 대비 약 2:1, 리뷰 2026-11-04).
                                    style: landscape
                                        ? TextButton.styleFrom(
                                            backgroundColor: glass.surfaceTint,
                                            foregroundColor: glass.textPrimary,
                                            minimumSize: const Size(0, 36),
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 12),
                                            shape: RoundedRectangleBorder(
                                                borderRadius:
                                                    BorderRadius.circular(16)))
                                        : null,
                                    child: Text('crecam_player_from_start'.tr(),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis)))),
                      const Spacer(),
                      _speedPill(glass, speed),
                      const SizedBox(width: 8),
                      Tooltip(
                          message: (landscape
                                  ? 'player_portrait'
                                  : 'player_landscape')
                              .tr(),
                          child: _roundButton36(glass,
                              key: const Key('player_orientation'),
                              onTap: () => ref
                                  .read(
                                      playerOrientationProvider(_orientationKey)
                                          .notifier)
                                  .toggle(),
                              // 세로=zoom_out_map(expand), 가로=zoom_in_map(축소).
                              child: FigmaIcon.tinted(
                                  landscape
                                      ? FigmaIcons.zoomInMap
                                      : FigmaIcons.expand,
                                  color: fg,
                                  size: 36))),
                    ]))));
  }

  /// 회색 시간 알약 — 글자에 맞춰 줄어들고, [maxWidth]를 넘으면 글자를 줄인다.
  Widget _timePill(GlassPalette glass, VideoPlayerController controller,
      {required double maxWidth}) {
    String time(Duration value) =>
        '${value.inMinutes}:${(value.inSeconds % 60).toString().padLeft(2, '0')}';
    return Container(
        key: const Key('player_time_pill'),
        height: 36,
        constraints: BoxConstraints(maxWidth: maxWidth),
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: BoxDecoration(
            color: glass.surfaceTint, borderRadius: BorderRadius.circular(16)),
        child: Center(
            widthFactor: 1,
            child: FittedBox(
                fit: BoxFit.scaleDown,
                child: ValueListenableBuilder(
                    valueListenable: controller,
                    builder: (context, value, _) => Text(
                        '${time(value.position)} / ${time(value.duration)}',
                        maxLines: 1,
                        style: TextStyle(
                            fontFamily: 'Pretendard',
                            fontSize: 14,
                            height: 16.70703125 / 14,
                            fontWeight: FontWeight.w600,
                            letterSpacing: -0.28,
                            color: glass.textSecondary))))));
  }

  /// 다음 배속으로. 누르는 순간의 값을 읽는다 — build 때 잡아 둔 값을 쓰면
  /// 다시 그려지기 전 연타가 같은 단계로 합쳐진다(리뷰 2026-11-04).
  void _cycleSpeed() {
    final next = nextPlayerSpeed(ref.read(playerSpeedProvider));
    ref.read(playerSpeedProvider.notifier).set(next);
    _controller?.setPlaybackSpeed(next);
  }

  /// 회색 원 36(r18) 버튼 — 재생/일시정지·확대/축소.
  Widget _roundButton36(GlassPalette glass,
          {required Key key,
          required VoidCallback onTap,
          required Widget child}) =>
      SizedBox.square(
          key: key,
          dimension: 36,
          child: Material(
              color: glass.surfaceTint,
              shape: const CircleBorder(),
              clipBehavior: Clip.antiAlias,
              child: InkWell(onTap: onTap, child: Center(child: child))));

  /// 배속 알약 81×36 r16 — 속도계 28 @(12,4) + 글자 윤곽 왼쪽 45·세로 가운데
  /// (Figma 1689:5535). 2x → 3x → 4x → 1x → 2x, 바꾸면 기억한다.
  /// 글자는 그림이라 휴대폰 글자 크기와 무관하게 81 안에 머문다.
  Widget _speedPill(GlassPalette glass, double speed) {
    final label = FigmaIcons.speedLabelSize(speed);
    return Semantics(
        button: true,
        label: 'player_speed_label'.tr(args: [speed.round().toString()]),
        // 아래 InkWell의 누르기 동작은 excludeSemantics로 함께 빠지므로 여기서
        // 다시 건다 — 없으면 TalkBack 두 번 탭이 아무 일도 안 한다.
        onTap: _cycleSpeed,
        excludeSemantics: true,
        child: SizedBox(
            key: const Key('player_speed'),
            width: 81,
            height: 36,
            child: Material(
                color: glass.surfaceTint,
                borderRadius: BorderRadius.circular(16),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                    onTap: _cycleSpeed,
                    child: Stack(children: [
                      Positioned(
                          left: 12,
                          top: 4,
                          child: FigmaIcon.tinted(FigmaIcons.speedGauge,
                              color: glass.textPrimary, size: 28)),
                      Positioned(
                          left: 45,
                          top: (36 - label.height) / 2,
                          child: FigmaIcon.tinted(FigmaIcons.speedLabel(speed),
                              color: glass.textPrimary,
                              size: label.width,
                              height: label.height)),
                    ])))));
  }

  /// 가로 상단 가운데 날짜 알약 (Figma 941:1928 Frame 145 — 130×48 r24).
  Widget _datePill(GlassPalette glass, DateTime? startedAt) {
    if (startedAt == null) return const SizedBox.shrink();
    return Container(
        key: const Key('player_landscape_date'),
        width: 130,
        height: 48,
        decoration: BoxDecoration(
            color: glass.surfaceTint, borderRadius: BorderRadius.circular(24)),
        child: MediaQuery.withClampedTextScaling(
            maxScaleFactor: 1.2,
            child:
                Column(mainAxisAlignment: MainAxisAlignment.center, children: [
              Text(DateFormat(_kDateFormat).format(startedAt.toLocal()),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontFamily: 'Pretendard',
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.32,
                      height: 19 / 16,
                      color: glass.textPrimary)),
              const SizedBox(height: 2),
              Text(formatAmPmTime(startedAt.toLocal()),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontFamily: 'Pretendard',
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      letterSpacing: -0.28,
                      height: 17 / 14,
                      // Figma 1689:5647 — 세로 머리글과 같은 #626262.
                      color: glass.bodySecondary)),
            ])));
  }

  /// 가로 44 원형 버튼 (Figma Button/Enabled — #F4F4F4 r22, 그림 24).
  Widget _circleButton(
          {required Key key,
          required String asset,
          required String tooltip,
          required VoidCallback onTap}) =>
      Tooltip(
          message: tooltip,
          child: SizedBox.square(
              key: key,
              dimension: 44,
              child: Material(
                  color: context.glass.surfaceTint,
                  shape: const CircleBorder(),
                  child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: onTap,
                      child: Center(
                          child: FigmaIcon.tinted(asset,
                              size: 24,
                              color: context.glass.textSecondary))))));

  /// 가로 우상단 알약 (Figma Frame 135 — 276×48 r24): 삭제 44 + 12 +
  /// 다운로드·공유·메모·북마크 44 동작면(간격 8).
  Widget _landscapeActions(GlassPalette glass, MotionClip? clip, bool isFav) {
    return Container(
        key: ClipPlaylistPlayerScreen.actionPillKey,
        width: 276,
        height: 48,
        decoration: BoxDecoration(
            color: glass.surfaceTint, borderRadius: BorderRadius.circular(24)),
        child: Row(children: [
          const SizedBox(width: 12),
          SizedBox.square(
              dimension: 44,
              child: IconButton(
                  key: const Key('clip_hide_button'),
                  padding: EdgeInsets.zero,
                  tooltip: _trashTooltip,
                  onPressed: _hideCurrentClip,
                  icon: FigmaIcon.tinted(FigmaIcons.trash,
                      size: 44, color: glass.textPrimary))),
          const SizedBox(width: 12),
          ..._actionButtons(glass, clip, isFav),
        ]));
  }

  /// 다운로드 → 공유 → 메모 → 북마크 (Figma 941:1834 순서), 44 동작면·간격 8.
  List<Widget> _actionButtons(
      GlassPalette glass, MotionClip? clip, bool isFav) {
    final color = glass.textPrimary;
    // 이 줄의 아이콘은 전부 36 프레임 export다. 프레임에 디자인이 정한 여백이
    // 들어 있어서 다른 크기로 그리면 글리프만 확대·축소된다 — 다른 프레임의
    // 에셋을 여기 넣으려면 그 크기로 그려야 한다(`player_icon_frame_test`).
    Widget action(String asset, String tooltip, VoidCallback? onTap,
        {Key? key}) {
      return SizedBox(
        key: key,
        width: 44,
        height: 44,
        child: IconButton(
          padding: EdgeInsets.zero,
          iconSize: 24,
          icon: FigmaIcon.tinted(asset,
              color: onTap == null ? glass.textTertiary : color, size: 36),
          tooltip: tooltip,
          onPressed: onTap,
        ),
      );
    }

    return [
      action(FigmaIcons.download, 'clip_save'.tr(), _busy ? null : _save),
      const SizedBox(width: 8),
      action(FigmaIcons.share, 'clip_share'.tr(), _busy ? null : _share),
      const SizedBox(width: 8),
      // 메모 있을때는 채워진 아이콘(Figma 시트, 2026-09-21).
      action(_hasMemo ? FigmaIcons.memoFilled : FigmaIcons.memo,
          (_hasMemo ? 'clip_memo_edit' : 'clip_memo_add').tr(), _editMemo),
      const SizedBox(width: 8),
      // 북마크도 메모처럼 외곽선/채움으로 가른다(2026-09-21 사용자 지시).
      // 두 에셋이 같은 36 프레임이라 frame·tint를 따로 줄 필요가 없다.
      if (_currentEntry.isRecording)
        // 직접 녹화는 보관함에만 있어 해제 대상이 아니다(삭제는 휴지통) —
        // 켜진 모양만, 누름 효과 없이 둔다(2026-10-21 사용자 결정).
        Tooltip(
            message: 'live_recording_bookmarked'.tr(),
            child: SizedBox.square(
                key: ClipPlaylistPlayerScreen.bookmarkKey,
                dimension: 44,
                child: Center(
                    child: FigmaIcon.tinted(FigmaIcons.bookmarkFilled,
                        color: color, size: 36))))
      else
        action(
            isFav ? FigmaIcons.bookmarkFilled : FigmaIcons.bookmark,
            (isFav ? 'clip_favorite_remove' : 'clip_favorite_add').tr(),
            () => _toggleFavorite(clip),
            key: ClipPlaylistPlayerScreen.bookmarkKey),
    ];
  }

  /// 이 클립에 메모가 있는가 — 아이콘을 외곽선/채움으로 가른다.
  bool get _hasMemo {
    // 메모는 자기 계정 축을 따로 갖고 있다([clipMemoAccountProvider]) —
    // 북마크·숨김과 달리 Supabase를 타지 않는 로컬 저장이다.
    final owner = ref.watch(clipMemoAccountProvider);
    if (owner == null) return false;
    return ref
            .watch(clipMemoProvider((ownerId: owner, clipId: _currentClipId)))
            .valueOrNull !=
        null;
  }

  Widget _actionPill(GlassPalette glass, MotionClip? clip, bool isFav) {
    return Container(
      key: ClipPlaylistPlayerScreen.actionPillKey,
      width: 216,
      height: 48,
      decoration: BoxDecoration(
        color: glass.surfaceTint,
        borderRadius: BorderRadius.circular(24),
      ),
      // Figma 941:1834 — 좌우 패딩 8, 44pt 동작면 사이 간격 8.
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: _actionButtons(glass, clip, isFav),
      ),
    );
  }
}

/// 더블탭 ±10초 피드백 칩 (Figma 941:1928 Toast_V — 77×34 r24 #1E1E1E,
/// 안쪽 8, 문구 14/600 #FAFAFA + 4 + fast_forward 26). 되감기는 같은
/// 글리프를 좌우 반전해 문구 앞에 둔다(원본에 fast_rewind export 없음).
class _SeekFeedbackChip extends StatelessWidget {
  const _SeekFeedbackChip({required this.seconds});
  final int seconds;

  @override
  Widget build(BuildContext context) {
    final glass = context.glass;
    final forward = seconds > 0;
    final label = Text('${forward ? '+' : '-'}${seconds.abs()}s',
        style: TextStyle(
            fontFamily: 'Pretendard',
            fontSize: 14,
            height: 16.70703125 / 14,
            fontWeight: FontWeight.w600,
            letterSpacing: -0.28,
            color: glass.buttonForeground));
    final glyph = Transform.flip(
        flipX: !forward,
        child: FigmaIcon.tinted(FigmaIcons.fastForward,
            size: 26, color: glass.buttonForeground));
    return Container(
        key: const Key('player_seek_feedback'),
        height: 34,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        decoration: BoxDecoration(
            color: glass.textPrimary, borderRadius: BorderRadius.circular(24)),
        // alignment를 주면 Container가 가로로 늘어나 Align 위치가 무의미해진다.
        child: Center(
            widthFactor: 1,
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              if (forward) ...[
                label,
                const SizedBox(width: 4),
                glyph
              ] else ...[
                glyph,
                const SizedBox(width: 4),
                label
              ],
            ])));
  }
}

/// 기기 저장 진행 화면 (Figma 1106:3659) — 흰 dim이 화면 전체 입력을 막고,
/// 가운데 62 원호 스피너 + 12 + '영상 다운로드 중' 18/600 #3C3C3C.
/// 실제 진행률은 제공되지 않으므로 퍼센트를 꾸미지 않는다. 진행 중에는 닫기까지
/// 가려진다(짧은 저장이며 취소 계약이 없다).
class _DownloadOverlay extends StatelessWidget {
  const _DownloadOverlay();

  @override
  Widget build(BuildContext context) {
    final glass = context.glass;
    return Positioned.fill(
      key: const Key('player_download_overlay'),
      child: AbsorbPointer(
        child: ColoredBox(
          color: glass.wallpaper.withValues(alpha: 0.8),
          child: Center(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              ArcSpinner(
                  key: const Key('player_download_spinner'),
                  size: 62,
                  // Figma 1106:3659 원호 색 #B4AEAE(픽셀 실측, 2026-10-20).
                  color: glass.progressTrack),
              const SizedBox(height: 12),
              Text('clip_download_progress'.tr(),
                  style: TextStyle(
                      fontFamily: 'Pretendard',
                      fontSize: 18,
                      height: 28 / 18,
                      fontWeight: FontWeight.w600,
                      letterSpacing: -0.36,
                      color: glass.textSecondary)),
            ]),
          ),
        ),
      ),
    );
  }
}
