// 둘러보기(데모) 격리 가드 — 계획서 docs/superpowers/plans/2026-12-17-demo-browse.md
// Task 1, "Global Constraints > 격리".
//
// 데모 코드(lib/features/demo/**)에서 import·export·part를 끝까지 따라가,
// 닿는 파일 전부를 검사한다. 정적 문자열 분석이라 실행 경로와 무관하게 "닿을
// 수 있는" 코드를 모두 잡는다. 재사용 위젯이 나중에 provider·Repository·새
// 패키지를 import하게 바뀌면 여기서 실패한다.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// 데모 코드가 닿아도 되는 외부 패키지. 늘릴 때는 이유를 주석으로 남긴다.
const _allowedPackages = <String>{
  'flutter',
  'flutter_riverpod',
  'riverpod',
  'go_router',
  'easy_localization',
  'video_player',
  'fl_chart',
  'intl',
  'collection',
  'meta',
  'wakelock_plus',
  'shimmer',
  'flutter_svg',
};

/// `dart:` 라이브러리 중 금지 — 파일·소켓·HTTP를 직접 열 수 있다.
const _forbiddenDartLibs = <String>{'dart:io'};

/// 닿으면 안 되는 경로 조각. 예외는 [_forbiddenPathExceptions].
bool _isForbiddenPath(String path) =>
    path.startsWith('lib/core/network/') ||
    path.startsWith('lib/core/supabase/') ||
    path.contains('/data/') ||
    path.endsWith('_providers.dart') ||
    path.endsWith('_provider.dart') ||
    path.endsWith('_controller.dart') ||
    path.endsWith('_controllers.dart') ||
    path.endsWith('cage_control_actions.dart');

/// 영상 재생 중 화면 꺼짐 방지(`KeepScreenOnWhilePlaying`)가 읽는 provider.
/// 데모가 쓰는 데모 밖 provider는 이것 하나다(계획서 선택지 4).
const _forbiddenPathExceptions = <String>{
  'lib/shared/providers/screen_wake_lock_provider.dart',
};

/// 도달한 파일 본문에 있으면 안 되는 서버 호출 흔적.
const _forbiddenTexts = <String>[
  'Supabase.instance',
  ".from('commands')",
  '.from("commands")',
  'TerraRestClient',
];

const _demoRoot = 'lib/features/demo';
const _packageName = 'vivanaut';

final _directive = RegExp(
  r'^[ \t]*(?:import|export|part)\b([^;]*);',
  multiLine: true,
);
final _quoted = RegExp(r'''['"]([^'"]+)['"]''');

/// 한 번의 import 추적 결과.
class _Trace {
  /// 도달한 lib 파일(프로젝트 상대 경로) → 그 파일을 처음 끌어온 파일.
  final Map<String, String?> parentOf = {};

  /// 외부 패키지·dart: URI → 그 URI를 처음 import한 lib 파일.
  final Map<String, String> externalFrom = {};

  /// 가리키지만 존재하지 않는 lib 파일 → import한 파일.
  final Map<String, String> missingFrom = {};

  /// [path]까지의 import 사슬(데모 시작 파일 → path).
  String chainTo(String path) {
    final chain = <String>[path];
    var current = parentOf[path];
    while (current != null) {
      chain.add(current);
      current = parentOf[current];
    }
    return chain.reversed.join('\n    -> ');
  }
}

String _normalize(String path) {
  final out = <String>[];
  for (final part in path.split('/')) {
    if (part.isEmpty || part == '.') continue;
    if (part == '..') {
      if (out.isNotEmpty) out.removeLast();
      continue;
    }
    out.add(part);
  }
  return out.join('/');
}

String _dirOf(String path) {
  final i = path.lastIndexOf('/');
  return i < 0 ? '' : path.substring(0, i);
}

List<String> _demoStartFiles() {
  final dir = Directory(_demoRoot);
  if (!dir.existsSync()) return const [];
  return [
    for (final entity in dir.listSync(recursive: true))
      if (entity is File && entity.path.endsWith('.dart'))
        _normalize(entity.path.replaceAll(r'\', '/')),
  ]..sort();
}

_Trace _traceDemo() {
  final trace = _Trace();
  final queue = <String>[];
  for (final start in _demoStartFiles()) {
    trace.parentOf[start] = null;
    queue.add(start);
  }
  while (queue.isNotEmpty) {
    final file = queue.removeAt(0);
    final source = File(file);
    if (!source.existsSync()) continue; // missingFrom에 이미 기록됨.
    final text = source.readAsStringSync();
    for (final directive in _directive.allMatches(text)) {
      // 조건부 import(`if (dart.library.io) '...'`)의 URI도 모두 따라간다.
      for (final uriMatch in _quoted.allMatches(directive.group(1)!)) {
        final uri = uriMatch.group(1)!;
        String? target;
        if (uri.startsWith('dart:')) {
          trace.externalFrom.putIfAbsent(uri, () => file);
          continue;
        } else if (uri.startsWith('package:$_packageName/')) {
          target = 'lib/${uri.substring('package:$_packageName/'.length)}';
        } else if (uri.startsWith('package:')) {
          trace.externalFrom.putIfAbsent(uri, () => file);
          continue;
        } else {
          target = _normalize('${_dirOf(file)}/$uri');
        }
        if (trace.parentOf.containsKey(target)) continue;
        trace.parentOf[target] = file;
        if (!File(target).existsSync()) {
          trace.missingFrom[target] = file;
          continue;
        }
        queue.add(target);
      }
    }
  }
  return trace;
}

String _packageNameOf(String uri) {
  final rest = uri.substring('package:'.length);
  final slash = rest.indexOf('/');
  return slash < 0 ? rest : rest.substring(0, slash);
}

void main() {
  late _Trace trace;

  setUpAll(() {
    trace = _traceDemo();
  });

  test('demo code exists to trace', () {
    // 시작 파일이 없으면 아래 검사가 공허하게 통과한다.
    expect(_demoStartFiles(), isNotEmpty,
        reason: '$_demoRoot 아래 .dart 파일이 없다');
  });

  test('demo code reaches only allowed packages', () {
    final violations = <String>[];
    trace.externalFrom.forEach((uri, from) {
      final bad = uri.startsWith('dart:')
          ? _forbiddenDartLibs.contains(uri)
          : !_allowedPackages.contains(_packageNameOf(uri));
      if (bad) violations.add('$uri\n    ${trace.chainTo(from)}');
    });
    trace.missingFrom.forEach((path, from) {
      violations.add('(없는 파일) $path\n    ${trace.chainTo(from)}');
    });
    expect(violations, isEmpty,
        reason: '데모 코드가 허용 목록 밖에 닿았다:\n${violations.join('\n')}');
  });

  test('demo code never reaches forbidden paths', () {
    final violations = [
      for (final path in trace.parentOf.keys)
        if (_isForbiddenPath(path) && !_forbiddenPathExceptions.contains(path))
          trace.chainTo(path),
    ];
    expect(violations, isEmpty,
        reason: '데모 코드가 금지 경로에 닿았다:\n${violations.join('\n')}');
  });

  test('demo code has no server call text', () {
    final violations = <String>[];
    for (final path in trace.parentOf.keys) {
      final file = File(path);
      if (!file.existsSync()) continue;
      final text = file.readAsStringSync();
      for (final needle in _forbiddenTexts) {
        if (text.contains(needle)) {
          violations.add('$needle in ${trace.chainTo(path)}');
        }
      }
    }
    expect(violations, isEmpty,
        reason: '데모 코드가 서버 호출 흔적에 닿았다:\n${violations.join('\n')}');
  });
}
