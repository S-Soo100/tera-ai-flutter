// 라이브 연결의 가짜 세계 — 진짜 컨트롤러가 가짜 피어·시그널링에 붙는다. 보낸
// offer와 동시에 열린 연결 수를 센다. 밖으로는 아무것도 나가지 않는다.
import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:vivanaut/features/my_cage/data/webrtc_signaling_repository.dart';
import 'package:vivanaut/features/my_cage/presentation/live_limit_providers.dart';
import 'package:vivanaut/features/my_cage/domain/live_limit.dart';
import 'package:vivanaut/features/my_cage/presentation/my_cage_providers.dart';
import 'package:vivanaut/features/my_cage/presentation/webrtc_live_controller.dart';

import 'inert_live_controller.dart';

typedef LiveOffer = ({String camera, bool takeover});

class LiveWorld {
  final offers = <LiveOffer>[];
  final peers = <FakePeer>[];
  final closedSessions = <String>[];
  final network = StreamController<String>.broadcast();
  final _rows = StreamController<(String, CameraLiveSession)>.broadcast();

  /// 카메라 id → offer를 거절할 예외. 가져오기는 통과한다([refuseTakeover]).
  final refuse = <String, Object>{};
  bool refuseTakeover = false;

  /// 동시에 열려 있던 연결의 최댓값.
  int maxOpen = 0;

  int get open => peers.where((p) => !p.closed).length;
  List<String> get offered => [for (final o in offers) o.camera];
  List<String> get openCameras => [
        for (final p in peers)
          if (!p.closed && p.camera != null) p.camera!
      ];

  /// 서버가 `cameras` 행을 바꿨다.
  void row(String camera, CameraLiveSession session) =>
      _rows.add((camera, session));

  List<Override> get overrides => [
        webrtcSignalingRepositoryProvider.overrideWithValue(_Signaling(this)),
        webrtcConfigProvider
            .overrideWith((ref) async => const <String, dynamic>{}),
        webrtcPeerConnectionFactoryProvider.overrideWithValue((_) async {
          final peer = FakePeer();
          peers.add(peer);
          if (open > maxOpen) maxOpen = open;
          return peer;
        }),
        webrtcRendererFactoryProvider
            .overrideWithValue(() async => FakeLiveRenderer()),
        webrtcNetworkSignalProvider.overrideWith((ref) async* {
          yield 'wifi';
          yield* network.stream;
        }),
        webrtcConnectLogSinkProvider.overrideWithValue((_) {}),
        webrtcViewLogSinkProvider.overrideWithValue((_) {}),
        liveViewerIdProvider.overrideWith((ref) async => 'install-1'),
        cameraLiveSessionProvider.overrideWith((ref, id) =>
            _rows.stream.where((r) => r.$1 == id).map((r) => r.$2)),
      ];
}

/// 답이 오면 붙고 프레임이 계속 늘어난다(1초 뒤 영상).
class FakePeer extends Fake implements RTCPeerConnection {
  String? camera;
  bool closed = false;

  /// false면 연결은 되지만 영상이 오지 않는다.
  bool plays = true;
  int _frames = 0;
  RTCPeerConnectionState? _state;

  @override
  Function(RTCTrackEvent event)? onTrack;
  @override
  Function(RTCIceCandidate candidate)? onIceCandidate;
  @override
  Function(RTCPeerConnectionState state)? onConnectionState;
  @override
  Function(RTCIceGatheringState state)? onIceGatheringState;

  void emit(RTCPeerConnectionState s) {
    _state = s;
    onConnectionState?.call(s);
  }

  @override
  RTCPeerConnectionState? get connectionState => _state;
  @override
  RTCIceGatheringState? get iceGatheringState =>
      RTCIceGatheringState.RTCIceGatheringStateComplete;
  @override
  Future<RTCRtpTransceiver> addTransceiver(
          {MediaStreamTrack? track,
          RTCRtpMediaType? kind,
          RTCRtpTransceiverInit? init}) async =>
      _Transceiver();
  @override
  Future<RTCSessionDescription> createOffer(
          [Map<String, dynamic>? constraints]) async =>
      RTCSessionDescription('offer', 'offer');
  @override
  Future<void> setLocalDescription(RTCSessionDescription description) async {}
  @override
  Future<RTCSessionDescription?> getLocalDescription() async =>
      RTCSessionDescription('offer', 'offer');
  @override
  Future<void> setRemoteDescription(RTCSessionDescription description) async {
    scheduleMicrotask(() {
      if (!closed) {
        emit(RTCPeerConnectionState.RTCPeerConnectionStateConnected);
      }
    });
  }

  @override
  Future<List<StatsReport>> getStats([MediaStreamTrack? track]) async => [
        StatsReport('in', 'inbound-rtp', 0,
            {'kind': 'video', 'framesDecoded': plays ? _frames += 6 : 0})
      ];
  @override
  Future<void> close() async {
    closed = true;
    _state = RTCPeerConnectionState.RTCPeerConnectionStateClosed;
  }
}

class _Transceiver extends Fake implements RTCRtpTransceiver {}

class _Signaling extends Fake implements WebRtcSignalingRepository {
  _Signaling(this.w);
  final LiveWorld w;
  var _count = 0;

  @override
  Future<
      ({
        String sessionId,
        String answerSdp,
        int? offerAttempts,
        int? answerMs,
        DateTime? liveUntil,
      })> sendOffer(String cameraUuid, String sdp,
      {String? viewerId, bool takeover = false}) async {
    w.offers.add((camera: cameraUuid, takeover: takeover));
    w.peers.lastWhere((p) => p.camera == null).camera = cameraUuid;
    final refusal = w.refuse[cameraUuid];
    if (refusal != null && (!takeover || w.refuseTakeover)) throw refusal;
    return (
      sessionId: 's${++_count}',
      answerSdp: 'answer',
      offerAttempts: 1,
      answerMs: 10,
      liveUntil: null,
    );
  }

  @override
  Future<({List<Map<String, dynamic>> candidates, int nextIndex})>
      pollCandidates(String cameraUuid, String sessionId, int sinceIndex) =>
          Completer<
              ({
                List<Map<String, dynamic>> candidates,
                int nextIndex
              })>().future;
  @override
  Future<void> sendIceCandidate(String cameraUuid, String sessionId,
      Map<String, dynamic> candidateJson) async {}
  @override
  Future<void> closeSession(String cameraUuid, String sessionId) async =>
      w.closedSessions.add(sessionId);
}
