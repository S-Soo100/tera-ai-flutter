import 'dart:math' as math;

import 'package:flutter/material.dart';

/// 기기·도마뱀 연결 화면 공용 배치 — Figma 섹션 2619:23089(2026-12-24).
///
/// [content]의 세로 가운데가 화면 정중앙보다 60 위에 온다(디자이너 메모 "정중앙에서
/// Y+60"). 위쪽 한계는 안전 영역+24이고, 넘치면 거기서부터 채우고 스크롤한다.
/// [footer]는 내용 위에 떠 있다 — 버튼 56 + 텍스트 버튼 56이 y696~808.
class LinkFlowLayout extends StatefulWidget {
  const LinkFlowLayout(
      {super.key, required this.content, required this.footer});
  final Widget content;
  final Widget footer;

  @override
  State<LinkFlowLayout> createState() => _LinkFlowLayoutState();
}

class _LinkFlowLayoutState extends State<LinkFlowLayout> {
  static const _topGap = 24.0;
  static const _footerBottom = 10.0;
  static const _footerGap = 16.0;

  final _footerKey = GlobalKey();

  /// 기본 112(56 + 56). 큰 글자·저장 실패 문구로 커지면 잰 값을 쓴다 — 마지막
  /// 줄이 버튼 뒤에 가리지 않게.
  double _footerHeight = 112;

  void _measureFooter() {
    if (!mounted) return;
    final height = _footerKey.currentContext?.size?.height;
    if (height == null || height == _footerHeight) return;
    setState(() => _footerHeight = height);
  }

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.sizeOf(context).height;
    final top = MediaQuery.paddingOf(context).top + _topGap;
    WidgetsBinding.instance.addPostFrameCallback((_) => _measureFooter());
    return SafeArea(
        child: Stack(fit: StackFit.expand, children: [
      SingleChildScrollView(
          padding: EdgeInsets.only(
              top: _topGap,
              bottom: math.max(112, _footerHeight) + _footerBottom + _footerGap),
          child: ConstrainedBox(
              constraints: BoxConstraints(
                  minHeight: math.max(0, 2 * (screen / 2 - 60 - top))),
              child: Center(
                  child: SizedBox(
                      width: double.infinity, child: widget.content)))),
      Positioned(
          left: 12,
          right: 12,
          bottom: _footerBottom,
          child: KeyedSubtree(key: _footerKey, child: widget.footer)),
    ]));
  }
}
