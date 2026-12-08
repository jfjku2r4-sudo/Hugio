import 'dart:async';
import 'package:flutter/material.dart';
import '../l10n.dart';
import '../services/local_db.dart';
import '../services/sync_service.dart';
import '../widgets.dart';

/// خانة التعليقات: كل مستخدم يكتب تعليقًا، ويظهر لجميع مستخدمي التطبيق.
class CommentsScreen extends StatefulWidget {
  const CommentsScreen({super.key});

  @override
  State<CommentsScreen> createState() => _CommentsScreenState();
}

class _CommentsScreenState extends State<CommentsScreen> {
  final _ctrl = TextEditingController();
  final _scroll = ScrollController();
  List<Map<String, dynamic>> _comments = [];
  final Map<String, Map<String, dynamic>> _profiles = {};
  Map<String, dynamic>? _me;
  bool _loading = true;
  bool _sending = false;
  String? _error;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _init();
    _timer = Timer.periodic(const Duration(seconds: 10), (_) => _load(silent: true));
  }

  @override
  void dispose() {
    _timer?.cancel();
    _ctrl.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _init() async {
    _me = await LocalDB.instance.getCurrentUser();
    await _load();
  }

  Future<void> _load({bool silent = false}) async {
    if (!OnlineSyncService.isConfigured) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = tr(context, 'الاتصال الأونلاين غير مفعّل في هذه النسخة.', 'Online mode is not enabled in this build.');
        });
      }
      return;
    }
    try {
      final list = await OnlineSyncService.fetchComments();
      if (!mounted) return;
      final grew = list.length != _comments.length;
      setState(() {
        _comments = list;
        _loading = false;
        _error = null;
      });
      if (grew) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (_scroll.hasClients) _scroll.jumpTo(_scroll.position.maxScrollExtent);
        });
      }
      _loadProfiles(list);
    } catch (_) {
      if (mounted && !silent) {
        setState(() {
          _loading = false;
          _error = tr(context, 'تعذر تحميل التعليقات. تأكد من الإنترنت.', 'Could not load comments. Check your connection.');
        });
      }
    }
  }

  /// صور وتوثيق أصحاب التعليقات
  Future<void> _loadProfiles(List<Map<String, dynamic>> list) async {
    final codes = list.map((c) => c['code'].toString().toUpperCase()).toSet();
    var changed = false;
    for (final code in codes) {
      if (_profiles.containsKey(code)) continue;
      _profiles[code] = await OnlineSyncService.profileWithAvatar(code);
      changed = true;
    }
    if (changed && mounted) setState(() {});
  }

  Future<void> _send() async {
    final text = _ctrl.text.trim();
    if (text.isEmpty || _sending) return;
    final me = _me;
    if (me == null) return;
    setState(() => _sending = true);
    try {
      await OnlineSyncService.postComment(
        code: me['unique_code'].toString(),
        name: me['name'].toString(),
        text: text,
      );
      _ctrl.clear();
      await _load();
    } catch (_) {
      if (mounted) {
        toast(context, tr(context, 'تعذر إرسال التعليق. تأكد من الإنترنت وحاول مرة أخرى.', 'Could not post the comment. Check your connection.'));
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  String _when(String iso) {
    final d = DateTime.tryParse(iso)?.toLocal();
    if (d == null) return '';
    String two(int v) => v.toString().padLeft(2, '0');
    return '${d.year}-${two(d.month)}-${two(d.day)}  ${two(d.hour)}:${two(d.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: Text(tr(context, '💬 التعليقات', '💬 Comments'))),
      body: Column(
        children: [
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _error != null
                    ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(_error!, textAlign: TextAlign.center)))
                    : _comments.isEmpty
                        ? Center(
                            child: Padding(
                              padding: const EdgeInsets.all(24),
                              child: Text(
                                tr(context, 'لا توجد تعليقات بعد. كن أول من يعلّق!', 'No comments yet. Be the first!'),
                                textAlign: TextAlign.center,
                              ),
                            ),
                          )
                        : RefreshIndicator(
                            onRefresh: _load,
                            child: ListView.builder(
                              controller: _scroll,
                              padding: const EdgeInsets.all(12),
                              itemCount: _comments.length,
                              itemBuilder: (_, i) {
                                final c = _comments[i];
                                final code = c['code'].toString().toUpperCase();
                                final prof = _profiles[code] ?? const <String, dynamic>{};
                                final mine = _me != null && code == _me!['unique_code'].toString().toUpperCase();
                                final name = c['name'].toString();
                                return Card(
                                  color: mine ? cs.primaryContainer : null,
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                                  child: Padding(
                                    padding: const EdgeInsets.all(12),
                                    child: Row(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        UserAvatar(
                                          name: name,
                                          b64: prof['avatar']?.toString(),
                                          filePath: mine ? (_me?['cover_path'] ?? '').toString() : null,
                                          radius: 20,
                                        ),
                                        const SizedBox(width: 10),
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              NameWithBadge(
                                                name: name,
                                                verified: prof['verified'] == true,
                                                style: const TextStyle(fontWeight: FontWeight.bold),
                                              ),
                                              Text(_when(c['ts'].toString()),
                                                  style: const TextStyle(fontSize: 11, color: Colors.grey)),
                                              const SizedBox(height: 6),
                                              SelectableText(c['text'].toString(), style: const TextStyle(height: 1.5)),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.all(8),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _ctrl,
                      minLines: 1,
                      maxLines: 4,
                      maxLength: 400,
                      decoration: InputDecoration(
                        counterText: '',
                        hintText: tr(context, 'اكتب تعليقك...', 'Write a comment...'),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(24)),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filled(
                    onPressed: _sending ? null : _send,
                    icon: const Icon(Icons.send_rounded),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
