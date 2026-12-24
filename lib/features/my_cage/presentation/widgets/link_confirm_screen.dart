import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../../core/theme/glass_palette.dart';
import '../../../../shared/widgets/figma_icon.dart';
import '../management_colors.dart';
import 'link_flow_layout.dart';
import 'management_widgets.dart';

/// 연결 확인 카드의 한 줄 — 36 원(#3C3C3C) 안 20 글리프, 라벨, 오른쪽 이름.
class LinkConfirmRow {
  const LinkConfirmRow(
      {required this.icon, required this.label, required this.name});
  final String icon;
  final String label;
  final String name;
}

/// 기기·개체 연결 확인 전체 화면 — Figma 990:7508("연결한 사육장과 함께
/// 사용할까요?") / 2619:23048("도마뱀과 기기를 연결합니다") / 2619:23317("도마뱀과
/// 어떤 기기를 연결할까요?", [choose]).
///
/// 흰 바탕, 제목 18/600 y266·부제 16/500 y295(가운데), 목록 345×(64×n) r12
/// #F4F4F4 y338, CTA 369×56 y696 + 텍스트 버튼 y752. [centered]면 위치를
/// [LinkFlowLayout]이 정한다(990:7508은 끈 채로 둔다). [onPrimary]가 끝나면
/// `true`, 두 번째 버튼은 `false`로 닫힌다. 실패는 스낵바로 알리고 화면에 남는다.
class LinkConfirmScreen extends StatefulWidget {
  const LinkConfirmScreen(
      {super.key,
      required this.title,
      required this.subtitle,
      required this.rows,
      required this.primaryLabel,
      required this.secondaryLabel,
      required this.onPrimary,
      this.primaryKey,
      this.secondaryKey,
      this.failureText,
      this.choose = false,
      this.centered = false});

  final String title;
  final String subtitle;
  final List<LinkConfirmRow> rows;
  final String primaryLabel;
  final String secondaryLabel;

  /// [choose]면 고른 줄 번호, 아니면 null을 받는다.
  final Future<void> Function(int? row) onPrimary;
  final Key? primaryKey;
  final Key? secondaryKey;

  /// 실패 스낵바 문구. null이면 예외 문자열.
  final String Function(Object error)? failureText;

  /// 줄 하나를 고르는 화면 — 오른쪽 체크 24, 줄 사이 선, 고르기 전 버튼 꺼짐.
  final bool choose;

  /// 내용 덩어리를 화면 정중앙보다 60 위에 두고, 넘치면 스크롤한다.
  final bool centered;

  @override
  State<LinkConfirmScreen> createState() => _LinkConfirmScreenState();
}

class _LinkConfirmScreenState extends State<LinkConfirmScreen> {
  bool _busy = false;
  int? _selected;

  Future<void> _primary() async {
    if (_busy || (widget.choose && _selected == null)) return;
    setState(() => _busy = true);
    try {
      await widget.onPrimary(_selected);
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(widget.failureText?.call(e) ?? '$e')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final glass = context.glass;
    final safeTop = MediaQuery.paddingOf(context).top;
    final content = Column(
        // 가운데 맞춤이 아니면 화면을 채워 아래 버튼 자리를 잡는다.
        mainAxisSize: widget.centered ? MainAxisSize.min : MainAxisSize.max,
        children: [
      Text(widget.title,
          textAlign: TextAlign.center,
          style: managementStyle(context, size: 18, weight: FontWeight.w600)),
      const SizedBox(height: 8),
      Text(widget.subtitle,
          textAlign: TextAlign.center,
          style: managementStyle(context, color: glass.bodySecondary)),
      const SizedBox(height: 24),
      ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: Column(children: [
            for (final (index, row) in widget.rows.indexed)
              _row(context, index, row),
          ])),
    ]);
    final footer = Column(mainAxisSize: MainAxisSize.min, children: [
      ManagementButton(
          key: widget.primaryKey,
          label: widget.primaryLabel,
          onPressed:
              _busy || (widget.choose && _selected == null) ? null : _primary),
      SizedBox(
          height: 56,
          child: TextButton(
              key: widget.secondaryKey,
              onPressed: _busy ? null : () => Navigator.of(context).pop(false),
              style: TextButton.styleFrom(
                  minimumSize: const Size(double.infinity, 56),
                  foregroundColor: glass.textSecondary,
                  textStyle: managementStyle(context,
                          size: 18, weight: FontWeight.w600)
                      .copyWith(height: 28 / 18)),
              child: Text(widget.secondaryLabel))),
    ]);
    return Scaffold(
        backgroundColor: glass.surfaceHeader,
        body: widget.centered
            ? LinkFlowLayout(
                content: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: content),
                footer: footer)
            : SafeArea(
                child: Stack(children: [
                Padding(
                    padding: EdgeInsets.fromLTRB(
                        24,
                        math.min(266 - safeTop,
                            MediaQuery.sizeOf(context).height * 0.31),
                        24,
                        0),
                    child: content),
                Positioned(left: 12, right: 12, bottom: 10, child: footer),
              ])));
  }

  Widget _row(BuildContext context, int index, LinkConfirmRow row) {
    final glass = context.glass;
    final selected = _selected == index;
    final body = Container(
        height: 64,
        decoration: BoxDecoration(
            color: glass.surfaceTint,
            // Figma 2619:23324 — 줄 안쪽 아래 선 1(마지막 줄은 없음).
            border: widget.choose && index < widget.rows.length - 1
                ? Border(bottom: BorderSide(color: glass.border))
                : null),
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Row(children: [
          Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(
                  color: glass.textSecondary, shape: BoxShape.circle),
              child: Center(
                  child: FigmaIcon.tinted(row.icon,
                      size: 20,
                      color: ManagementColors.buttonForeground(context)))),
          const SizedBox(width: 12),
          Text(row.label,
              style: managementStyle(context, weight: FontWeight.w600)),
          const SizedBox(width: 12),
          Expanded(
              child: Text(row.name,
                  textAlign: TextAlign.right,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: managementStyle(context,
                      weight: FontWeight.w600, color: glass.textPrimary))),
          if (widget.choose) ...[
            const SizedBox(width: 8),
            FigmaIcon.tinted(
                selected
                    ? 'redesign_v2/check_box_300'
                    : 'redesign_v2/check_box_outline_blank_400',
                size: 24,
                color: selected ? glass.navSelected : glass.deviceOff),
          ],
        ]));
    if (!widget.choose) return body;
    return Semantics(
        selected: selected,
        child: InkWell(
            key: ValueKey('link-confirm-row-$index'),
            onTap: _busy
                ? null
                : () => setState(() => _selected = selected ? null : index),
            child: body));
  }
}
