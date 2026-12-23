import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../my_cage/presentation/lcd_name_sync_providers.dart';
import '../../../my_cage/presentation/supabase_module_providers.dart';

/// [child]가 보이는 동안 [deviceId]가 꺼짐→켜짐으로 바뀌면 그 기기의 LCD 이름
/// 맞추기 대기를 처리한다(2026-12-18 — 주기 확인 대신). 대기가 없으면 조회하지
/// 않는다. 같은 기기를 여러 곳이 들어도 대기열이 한 번만 보낸다.
class LcdNameSyncListener extends ConsumerWidget {
  const LcdNameSyncListener(
      {super.key, required this.deviceId, required this.child});

  final String deviceId;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen<bool?>(
        deviceLinkStatusProvider(deviceId)
            .select((s) => s.valueOrNull?.isOnline), (prev, next) {
      if (prev == false && next == true) {
        unawaited(ref.read(lcdNameSyncProvider).runOne(deviceId));
      }
    });
    return child;
  }
}
