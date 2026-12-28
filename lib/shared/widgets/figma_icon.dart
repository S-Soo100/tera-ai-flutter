import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

/// Figma에서 내보낸 SVG 아이콘.
///
/// Material 아이콘 대용이 아니라 **디자인이 지정한 그림** 자체다. 온도계·물방울은
/// 색까지 디자인이 정한 것이라 그대로 쓰고([FigmaIcon.metric]), 차트 위 동작
/// 마커는 배경 위에 얹히므로 테마에 맞춰 색을 갈아끼운다([FigmaIcon.tinted]).
class FigmaIcon extends StatelessWidget {
  /// 파일이 가진 색을 그대로 쓴다. 온도 `#F85478`·습도 `#00B2F3`처럼 **의미가
  /// 붙은 색**은 라이트/다크가 같아야 해서 건드리지 않는다.
  const FigmaIcon.metric(this.name, {super.key, this.size = 20})
      : color = null,
        height = null;

  /// 단색으로 칠해 쓴다. 배경 대비가 테마마다 달라지는 자리에 쓴다.
  const FigmaIcon.tinted(this.name,
      {super.key, required Color this.color, this.size = 20, this.height});

  /// `assets/icons/{name}.svg`의 파일명(확장자 제외).
  final String name;
  final double size;

  /// 정사각이 아닌 글리프 export(예: keyboard_arrow 12×7)의 세로. null이면 [size].
  /// SvgPicture는 세로 상자에 맞춰 가로를 늘리므로 비율을 명시해야 한다.
  final double? height;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    return SvgPicture.asset(
      'assets/icons/$name.svg',
      width: size,
      height: height ?? size,
      colorFilter:
          color == null ? null : ColorFilter.mode(color!, BlendMode.srcIn),
    );
  }
}

/// Figma 아이콘 파일명. 오타로 빈 자리가 나지 않게 상수로 묶는다.
abstract final class FigmaIcons {
  // 2026-09-15 원본 → runtime 변환 이력은 redesign-asset-map.json에 보관.
  // 원형 면이 들어 있는 28/36/40px 파일은 metric으로 그린다.
  static const management = 'redesign_v2/discover_tune';

  /// 안내 ⓘ(44 프레임, Figma 2668:27833) — 4배 PNG 실측으로 그린 것(원 지름 20·
  /// 두께 2). 디자이너 SVG를 받으면 바꾼다.
  static const info = 'redesign_v2/info';

  /// 메모 없을때(외곽선) / 있을때(채움) — Figma 아이콘 시트(2026-09-21).
  /// 채움본은 18 프레임 export를 36 프레임 가운데로 옮겨 담아, 두 상태가
  /// 같은 크기로 보인다.
  static const memo = 'redesign_v2/sticky_note_2';
  static const memoFilled = 'redesign_v2/sticky_note_2_full';
  static const edit = 'redesign_v2/edit';
  static const more = 'redesign_v2/more_vert';

  /// 일시정지(36) — 그림 x10~25.43(Figma 1689:5722 화면 버튼, 2026-11-04
  /// 디자이너 export에서 회색 원 배경만 뺐다).
  static const pause = 'redesign_v2/3636/pause';
  static const envTemperature = 'final_temperature';
  static const envHumidity = 'final_humidity';
  static const close = 'close';
  static const cancel = 'redesign_v2/cancel';

  /// 44 프레임 export(글리프 17×19 가운데) — 예약 목록 휴지통(Figma 1106:5317).
  static const trash = 'redesign_v2/delete';

  /// 플레이어 가로 축소(36) — 세로의 [expand](zoom_out_map)와 짝. 그림 18 @9
  /// (Figma 1689:5761 "수정된 아이콘" 디자이너 export — 전엔 20 @8). 라이브 확대
  /// 화면 축소 버튼도 같은 그림(사용자 결정 2026-11-04).
  static const zoomInMap = 'redesign_v2/3636/zoom_in_map';

  /// ±10초 피드백 칩 글리프 26(Figma 941:1928 Toast_V). 되감기는 좌우 반전.
  static const fastForward = 'redesign_v2/fast_forward';

  /// 예약 편집기 시·분 화살표 — 글리프만 12×7 export(Figma 1107:7955/7960,
  /// 2026-09-16 디자이너 전달). 24 프레임 가운데 size 12로 그린다.
  static const keyboardArrowUp = 'redesign_v2/keyboard_arrow_up';
  static const keyboardArrowDown = 'redesign_v2/keyboard_arrow_down';

  /// 연결 확인 카드(990:7508 home / camera_video 20) — 탭바 export를 재사용.
  static const homeGlyph = 'nav_home';
  static const cameraGlyph = 'nav_camera';
  static const arrowPrevious = 'arrow_previous';
  static const arrowNext = 'arrow_next';
  static const download = 'download';
  static const share = 'share';

  /// 북마크 안했을때(외곽선) / 했을때(채움) — Figma 아이콘 시트(2026-09-21).
  ///
  /// 둘 다 36 프레임에 같은 자리로 그려져 있어 눌러도 크기가 안 변한다.
  /// 그 전에는 on이 24 프레임(`bookmark_check`)이라 누르면 확 커졌고, 둘 다
  /// 채워진 리본이라 off를 50% 연하게 그려 구분했다 — 모양으로 갈리니 그
  /// 농도 장치는 걷어냈다(연한 아이콘은 비활성 버튼으로 읽힌다).
  static const bookmark = 'redesign_v2/bookmark_empty';
  static const bookmarkFilled = 'redesign_v2/bookmark_full';
  static const delete = 'delete';

