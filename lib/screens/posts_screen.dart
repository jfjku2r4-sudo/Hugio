import 'dart:async';
import 'package:flutter/material.dart';
import '../l10n.dart';
import '../services/local_db.dart';
import '../services/sync_service.dart';
import '../widgets.dart';

String _when(String iso) {
  final d = DateTime.tryParse(iso)?.toLocal();
  if (d == null) return '';
  String two(int n) => n.toString().padLeft(2, '0');
  return '${d.year}-${two(d.month)}-${two(d.day)}  ${two(d.hour)}:${two(d.minute)}';
}

/// رأس المنشور/الرد: الاسم + شارة التوثيق + كود المستخدم
class _Author extends StatelessWidget {
  final String name;
  final String code;
  final String ts;
  const _Author({required this.name, required this.code, required this.ts});

  @override
  Widget build(BuildContext context) {
    final verified = OnlineSyncService.isVerified(code);
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              NameWithBadge(
                name: name.isEmpty ? code : name,
                verified: verified,
                style: const TextStyle(fontWeight: FontWeight.bold),
              ),
              InkWell(
                onTap: () => copyText(context, code),
                child: Text('🆔 $code',
                    textDirection: TextDirection.ltr,
                    style: const TextStyle(fontSize: 12, color: Colors.grey)),
              ),
            ],
          ),
        ),
        Text(_when(ts), style: const TextStyle(fontSize: 11, color: Colors.grey)),
      ],
    );
  }
}

/// المنشورات: انشر منشورًا ويراه الجميع، ويمكن للآخرين الإعجاب والرد عليه.
class PostsScreen extends StatefulWidget {
  const PostsScreen({super.key});

  @override
  State<PostsScreen> createState() => _PostsScreenState();
}

class _PostsScreenState extends State<PostsScreen> {
  List<Map<String, dynamic>> _items = [];
  Map<String, Set<String>> _likes = {};
  Map<String, int> _hasReplies = {};
  Map<String, dynamic>? _me;
  bool _loading = true;
  bool _failed = false;
  Timer? _timer;

  String get _myCode => (_me?['unique_code'] ?? '').toString();

  @override
  void initState() {
    super.initState();
    _init();
    OnlineSyncService.changes.addListener(_onSync);
    _timer = Timer.periodic(const Duration(seconds: 20), (_) => _load(silent: true));
  }

