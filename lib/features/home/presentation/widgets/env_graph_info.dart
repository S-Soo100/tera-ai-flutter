import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

import '../../../../shared/widgets/viva_modal.dart';

/// 온습도 그래프 안내 팝업(Figma 2668:27862) — 그래프 값이 30분 평균이라는
/// 설명. 일간·주간이 같은 문구를 쓴다(2026-12-28 사용자 결정).
Future<void> showEnvGraphInfo(BuildContext context) => showVivaModal(
      context,
      message: 'env_graph_info_title'.tr(),
      detailSpan: boldMarkedSpan('env_graph_info_body'.tr()),
      confirmLabel: 'env_graph_info_close'.tr(),
      textAlign: TextAlign.start,
    );

/// `<b>…</b>`로 감싼 부분만 굵게(700) 그리는 span.
TextSpan boldMarkedSpan(String text) {
  final parts = text.split(RegExp('</?b>'));
  return TextSpan(children: [
    for (var i = 0; i < parts.length; i++)
      if (parts[i].isNotEmpty)
        TextSpan(
            text: parts[i],
            style: i.isOdd ? const TextStyle(fontWeight: FontWeight.w700) : null),
  ]);
}
