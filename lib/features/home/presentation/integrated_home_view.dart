import 'dart:async';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/router/router_top_path.dart';
import '../../../core/router/tab_branches.dart';
import '../../../core/theme/glass_palette.dart';
import '../../../shared/widgets/redesign_tab_header.dart';
import '../../my_cage/presentation/my_cage_providers.dart';
import '../../my_cage/presentation/webrtc_live_controller.dart';
import '../domain/home_card.dart';
import 'home_card_providers.dart';
import 'home_set_providers.dart';
import 'widgets/bulk_dock_sheet.dart';
import 'widgets/home_card_view.dart';
import 'widgets/home_filter_chips.dart';
import 'widgets/home_header_bar.dart';

/// 카드 홈(`/home`, 사육 모듈 2대 이상, Figma 2303:19441). 머리와 칩은 그대로 있고
/// 카드만 스크롤되며, 아래에 일괄 제어 시트가 떠 있다. 하단 탭바는 없다(R26).
///
/// 라이브는 **한 번에 하나**다(R8). 머리·칩과 시트에 가리지 않은 영역의 가운데에 온
/// 카드만, 스크롤이 멎고 [_settle]이 지난 뒤에 켠다. 바뀔 때는 앞 카드의 뷰를 트리에서
/// 빼고 연결을 내린 다음에 켠다. 화면이 가려지거나 앱이 내려가면 정하지 않는다.
class IntegratedHomeView extends ConsumerStatefulWidget {
  const IntegratedHomeView({super.key});

  @override
  ConsumerState<IntegratedHomeView> createState() => _IntegratedHomeViewState();
}

class _IntegratedHomeViewState extends ConsumerState<IntegratedHomeView> {
  /// 이만큼 머문 카드만 켠다 — 지나가는 카드마다 연결하지 않게.
  static const _settle = Duration(seconds: 1);
  static const _gap = 12.0;

  final _viewport = GlobalKey();
  final _dock = GlobalKey();
  final _cardKeys = <String, GlobalKey>{};
  final _dockHeight = ValueNotifier<double>(0);
  late final AppLifecycleListener _lifecycle;

  /// dispose에서는 ref를 못 쓴다 — 거기서도 연결을 내려야 한다.
  late ProviderContainer _container;
  GoRouter? _router;

  Timer? _timer;
  bool _shown = false;
  bool _foreground = true;
  bool _checkQueued = false;

  /// 켜기로 한 카드와 그 카메라. 화면에 붙은 것은 [liveCardIdProvider]다 — 앞의 것이
  /// 내려갈 때까지 한 프레임 늦다.
  String? _wantedId;
  String? _wantedCamera;