  void _onSync() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _timer?.cancel();
    OnlineSyncService.changes.removeListener(_onSync);
    super.dispose();
  }

  Future<void> _init() async {
    _me = await LocalDB.instance.getCurrentUser();
    OnlineSyncService.refreshVerified(force: true);
    await _load();
  }

  Future<void> _load({bool silent = false}) async {
    if (!silent && mounted) setState(() => _loading = true);
    try {
      final posts = await OnlineSyncService.fetchComments();
      Map<String, Set<String>> likes = _likes;
      Map<String, int> reps = _hasReplies;
      try {
        likes = await OnlineSyncService.fetchLikes();
        reps = await OnlineSyncService.fetchReplyCounts();
      } catch (_) {}
      if (!mounted) return;
      setState(() {
        _items = posts;
        _likes = likes;
        _hasReplies = reps;
        _failed = false;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _failed = true;
        _loading = false;
      });
    }
  }

  Future<void> _toggleLike(String id) async {
    if (_myCode.isEmpty) return;
    final set = Set<String>.from(_likes[id] ?? {});
    final on = !set.contains(_myCode);
    on ? set.add(_myCode) : set.remove(_myCode);
    setState(() => _likes = {..._likes, id: set});
    try {
      await OnlineSyncService.setLike(id, _myCode, on);
    } catch (_) {
      if (!mounted) return;
      on ? set.remove(_myCode) : set.add(_myCode);
      setState(() => _likes = {..._likes, id: set});
      toast(context, tr(context, 'تعذر تسجيل الإعجاب. تأكد من الإنترنت.', 'Could not like. Check your connection.'));
    }
  }

  Future<void> _newPost() async {
    if (_me == null) return;
    final ctrl = TextEditingController();
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(16, 16, 16, MediaQuery.of(ctx).viewInsets.bottom + 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(tr(ctx, 'منشور جديد', 'New post'), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            const SizedBox(height: 10),
            TextField(
              controller: ctrl,
              autofocus: true,
              maxLength: 600,
              minLines: 3,
              maxLines: 8,
              decoration: InputDecoration(
                hintText: tr(ctx, 'بماذا تفكر؟', "What's on your mind?"),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(16)),
              ),
            ),
            const SizedBox(height: 8),
            FilledButton.icon(
              onPressed: () => Navigator.pop(ctx, true),
              icon: const Icon(Icons.send_rounded),
              label: Text(tr(ctx, 'نشر', 'Publish')),
            ),
          ],
        ),
      ),
    );
    final text = ctrl.text.trim();
    if (ok != true || text.isEmpty || !mounted) return;
    try {
      await OnlineSyncService.postComment(code: _myCode, name: (_me!['name'] ?? '').toString(), text: text);
      await _load(silent: true);
    } catch (_) {
      if (mounted) {
        toast(context, tr(context, 'تعذر النشر. تأكد من الإنترنت.', 'Could not publish. Check your connection.'));
      }
    }
  }

  Future<void> _open(Map<String, dynamic> post) async {
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => PostDetailScreen(post: post, me: _me),
    ));
    _load(silent: true);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(tr(context, 'المنشورات', 'Posts'), style: const TextStyle(fontWeight: FontWeight.bold)),
        centerTitle: true,
        actions: [IconButton(onPressed: () => _load(), icon: const Icon(Icons.refresh_rounded))],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _newPost,
        icon: const Icon(Icons.edit_rounded),
        label: Text(tr(context, 'منشور', 'Post')),
      ),
      body: Column(
        children: [
          if (!OnlineSyncService.isConfigured)
            Padding(
              padding: const EdgeInsets.all(12),
              child: Text(tr(context, 'الأونلاين غير مفعّل في هذه النسخة.', 'Online mode is not enabled in this build.')),
            ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : RefreshIndicator(
                    onRefresh: () => _load(silent: true),
                    child: _items.isEmpty
                        ? ListView(children: [
                            const SizedBox(height: 120),
                            Center(
                              child: Padding(
                                padding: const EdgeInsets.all(24),
                                child: Text(
                                  _failed
                                      ? tr(context, 'تعذر التحميل. اسحب للتحديث.', 'Could not load. Pull to refresh.')
                                      : tr(context, 'لا توجد منشورات بعد. انشر أول منشور 👋', 'No posts yet. Publish the first one 👋'),
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(color: Colors.grey),
                                ),
                              ),
                            ),
                          ])
                        : ListView.builder(
                            padding: const EdgeInsets.fromLTRB(12, 12, 12, 90),
                            itemCount: _items.length,
                            itemBuilder: (_, i) {
                              final p = _items[i];
                              final id = p['id'].toString();
                              final code = (p['code'] ?? '').toString();
                              final text = (p['text'] ?? '').toString();
                              final likes = _likes[id] ?? const <String>{};
                              final liked = likes.contains(_myCode);
                              final verified = OnlineSyncService.isVerified(code);
                              return Card(
                                color: verified ? cs.primaryContainer : null,
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(16),
                                  onTap: () => _open(p),
                                  onLongPress: () => copyText(context, text),
                                  child: Padding(
                                    padding: const EdgeInsets.all(12),
                                    child: Column(
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        _Author(name: (p['name'] ?? '').toString(), code: code, ts: (p['ts'] ?? '').toString()),
                                        const SizedBox(height: 8),
                                        Text(text, style: const TextStyle(height: 1.5)),
                                        const SizedBox(height: 6),
                                        Row(
                                          children: [
                                            TextButton.icon(
                                              onPressed: () => _toggleLike(id),
                                              icon: Icon(liked ? Icons.favorite : Icons.favorite_border,
                                                  color: liked ? Colors.red : null),
                                              label: Text('${likes.length}'),
                                            ),
                                            TextButton.icon(
                                              onPressed: () => _open(p),
                                              icon: const Icon(Icons.mode_comment_outlined),
                                              label: Text(_hasReplies.containsKey(id)
                                                  ? tr(context, 'الردود', 'Replies')
                                                  : tr(context, 'رد', 'Reply')),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                  ),
          ),
        ],
      ),
    );
  }
}

/// منشور + ردوده، مع كود صاحب المنشور وكود كل من رد
class PostDetailScreen extends StatefulWidget {
  final Map<String, dynamic> post;
  final Map<String, dynamic>? me;
  const PostDetailScreen({super.key, required this.post, required this.me});

  @override
  State<PostDetailScreen> createState() => _PostDetailScreenState();
}

class _PostDetailScreenState extends State<PostDetailScreen> {
  final _ctrl = TextEditingController();
  List<Map<String, dynamic>> _replies = [];
  bool _loading = true;
  bool _sending = false;
  Timer? _timer;

  String get _postId => widget.post['id'].toString();

  @override
  void initState() {
    super.initState();
    _load();
    _timer = Timer.periodic(const Duration(seconds: 15), (_) => _load(silent: true));
  }

  @override
  void dispose() {
    _timer?.cancel();
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _load({bool silent = false}) async {
    try {
      final r = await OnlineSyncService.fetchReplies(_postId);
      if (mounted) setState(() => _replies = r);
    } catch (_) {}
    if (mounted && _loading) setState(() => _loading = false);
  }

  Future<void> _send() async {
    final text = _ctrl.text.trim();
    final me = widget.me;
    if (text.isEmpty || _sending || me == null) return;
    setState(() => _sending = true);
    try {
      await OnlineSyncService.postReply(
        postId: _postId,
        code: (me['unique_code'] ?? '').toString(),
        name: (me['name'] ?? '').toString(),
        text: text,
      );
      _ctrl.clear();
      await _load(silent: true);
    } catch (_) {
      if (mounted) {
        toast(context, tr(context, 'تعذر إرسال الرد. تأكد من الإنترنت.', 'Could not reply. Check your connection.'));
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final p = widget.post;
    return Scaffold(
      appBar: AppBar(title: Text(tr(context, 'المنشور', 'Post'))),
      body: Column(
        children: [
          Expanded(
            child: ListView(
              padding: const EdgeInsets.all(12),
              children: [
                Card(
                  color: cs.primaryContainer,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _Author(
                            name: (p['name'] ?? '').toString(),
                            code: (p['code'] ?? '').toString(),
                            ts: (p['ts'] ?? '').toString()),
                        const SizedBox(height: 8),
                        SelectableText((p['text'] ?? '').toString(), style: const TextStyle(height: 1.5)),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Text(tr(context, '💬 الردود (${_replies.length})', '💬 Replies (${_replies.length})'),
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                const SizedBox(height: 6),
                if (_loading)
                  const Padding(padding: EdgeInsets.all(20), child: Center(child: CircularProgressIndicator()))
                else if (_replies.isEmpty)
                  Padding(
                    padding: const EdgeInsets.all(20),
                    child: Text(tr(context, 'لا توجد ردود بعد.', 'No replies yet.'),
                        textAlign: TextAlign.center, style: const TextStyle(color: Colors.grey)),
                  ),
                for (final r in _replies)
                  Card(
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _Author(
                              name: (r['name'] ?? '').toString(),
                              code: (r['code'] ?? '').toString(),
                              ts: (r['ts'] ?? '').toString()),
                          const SizedBox(height: 6),
                          SelectableText((r['text'] ?? '').toString()),
                        ],
                      ),
                    ),
                  ),
              ],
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
                      maxLength: 600,
                      minLines: 1,
                      maxLines: 4,
                      decoration: InputDecoration(
                        counterText: '',
                        hintText: tr(context, 'اكتب ردك...', 'Write a reply...'),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(24)),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filled(onPressed: _sending ? null : _send, icon: const Icon(Icons.send)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
