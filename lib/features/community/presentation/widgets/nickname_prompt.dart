import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../../core/theme/app_styles.dart';
import '../../../../core/theme/glass_palette.dart';
import '../../../profile/domain/nickname_rule.dart';

enum NicknamePromptOutcome {
  /// 닉네임을 저장했다 → 게시.
  saved,

  /// 건너뛰기·빈 입력·중복 아닌 저장 실패 → 폴백("집사")으로 게시.
  skipped,

  /// 바깥을 눌러 닫았다 → 게시 취소(버튼을 다시 누르면 다시 묻는다).
  cancelled,
}

/// 게시 전 닉네임 유도 다이얼로그. 닉네임은 가입·커뮤니티 프로필과 같은
/// 10자 규칙이다. 저장이 중복(`user_profiles` 가드 트리거의 23505)으로 막히면
/// 다이얼로그를 닫지 않고 안내한 뒤 다시 입력받는다. 다른 저장 실패는 게시를
/// 막지 않는다(기존 동작).
Future<NicknamePromptOutcome> promptNicknameAndSave(
  BuildContext context, {
  required Future<void> Function(String nickname) save,
}) async {
  final result = await showDialog<NicknamePromptOutcome>(
    context: context,
    builder: (_) => _NicknamePromptDialog(save: save),
  );
  return result ?? NicknamePromptOutcome.cancelled;
}

class _NicknamePromptDialog extends StatefulWidget {
  const _NicknamePromptDialog({required this.save});

  final Future<void> Function(String nickname) save;

  @override
  State<_NicknamePromptDialog> createState() => _NicknamePromptDialogState();
}

class _NicknamePromptDialogState extends State<_NicknamePromptDialog> {
  final _controller = TextEditingController();
  String? _error;
  bool _saving = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _onSave() async {
    final name = _controller.text.trim();
    if (name.isEmpty) {
      Navigator.pop(context, NicknamePromptOutcome.skipped);
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.save(name);
      if (!mounted) return;
      Navigator.pop(context, NicknamePromptOutcome.saved);
    } on PostgrestException catch (e) {
      if (!mounted) return;
      if (e.code == '23505') {
        setState(() {
          _saving = false;
          _error = 'commu_profile_nickname_duplicate'.tr();
        });
        return;
      }
      Navigator.pop(context, NicknamePromptOutcome.skipped);
    } catch (_) {
      if (!mounted) return;
      Navigator.pop(context, NicknamePromptOutcome.skipped);
    }
  }

  @override
  Widget build(BuildContext context) {
    // 저장 중에는 바깥 탭·뒤로가기로 닫지 않는다 — 닫히면 게시는 취소되는데 저장은 계속된다.
    return PopScope(
      canPop: !_saving,
      child: AlertDialog(
        title: Text('community_nickname_prompt_title'.tr()),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('community_nickname_prompt_body'.tr(),
                style: context.glass.tileStatus),
            const SizedBox(height: AppStyles.spacing12),
            TextField(
              controller: _controller,
              autofocus: true,
              maxLength: kNicknameMaxLength,
              onChanged: (_) {
                if (_error != null) setState(() => _error = null);
              },
              decoration: InputDecoration(
                hintText: 'community_nickname_hint'.tr(),
                errorText: _error,
                isDense: true,
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: _saving
                ? null
                : () => Navigator.pop(context, NicknamePromptOutcome.skipped),
            child: Text('community_nickname_skip'.tr()),
          ),
          TextButton(
            onPressed: _saving ? null : _onSave,
            child: Text('community_nickname_save'.tr()),
          ),
        ],
      ),
    );
  }
}
