/// 둘러보기 클립 한 개 — 영상·썸네일 경로와 촬영 시각.
///
/// [shotAt]은 원본 화면에 찍힌 촬영 시각을 읽은 **시간대 없는 벽시계** 문자열
/// (`'2026-09-30T19:35'`)이다. `DateTime`은 const가 아니라 문자열로 두고,
/// 읽을 때는 [DemoMedia.shotTimeOf]로 로컬 시각 그대로 푼다(시간대 변환 없음).
typedef DemoClip = ({String video, String thumb, String shotAt});

/// 둘러보기(데모) 번들 영상·사진 경로. 사용자가 준 파일을 압축해 넣는다.
///
/// 아직 받지 않은 자리는 null·빈 목록이다 — 호출부는 비어 있어도 그릴 수 있어야
/// 한다(폴백). 라이브 루프는 클립 목록의 물 마시기 영상(`drinking.mp4`)을 같이 쓴다.
abstract final class DemoMedia {
  /// 홈·카메라의 라이브 자리에서 무음 반복 재생할 영상.
  // 파일을 빼면 null로 돌린다 — 호출부가 null 폴백을 계속 지키도록 nullable로 둔다.
  // ignore: unnecessary_nullable_for_final_variable_declarations
  static const String? liveLoop = 'assets/demo/videos/drinking.mp4';

  /// 카메라 탭 클립 목록 — 실제 카메라 탭처럼 촬영 최신순. 촬영 시각은 각 원본
  /// 영상의 시각 띠를 읽은 값(분 단위)이다(계획서
  /// docs/superpowers/plans/2026-12-17-demo-clips.md 선택지 1 표).
  static const List<DemoClip> clips = [
    (
      video: 'assets/demo/videos/rope_climb.mp4',
      thumb: 'assets/demo/images/rope_climb_thumb.jpg',
      shotAt: '2026-11-19T06:43',
    ),
    (
      video: 'assets/demo/videos/rope_walk.mp4',
      thumb: 'assets/demo/images/rope_walk_thumb.jpg',
      shotAt: '2026-11-19T04:32',
    ),
    (
      video: 'assets/demo/videos/hanging.mp4',
      thumb: 'assets/demo/images/hanging_thumb.jpg',
      shotAt: '2026-10-25T21:09',
    ),
    (
      video: 'assets/demo/videos/camera_lick.mp4',
      thumb: 'assets/demo/images/camera_lick_thumb.jpg',
      shotAt: '2026-10-07T01:47',
    ),
    (
      video: 'assets/demo/videos/drinking_2.mp4',
      thumb: 'assets/demo/images/drinking_2_thumb.jpg',
      shotAt: '2026-09-30T19:35',
    ),
    (
      video: 'assets/demo/videos/drinking.mp4',
      thumb: 'assets/demo/images/drinking_thumb.jpg',
      shotAt: '2026-09-28T19:46',
    ),
    (
      video: 'assets/demo/videos/wall_climb.mp4',
      thumb: 'assets/demo/images/wall_climb_thumb.jpg',
      shotAt: '2026-09-24T05:23',
    ),
    (
      video: 'assets/demo/videos/back_drift.mp4',
      thumb: 'assets/demo/images/back_drift_thumb.jpg',
      shotAt: '2026-09-23T22:54',
    ),
    (
      video: 'assets/demo/videos/backscreen.mp4',
      thumb: 'assets/demo/images/backscreen_thumb.jpg',
      shotAt: '2026-08-26T00:29',
    ),
  ];

  /// 하이라이트 화면에 보일 영상(경로) — 실제 정책(밤 20:00~08:00 영상만)에
  /// 맞는 밤 영상, 최신순. 순번이 아니라 경로로 가리켜 [clips]에 영상을
  /// 끼워 넣어도 다른 영상으로 바뀌지 않는다.
  static const List<String> highlightVideos = [
    'assets/demo/videos/rope_climb.mp4',
    'assets/demo/videos/hanging.mp4',
    'assets/demo/videos/camera_lick.mp4',
    'assets/demo/videos/backscreen.mp4',
  ];

  /// 북마크 화면에 보일 영상(경로) — 북마크한 순서(가정).
  static const List<String> bookmarkVideos = [
    'assets/demo/videos/drinking_2.mp4',
    'assets/demo/videos/drinking.mp4',
    'assets/demo/videos/wall_climb.mp4',
  ];

  /// [highlightVideos]의 [clips] 순번(`/demo/clip/:index`용). 없는 경로는 -1.
  static List<int> get highlightIndexes => indexesOf(highlightVideos);

  /// [bookmarkVideos]의 [clips] 순번. 없는 경로는 -1.
  static List<int> get bookmarkIndexes => indexesOf(bookmarkVideos);

  /// 영상 경로 → [clips] 순번. 없으면 -1.
  static List<int> indexesOf(List<String> videos) => [
        for (final v in videos) clips.indexWhere((c) => c.video == v),
      ];

  /// [clip]의 촬영 시각(로컬 벽시계 그대로). 형식이 틀리면 null.
  static DateTime? shotTimeOf(DemoClip clip) => DateTime.tryParse(clip.shotAt);

  /// 마이크레 개체 사진. 없으면 자리표시.
  static const String? petPhoto = null;

  /// 커뮤니티 예시 글 사진. 없으면 글만.
  static const List<String> postPhotos = [];

  /// 첫 클립 썸네일 — 클립이 없으면 null.
  static String? get firstThumb => firstThumbOf(clips);

  /// [clips]의 첫 썸네일. 비어 있으면 null.
  static String? firstThumbOf(List<DemoClip> clips) =>
      clips.isEmpty ? null : clips.first.thumb;
}