  /// 화면에 보인 적이 있는 카드 — 사진을 조회해도 된다.
  Set<String> _seen = const {};

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onStateChange: (s) {
      if (s == AppLifecycleState.paused) {
        // 연결은 컨트롤러가 스스로 내리고 다시 붙인다.
        _foreground = false;
        _timer?.cancel();
      } else if (s == AppLifecycleState.resumed && !_foreground) {
        _foreground = true;
        if (_shown) _returned();
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _container = ProviderScope.containerOf(context, listen: false);
    final router = GoRouter.maybeOf(context);
    if (!identical(router, _router)) {
      _router?.routerDelegate.removeListener(_onRoute);
      _router = router?..routerDelegate.addListener(_onRoute);
    }
    // 다른 화면이 위를 덮으면 꺼진다. 시트와 모달은 덮은 것이 아니다.
    final shown = TickerMode.of(context);
    if (shown == _shown) return;
    final first = !_shown && _seen.isEmpty;
    _shown = shown;
    _timer?.cancel();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _shown != shown) return;
      if (!shown) {
        _setLive(null);
      } else if (first) {
        _changed();
      } else {
        _returned();
      }
    });
  }

  @override
  void dispose() {
    _router?.routerDelegate.removeListener(_onRoute);
    _timer?.cancel();
    // 1대로 줄어 기존 홈으로 바뀌면 그쪽 라이브가 바로 켜진다.
    final live = _controllerOf(_wantedCamera);
    if (live != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _release(live));
    }
    _lifecycle.dispose();
    _dockHeight.dispose();
    super.dispose();
  }

  // ── 라이브 카드 ────────────────────────────────────────────────────────────

  /// 떠난 사이 새 영상이 생겼을 수 있다 — 지금 보이는 카드의 사진만 다시 읽는다.
  void _returned() {
    ref.invalidate(latestMotionClipProvider);
    _seen = _visibleCards();
    setState(() {});
    _changed();
  }

  /// 카드나 자리가 바뀌었다. 사진은 곧바로, 라이브는 [_settle] 뒤에 다시 정한다.
  void _changed() {
    _checkPhotos();
    _timer?.cancel();
    if (_shown && _foreground) _timer = Timer(_settle, _decide);
  }

  void _decide() {
    if (mounted) _setLive(_centerCard());
  }

  bool _onScroll(ScrollNotification n) {
    if (n is ScrollEndNotification) {
      _changed();
    } else if (n is ScrollStartNotification || n is ScrollUpdateNotification) {
      _timer?.cancel();
      _checkPhotos();
    }
    return false;
  }

  /// 앞 카드의 뷰가 트리에서 빠진 뒤 그 연결을 내리고, 그다음에 [id]를 켠다.
  void _setLive(String? id) {
    if (id == _wantedId) return;
    final before = _wantedCamera;
    _wantedId = id;
    _wantedCamera = id == null ? null : _cardOf(id)?.camera?.id;
    final live = ref.read(liveCardIdProvider.notifier);
    final old = _controllerOf(before);
    if (before == null) {
      _releaseOthers();
      live.state = id;
      return;
    }
    live.state = null;
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        // 그 사이 이 화면이 사라졌어도 내린다.
        _release(old);
        if (!mounted || _wantedId != id) return;
        _releaseOthers();
        live.state = id;
      })
      ..ensureVisualUpdate();
  }

  /// 다녀온 화면에서 보던 카메라가 유예 중일 수 있다 — 켜기 전에 내린다.
  void _releaseOthers() {
    if (_wantedCamera == null) return;
    for (final card in ref.read(homeCardsProvider).valueOrNull ??
        const <HomeCard>[]) {
      final id = card.camera?.id;
      if (id != _wantedCamera) _release(_controllerOf(id));
    }
  }

  /// 이미 있는 컨트롤러만. 새로 만들면 그 자체로 연결이 시작된다.
  WebRtcLiveController? _controllerOf(String? cameraId) {
    if (cameraId == null) return null;
    final provider = webrtcLiveControllerProvider(cameraId);
    return _container.exists(provider)
        ? _container.read(provider.notifier)
        : null;
  }

  /// 보는 화면이 없으면 유예 없이 내린다. 같은 카메라의 확대 라이브나 기존 홈이
  /// 이어받았으면 그대로 둔다.
  static void _release(WebRtcLiveController? live) {
    if (live != null && live.mounted) live.releaseIfHidden();
  }

  HomeCard? _cardOf(String id) => ref
      .read(visibleHomeCardsProvider)
      .where((c) => c.id == id)
      .firstOrNull;

  // ── 자리 ───────────────────────────────────────────────────────────────────

  static Rect? _rectOf(GlobalKey? key) {
    final box = key?.currentContext?.findRenderObject();
    return box is RenderBox && box.hasSize
        ? box.localToGlobal(Offset.zero) & box.size
        : null;
  }

  /// 칩 아래부터 일괄 제어 시트 위까지.
  Rect? _region() {
    final viewport = _rectOf(_viewport);
    if (viewport == null) return null;
    final bottom = _rectOf(_dock)?.top ?? viewport.bottom;
    return Rect.fromLTRB(viewport.left, viewport.top, viewport.right,
        bottom.clamp(viewport.top, viewport.bottom));
  }

  /// 영상이 [region] 안에 조금이라도 보이는 카드의 자리.
  Iterable<(HomeCard, Rect)> _videosIn(Rect region) sync* {
    for (final card in ref.read(visibleHomeCardsProvider)) {
      final rect = card.camera == null ? null : _rectOf(_cardKeys[card.id]);
      if (rect == null) continue;
      final bottom = rect.top + rect.width / HomeCardView.videoAspectRatio;
      if (rect.top < region.bottom && bottom > region.top) yield (card, rect);
    }
  }

  Set<String> _visibleCards() {
    final region = _region();
    return region == null
        ? const {}
        : {for (final (card, _) in _videosIn(region)) card.id};
  }

  /// 가운데를 덮은 카드, 없으면 가운데에서 가장 가까운 카드.
  String? _centerCard() {
    final region = _region();
    if (region == null || region.isEmpty) return null;
    final center = region.center.dy;
    String? best;
    var bestDistance = double.infinity;
    for (final (card, rect) in _videosIn(region)) {
      final distance = center < rect.top
          ? rect.top - center
          : center > rect.bottom
              ? center - rect.bottom
              : 0.0;
      if (distance < bestDistance) {
        best = card.id;
        bestDistance = distance;
      }
    }
    return best;
  }

  /// 새로 보인 카드의 사진을 읽게 한다. 자리는 레이아웃이 끝나야 알 수 있다.
  void _checkPhotos() {
    if (_checkQueued) return;
    _checkQueued = true;
    WidgetsBinding.instance
      ..addPostFrameCallback((_) {
        _checkQueued = false;
        if (!mounted) return;
        final seen = _seen.union(_visibleCards());
        if (seen.length != _seen.length) setState(() => _seen = seen);
      })
      ..ensureVisualUpdate();
  }

  // ── 이동 ───────────────────────────────────────────────────────────────────

  /// 다른 화면으로 떠난다. 그 화면이 [cameraId]를 보여 주면 연결을 이어받고, 아니면
  /// 지금 내린다 — 새 화면의 라이브와 겹치지 않게.
  void _leaveFor(String? cameraId) {
    _timer?.cancel();
    if (_wantedCamera != cameraId) _setLive(null);
  }

  /// 알림처럼 이 화면을 거치지 않고 사육장 화면을 연 때도 앞 라이브를 먼저 내린다.
  /// 화면이 다 덮인 뒤([didChangeDependencies])면 그 사이 두 개가 연결된다.
  void _onRoute() {
    if (!mounted || !_shown || routerTopPath(_router!) != kHomeCagePath) return;
    final selected = ref.read(selectedHomeDeviceIdProvider);
    _leaveFor((ref.read(homeCardsProvider).valueOrNull ?? const <HomeCard>[])
        .where((c) => c.device?.id == selected)
        .firstOrNull
        ?.camera
        ?.id);
  }

  void _open(HomeCard card) {
    _leaveFor(card.camera?.id);
    openHomeCard(ref, GoRouter.of(context), card);
  }

  void _expand(HomeCard card) {
    final id = card.camera!.id;
    _leaveFor(id);
    unawaited(_push('/crecam/cameras/$id/live'));
  }

  Future<void> _push(String location) async {
    _timer?.cancel();
    await context.push<void>(location);
    if (mounted) _changed();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(visibleHomeCardsProvider, (_, cards) {
      final live = cards.where((c) => c.id == _wantedId).firstOrNull;
      if (live?.camera?.id != _wantedCamera) _setLive(null);
      _changed();
    });
    final cards = ref.watch(visibleHomeCardsProvider);
    _cardKeys.removeWhere((id, _) => !cards.any((c) => c.id == id));

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: Theme.of(context).brightness == Brightness.dark
          ? SystemUiOverlayStyle.light
          : SystemUiOverlayStyle.dark,
      child: Scaffold(
        backgroundColor: context.glass.surfaceTint,
        body: Stack(children: [
          SafeArea(
            bottom: false,
            child: Column(children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
                child: RedesignTabHeader(
                  title: 'home_cards_title'.tr(),
                  choices: const [],
                  selectedId: null,
                  emptyLabel: '',
                  onSelected: (_) {},
                  managementKey: HomeHeaderBar.addButtonKey,
                  accountKey: HomeHeaderBar.personButtonKey,
                ),
              ),
              HomeFilterChips(onReorder: () => _push(kHomeOrderPath)),
              Expanded(
                child: NotificationListener<ScrollNotification>(
                  key: _viewport,
                  onNotification: _onScroll,
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.all(_gap),
                    // 카드가 화면 밖으로 나가도 없애지 않는다 — 기존 홈처럼 라이브
                    // 뷰와 LCD 이름 맞추기 감시가 살아 있어야 한다.
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final (i, card) in cards.indexed) ...[
                          if (i > 0) const SizedBox(height: _gap),
                          HomeCardView(
                            key: _cardKeys.putIfAbsent(card.id, GlobalKey.new),
                            card: card,
                            showPhoto: _seen.contains(card.id),
                            onOpen: () => _open(card),
                            onExpand: () => _expand(card),
                          ),
                        ],
                        ValueListenableBuilder(
                          valueListenable: _dockHeight,
                          builder: (_, height, __) => SizedBox(height: height),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ]),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: _SizeReporter(
              onHeight: (height) {
                _dockHeight.value = height;
                _changed();
              },
              child: BulkDockSheet(
                key: _dock,
                onSchedules: () => _push('/home/routines?scope=bulk'),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}

/// [child]의 높이가 정해지거나 바뀌면 그 프레임 뒤에 알린다.
class _SizeReporter extends SingleChildRenderObjectWidget {
  const _SizeReporter({required this.onHeight, required Widget super.child});

  final ValueChanged<double> onHeight;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderSizeReporter(onHeight);

  @override
  void updateRenderObject(
          BuildContext context, _RenderSizeReporter renderObject) =>
      renderObject.onHeight = onHeight;
}

class _RenderSizeReporter extends RenderProxyBox {
  _RenderSizeReporter(this.onHeight);

  ValueChanged<double> onHeight;
  double? _reported;

  @override
  void performLayout() {
    super.performLayout();
    final height = size.height;
    if (height == _reported) return;
    _reported = height;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (attached) onHeight(height);
    });
  }
}
