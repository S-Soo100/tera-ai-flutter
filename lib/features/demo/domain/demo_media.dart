/// 둘러보기(데모) 번들 영상·사진 경로. 사용자가 준 파일을 압축해 넣는다.
///
/// 아직 받지 않은 자리는 null·빈 목록이다 — 호출부는 비어 있어도 그릴 수 있어야
/// 한다(폴백). 지금은 영상 1개라 라이브 루프와 클립이 같은 파일을 쓴다.
abstract final class DemoMedia {
  /// 홈·카메라의 라이브 자리에서 무음 반복 재생할 영상.
  // 파일을 빼면 null로 돌린다 — 호출부가 null 폴백을 계속 지키도록 nullable로 둔다.
  // ignore: unnecessary_nullable_for_final_variable_declarations
  static const String? liveLoop = 'assets/demo/videos/drinking.mp4';

  /// 카메라 탭 클립 목록(영상·썸네일).
  static const List<({String video, String thumb})> clips = [
    (
      video: 'assets/demo/videos/drinking.mp4',
      thumb: 'assets/demo/images/drinking_thumb.jpg',
    ),
  ];

  /// 마이크레 개체 사진. 없으면 자리표시.
  static const String? petPhoto = null;

  /// 커뮤니티 예시 글 사진. 없으면 글만.
  static const List<String> postPhotos = [];

  /// 첫 클립 썸네일 — 클립이 없으면 null.
  static String? get firstThumb => firstThumbOf(clips);

  /// [clips]의 첫 썸네일. 비어 있으면 null.
  static String? firstThumbOf(List<({String video, String thumb})> clips) =>
      clips.isEmpty ? null : clips.first.thumb;
}
