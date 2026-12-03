import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// App Store 심사의 비공개 API 정적 검사에 걸린 이름을 레포 안 네이티브 코드에서 막는다.
///
/// 2026-12-03 App Store 반려(2.5.1): 레포에 들여온 `packages/flutter_webrtc`의
/// `FlutterRTCDesktopCapturer.m`이 `RPSystemBroadcastPickerView`의 비공개 메서드
/// `buttonPressed:`를 이름으로 불렀다. Apple 검사는 실행 여부와 무관하게 바이너리
/// 안의 문자열을 보므로, `respondsToSelector:`로 감싸도 걸린다. 플러그인을 새 버전으로
/// 바꾸거나 다시 복사할 때 이 테스트가 같은 코드의 재유입을 잡는다.
const List<String> kForbiddenPrivateSelectors = ['buttonPressed'];

/// 앱 바이너리에 들어가는 레포 안 네이티브 소스(iOS·공용 darwin).
const List<String> kNativeSourceDirs = [
  'packages/flutter_webrtc/ios',
  'packages/flutter_webrtc/common/darwin',
  'ios/Runner',
];

void main() {
  test('레포 안 iOS 네이티브 코드에 App Store 반려 비공개 셀렉터가 없다', () {
    final hits = <String>[];
    for (final dir in kNativeSourceDirs) {
      final d = Directory(dir);
      expect(d.existsSync(), isTrue, reason: '$dir 가 없습니다 — 경로가 바뀌었으면 목록을 고치세요');
      for (final f in d.listSync(recursive: true).whereType<File>()) {
        if (!RegExp(r'\.(m|mm|h|swift|c|cc|cpp)$').hasMatch(f.path)) continue;
        final text = f.readAsStringSync();
        for (final name in kForbiddenPrivateSelectors) {
          if (text.contains(name)) hits.add('${f.path}: $name');
        }
      }
    }
    expect(hits, isEmpty,
        reason: 'App Store 2.5.1 비공개 API로 반려된 이름이 다시 들어왔습니다');
  });
}
