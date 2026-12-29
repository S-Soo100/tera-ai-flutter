import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';

/// 안드로이드 화면 위쪽 여백(2026-12-29 사용자 결정, 16~24px).
///
/// 아이폰은 노치 덕에 위쪽 안전 영역이 47px 이상인데 안드로이드는 상태바
/// 높이뿐이라 내용이 천장에 붙어 보인다. 안전 영역 값 자체를 키우므로
/// SafeArea·AppBar를 쓰는 화면은 배경을 끝까지 칠한 채 내용만 내려온다.
///
/// 상태바가 낮을수록 더 준다(합이 [_target]에 가깝게). 상태바를 숨긴 전체
/// 화면 영상(top 0)과 세로 공간이 좁은 가로 화면에는 더하지 않는다.
MediaQueryData withAndroidTopInset(MediaQueryData mq, TargetPlatform platform) {
  if (platform != TargetPlatform.android ||
      mq.padding.top <= 0 ||
      mq.size.width > mq.size.height) {
    return mq;
  }
  final extra = (_target - mq.padding.top).clamp(16.0, 24.0);
  return mq.copyWith(
    padding: mq.padding.copyWith(top: mq.padding.top + extra),
    viewPadding: mq.viewPadding.copyWith(top: mq.viewPadding.top + extra),
  );
}

const double _target = 50;
