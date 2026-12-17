import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../../../core/router/tab_branches.dart';
import '../../../shared/widgets/glass_dock.dart';
import '../../../shared/widgets/glass_tab_shell.dart';
import '../../../shared/widgets/redesign_tab_header.dart';
import 'demo_notice.dart';

/// 둘러보기(데모) 셸 — 로그인 없이 4탭(홈/카메라/마이크레/커뮤니티)을 예시
/// 데이터로 만져 본다. 서버로 가는 것은 없다(계획서
/// `docs/superpowers/plans/2026-12-17-demo-browse.md`, 격리 테스트가 잠근다).
///
/// - 독 탭 이동은 index만 바꾼다. 라우트는 줄곧 `/demo`다.
/// - 숨긴 탭은 `Offstage` + `TickerMode(false)` — 영상·화면 꺼짐 방지가 보이는
///   탭에서만 돈다(Flutter `IndexedStack`은 숨긴 자식의 티커를 살려 둔다).
/// - 뒤로가기는 `/demo`를 pop해 로그인으로 돌아간다(`PopScope` 없음).
class DemoShell extends StatefulWidget {
  const DemoShell({super.key});

  @override
  State<DemoShell> createState() => _DemoShellState();
}

class _DemoShellState extends State<DemoShell> {
  int _index = 0;

  static const _tabs = <Widget>[
    DemoHomeTab(),
    DemoCameraTab(),
    DemoPetsTab(),
    DemoCommunityTab(),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      // 실제 4탭 셸과 같은 인셋 계약(glassDockListPadding).
      extendBody: true,
      body: Stack(
        fit: StackFit.expand,
        children: [
          for (var i = 0; i < _tabs.length; i++)
            Offstage(
              offstage: i != _index,
              child: TickerMode(enabled: i == _index, child: _tabs[i]),
            ),
        ],
      ),
      bottomNavigationBar: GlassDock(
        currentIndex: _index,
        onSelected: (i) {
          if (i != _index) setState(() => _index = i);
        },
        // 실제 독과 같은 탭 테이블에서 파생한다.
        items: [
          for (var i = 0; i < kHomeTabLabelKeys.length; i++)
            GlassDockItem(
              iconAsset: kHomeTabIconAssets[i],
              label: kHomeTabLabelKeys[i].tr(),
            ),
        ],
      ),
    );
  }
}

/// 데모 탭 상단 헤더 — 실제 [RedesignTabHeader] 모양 그대로, 관리·계정은
/// 실제 화면 대신 가입 유도 모달을 연다.
class DemoTabHeader extends StatelessWidget {
  const DemoTabHeader({super.key});

  static const _choiceId = 'demo';

  @override
  Widget build(BuildContext context) {
    final label = 'demo_cage_name'.tr();
    return RedesignTabHeader(
      choices: [(id: _choiceId, label: label)],
      selectedId: _choiceId,
      emptyLabel: label,
      onSelected: (_) {},
      onManageTap: () => showDemoSignupModal(context),
      onAccountTap: () => showDemoSignupModal(context),
    );
  }
}

/// 탭 자리(Task 4). Task 5~8에서 각 탭 파일의 실제 데모 화면으로 바뀐다.
class _DemoTabPlaceholder extends StatelessWidget {
  const _DemoTabPlaceholder();

  @override
  Widget build(BuildContext context) {
    return const GlassTabShell(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: EdgeInsets.symmetric(horizontal: 12),
            child: DemoTabHeader(),
          ),
          Expanded(child: SizedBox.shrink()),
        ],
      ),
    );
  }
}

/// 데모 홈 탭 자리.
class DemoHomeTab extends StatelessWidget {
  const DemoHomeTab({super.key});

  @override
  Widget build(BuildContext context) => const _DemoTabPlaceholder();
}

/// 데모 카메라 탭 자리.
class DemoCameraTab extends StatelessWidget {
  const DemoCameraTab({super.key});

  @override
  Widget build(BuildContext context) => const _DemoTabPlaceholder();
}

/// 데모 마이크레 탭 자리.
class DemoPetsTab extends StatelessWidget {
  const DemoPetsTab({super.key});

  @override
  Widget build(BuildContext context) => const _DemoTabPlaceholder();
}

/// 데모 커뮤니티 탭 자리.
class DemoCommunityTab extends StatelessWidget {
  const DemoCommunityTab({super.key});

  @override
  Widget build(BuildContext context) => const _DemoTabPlaceholder();
}
