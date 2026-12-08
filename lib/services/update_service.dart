import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '../l10n.dart';
import '../widgets.dart';

/// فحص التحديثات من GitHub Releases (يعمل مع المستودع العام)
class UpdateService {
  static const int buildNumber = int.fromEnvironment('BUILD_NUMBER', defaultValue: 0);
  static const String repo = String.fromEnvironment('GH_REPO', defaultValue: '');
  static bool _shown = false;

  /// [manual] = true يعرض رسالة حتى لو لا يوجد تحديث
  static Future<void> check(BuildContext context, {bool manual = false}) async {
    if (!manual && _shown) return;
    if (repo.isEmpty || buildNumber == 0) {
      if (manual && context.mounted) {
        toast(context, tr(context, 'فحص التحديث متاح في النسخ المبنية من GitHub فقط', 'Update check works only in GitHub-built versions'));
      }
      return;
    }
    try {
      final res = await http
          .get(Uri.parse('https://api.github.com/repos/$repo/releases/latest'))
          .timeout(const Duration(seconds: 12));
      if (res.statusCode != 200) throw Exception('${res.statusCode}');
      final d = jsonDecode(res.body) as Map;
      final tag = (d['tag_name'] ?? '').toString();
      final latest = int.tryParse(tag.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0;
      String url = (d['html_url'] ?? '').toString();
      for (final a in (d['assets'] as List? ?? [])) {
        final u = (a['browser_download_url'] ?? '').toString();
        if (u.endsWith('.apk')) {
          url = u;
          break;
        }
      }
      if (!context.mounted) return;
      if (latest > buildNumber) {
        _shown = true;
        final go = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(tr(ctx, '🚀 يوجد تحديث جديد', '🚀 Update available')),
            content: Text(tr(ctx, 'نسخة جديدة (v$latest) متاحة. نسختك الحالية v$buildNumber. هل تريد التحديث الآن؟',
                'A new version (v$latest) is available. You have v$buildNumber. Update now?')),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr(ctx, 'لاحقًا', 'Later'))),
              FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tr(ctx, 'تحديث', 'Update'))),
            ],
          ),
        );
        if (go == true && context.mounted) openLink(context, url);
      } else if (manual) {
        toast(context, tr(context, '✅ أنت على آخر نسخة', '✅ You are up to date'));
      }
    } catch (_) {
      if (manual && context.mounted) {
        toast(context, tr(context, 'تعذر فحص التحديث', 'Could not check for updates'));
      }
    }
  }
}
