import 'dart:convert';
import 'package:flutter/material.dart';
import 'l10n.dart';
import 'services/local_db.dart';
import 'widgets.dart';

/// عنوان + وصف لصف محفوظ في قائمة "النتائج السابقة"
class SavedLabel {
  final String title;
  final String subtitle;
  const SavedLabel(this.title, this.subtitle);
}

String savedStamp(Map<String, dynamic> r) {
  final t = r['created_at'].toString().replaceFirst('T', ' ');
  return t.length >= 16 ? t.substring(0, 16) : t;
}

/// وصف افتراضي: العنوان المحفوظ + التاريخ + بداية النص
SavedLabel defaultLabel(Map<String, dynamic> r) {
  var preview = '';
  try {
    final d = jsonDecode(r['data'].toString());
    if (d is Map && d['blocks'] is List && (d['blocks'] as List).isNotEmpty) {
      preview = ((d['blocks'] as List).first as Map)['x'].toString();
    }
  } catch (_) {
    preview = r['data'].toString();
  }
  preview = preview.replaceAll(RegExp(r'\s+'), ' ').trim();
  if (preview.length > 60) preview = '${preview.substring(0, 60)}…';
  final t = r['title'].toString();
  return SavedLabel(t.isEmpty ? '—' : t, preview.isEmpty ? savedStamp(r) : '${savedStamp(r)}  •  $preview');
}

/// ترميز كتل النص (ResultBlock) لتُحفظ في قاعدة البيانات
String encodeBlocks(List<ResultBlock> blocks, {String file = 'result.txt', String? hint}) {
  return jsonEncode({
    'file': file,
    'hint': hint,
    'blocks': [
      for (final b in blocks) {'t': b.title, 'x': b.text}
    ],
  });
}

/// يبني شاشة العرض من صف محفوظ بصيغة encodeBlocks (أو نص عادي)
ResultScreen resultScreenFromRow(Map<String, dynamic> row, {String? title}) {
  final raw = row['data'].toString();
  try {
    final d = jsonDecode(raw);
    if (d is Map && d['blocks'] is List) {
      return ResultScreen(
        title: title ?? row['title'].toString(),
        blocks: [
          for (final b in d['blocks'] as List)
            ResultBlock((b as Map)['t'].toString(), b['x'].toString())
        ],
        fileName: (d['file'] ?? 'result.txt').toString(),
        hint: d['hint'] == null ? null : d['hint'].toString(),
      );
    }
  } catch (_) {}
  return ResultScreen(title: title ?? row['title'].toString(), blocks: [ResultBlock('', raw)]);
}

/// يحفظ نتيجة نصية للمحتوى الحالي. لا ترمي أخطاء؛ ترجع رقم الصف أو null.
Future<int?> saveBlocksResult(
  int? contentId,
  String kind,
  String title,
  List<ResultBlock> blocks, {
  String file = 'result.txt',
  String? hint,
}) async {
  if (contentId == null) return null;
  try {
    return await LocalDB.instance
        .saveResult(contentId, kind, title, encodeBlocks(blocks, file: file, hint: hint));
  } catch (_) {
    return null;
  }
}

/// زر الأداة: لو فيه نتائج قديمة محفوظة يعرضها مع زر "إنشاء جديد"،
/// وإلا ينشئ نتيجة جديدة مباشرة.
Future<void> showSavedOrCreate(
  BuildContext context, {
  required int? contentId,
  required String kind,
  required String heading,
  required String newLabel,
  required Future<void> Function() onNew,
  required Future<void> Function(Map<String, dynamic> row) onOpen,
  SavedLabel Function(Map<String, dynamic> row)? describe,
}) async {
  if (contentId == null) {
    await onNew();
    return;
  }
  final rows = List<Map<String, dynamic>>.from(await LocalDB.instance.getResults(contentId, kind));
  if (!context.mounted) return;
  if (rows.isEmpty) {
    await onNew();
    return;
  }
  final desc = describe ?? defaultLabel;
  final choice = await showModalBottomSheet<Object>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (ctx) => StatefulBuilder(builder: (ctx, setSheet) {
      return SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.75),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Text(heading, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
              ),
              ListTile(
                leading: const CircleAvatar(child: Icon(Icons.add_rounded)),
                title: Text(newLabel, style: const TextStyle(fontWeight: FontWeight.bold)),
                onTap: () => Navigator.pop(ctx, 'new'),
              ),
              const Divider(height: 1),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final r in rows)
                      ListTile(
                        leading: const Icon(Icons.history_rounded),
                        title: Text(desc(r).title, maxLines: 1, overflow: TextOverflow.ellipsis),
                        subtitle: Text(desc(r).subtitle, maxLines: 2, overflow: TextOverflow.ellipsis),
                        trailing: IconButton(
                          tooltip: tr(ctx, 'حذف', 'Delete'),
                          icon: const Icon(Icons.delete_outline, color: Colors.red),
                          onPressed: () async {
                            await LocalDB.instance.deleteResult(r['id'] as int);
                            rows.removeWhere((x) => x['id'] == r['id']);
                            setSheet(() {});
                          },
                        ),
                        onTap: () => Navigator.pop(ctx, r),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }),
  );
  if (choice == null || !context.mounted) return;
  if (choice is Map<String, dynamic>) {
    await onOpen(choice);
  } else {
    await onNew();
  }
}