  /// 재생 삼각형 — 그림 x13~26.19·y10~26(Figma 1689:5513 화면 버튼, 2026-11-04
  /// 디자이너 export에서 회색 원 배경만 뺐다).
  static const play = 'redesign_v2/3636/play_arrow';

  /// 배속 알약의 속도계(28 프레임, Figma 1689:5536 `speed_4`).
  static const speedGauge = 'redesign_v2/2828/speed_4';

  /// 배속 알약의 글자 "1x"~"4x" — Pretendard SemiBold 18 윤곽(디자이너 전달
  /// 2026-11-03). 크기가 제각각(17×13~20×14)이라 고유 크기로 그린다.
  /// 목록 밖 값이면 기본 2x.
  static String speedLabel(double value) => switch (value) {
        1.0 => 'redesign_v2/speed_label_1x',
        3.0 => 'redesign_v2/speed_label_3x',
        4.0 => 'redesign_v2/speed_label_4x',
        _ => 'redesign_v2/speed_label_2x',
      };

  /// [speedLabel] 글리프의 고유 크기(각 SVG의 viewBox).
  static Size speedLabelSize(double value) => switch (value) {
        1.0 => const Size(17, 13),
        3.0 => const Size(20, 14),
        4.0 => const Size(20, 13),
        _ => const Size(19, 13),
      };

  /// 플레이어 세로 확대(36) — 그림 18 @9(Figma 1689:5500 화면 버튼, 2026-11-04
  /// 디자이너 export).
  static const expand = 'redesign_v2/3636/zoom_out_map';
  static const calendar = 'calendar';

  /// 하이라이트·북마크 상단바 달력(Figma calendar_month 20, 날짜 점 있음).
  /// 카메라 탭 '기간 설정'의 빈 달력([calendar])과 다른 글리프다.
  static const calendarMonth = 'redesign_v2/calendar_month';
  static const bookmarkBadge = 'bookmark_badge';
  static const dropdown = 'dropdown';
  static const add = 'add';
  static const person = 'person';
  static const liveExpand = 'live_expand';
  static const fanOn = 'fan_on';
  static const fanOff = 'fan_off';
  static const mistOn = 'mist_on';
  static const mistOff = 'mist_off';
  static const coolOn = 'cool_on';
  static const coolOff = 'cool_off';
  // fan2 단자 전기장판(2026-11-29) — Figma Asset_v2 local_fire_department / mode_heat_off.
  static const heatOn = 'heat_on';
  static const heatOff = 'heat_off';
  static const ledOn = 'led_on';
  static const ledOff = 'led_off';

  // 기록 36px / 차트 28px 전용 export. 40px 홈 아이콘을 축소하지 않는다.
  static String fanBadge({required bool on, required bool compact}) =>
      'redesign_v2/${compact ? '2828' : '3636'}/${on ? 'mode_fan_2' : 'mode_fan_off'}';
  static String coolingBadge({required bool on, required bool compact}) =>
      'redesign_v2/${compact ? '2828' : '3636'}/${on ? 'mode_cool' : 'mode_cool_off'}';
  static String ledBadge({required bool on, required bool compact}) =>
      'redesign_v2/${compact ? '2828' : '3636'}/${on ? 'lightbulb' : 'light_off'}';
  static String mistBadge({required bool compact}) =>
      'redesign_v2/${compact ? '2828' : '3636'}/humidity_high';

  static const thermometer = 'thermometer';
  static const waterDrop = 'water_drop';
  static const shower = 'shower';
  static const modeFan = 'mode_fan_2';
  // 카메라 탭 엔트리 카드(2026-09-07 Figma 대조 — Material 근사치 교체).
  static const cardsStar = 'redesign_v2/cards_star';
  static const bookmarkCheck = 'redesign_v2/bookmark_check';
  // 홈 제어 타일(2026-09-07 재대조 — Material 근사치 교체). 배경 원은
  // 타일이 그리므로 export의 rect는 제거하고 글리프만 담았다. viewBox가
  // 제각각(분무 40 패딩 포함 / 냉각 28 패딩 포함 / 팬 20 글리프만)이라
  // 소비처가 크기를 달리 준다 — cage_control_grid 참조.
  static const formatColorReset = 'format_color_reset';
  static const modeCool = 'mode_cool';
  // 분무 켜짐 글리프(2026-09-08 사용자 지시) — 글리프만 17×20.
  static const humidityHigh = 'humidity_high';
}

/// 사용자가 제공한 PNG의 x3 배율. 파일 이름의 x3만으로 배율이 적용되지 않는다.
/// Empty 원본 1035×681 → 345×227, favicon 168×168 → 56×56.
abstract final class FigmaImages {
  static const emptyCamera = ExactAssetImage(
    'assets/figma/2026-09-15/images/Empty_02x3.png',
    scale: 3,
  );
  static const emptyPet = ExactAssetImage(
    'assets/figma/2026-09-15/images/Empty_01x3.png',
    scale: 3,
  );
  static const emptyEnclosure = ExactAssetImage(
    'assets/figma/2026-09-15/images/Empty_03x3.png',
    scale: 3,
  );

  /// LCD 문구 화면 모듈 그림(Figma 1081:3474, 345×171 → 1035×513 x3).
  static const lcdModule = ExactAssetImage(
    'assets/figma/2026-09-15/images/LCDx3.png',
    scale: 3,
  );
  static const petPlaceholder = ExactAssetImage(
    'assets/figma/2026-09-15/images/favicon_viva_50x3.png',
    scale: 3,
  );
}
