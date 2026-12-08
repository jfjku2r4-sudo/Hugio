import 'dart:convert';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../chat_themes.dart';
import '../l10n.dart';
import '../services/ai_service.dart';
import '../services/local_db.dart';
import '../services/session.dart';
import '../services/sync_service.dart';
import '../widgets.dart';
import 'quiz_screens.dart';

class FriendsChallengeScreen extends StatefulWidget {
  const FriendsChallengeScreen({super.key});

  @override
  State<FriendsChallengeScreen> createState() => _FriendsChallengeScreenState();
}

class _FriendsChallengeScreenState extends State<FriendsChallengeScreen> {
  Map<String, dynamic>? _me;
  List<Map<String, dynamic>> _friends = [];
  List<Map<String, dynamic>> _challenges = [];
  final _codeCtrl = TextEditingController();
  final _nameCtrl = TextEditingController();
  final Map<String, Map<String, dynamic>> _profiles = {};
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _refresh();
    OnlineSyncService.changes.addListener(_refresh);
  }

  @override
  void dispose() {
    OnlineSyncService.changes.removeListener(_refresh);
    _codeCtrl.dispose();
    _nameCtrl.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    final u = await LocalDB.instance.getCurrentUser();
    final f = await LocalDB.instance.getFriends();
    final c = await LocalDB.instance.getChallenges();
    if (!mounted) return;
    setState(() {
      _me = u;
      _friends = f;
      _challenges = c;
    });
    _loadProfiles();
  }

  /// صور وتوثيق الأصدقاء من السحابة
  Future<void> _loadProfiles() async {
    var changed = false;
    for (final f in _friends) {
      final code = f['friend_code'].toString();
      if (_profiles.containsKey(code)) continue;
      _profiles[code] = await OnlineSyncService.profileWithAvatar(code);
      changed = true;
    }
    if (changed && mounted) setState(() {});
  }

  String get _myCode => (_me?['unique_code'] ?? '').toString();

  Future<void> _addFriend() async {
    final code = _codeCtrl.text.trim().toUpperCase();
    var name = _nameCtrl.text.trim();

    if (!OnlineSyncService.codePattern.hasMatch(code)) {
      toast(context, tr(context, 'الرقم غير صحيح. الصيغة: حرفان ثم شرطة ثم 6 أرقام (مثال: AB-492011)',
          'Invalid number. Format: two letters, a dash, 6 digits (e.g. AB-492011)'));
      return;
    }
    if (code == _myCode) {
      toast(context, tr(context, 'ده رقمك أنت 😄', 'That is your own number 😄'));
      return;
    }

    if (OnlineSyncService.isConfigured) {
      try {
        final profile = await OnlineSyncService.lookupUserByCode(code);
        if (!mounted) return;
        if (profile == null) {
          toast(context, tr(context, 'هذا الرقم غير مسجل. تأكد منه مع صديقك.', 'This number is not registered. Check it with your friend.'));
          return;
        }
        if (name.isEmpty) name = (profile['name'] ?? code).toString();
      } catch (_) {
        if (mounted) toast(context, tr(context, 'تعذر الاتصال بالإنترنت، حاول مرة أخرى.', 'No connection, please try again.'));
        return;
      }
    } else if (name.isEmpty) {
      toast(context, tr(context, 'اكتب اسم الصديق', "Enter your friend's name"));
      return;
    }

    await LocalDB.instance.addFriend(code, name);
    _codeCtrl.clear();
    _nameCtrl.clear();
    await _refresh();
  }

  /// يختار أسئلة التحدي: آخر اختبار تم إنشاؤه، أو إنشاء أسئلة جديدة من المحتوى الحالي
  Future<List<Map<String, dynamic>>?> _pickChallengeQuestions() async {
    final ss = StudySession.I;
    final hasQuiz = ss.quizzes.isNotEmpty;
    final hasContent = ss.hasContent;
    if (!hasQuiz && !hasContent) {
      toast(context, tr(context, 'أنشئ اختبارًا أو استخرج محتوى من الاستوديو أولاً', 'Create a quiz or extract content in the Studio first'));
      return null;
    }
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              enabled: hasQuiz,
              leading: const Icon(Icons.history_edu_rounded),
              title: Text(tr(ctx, 'آخر اختبار أنشأته', 'The last quiz I created')),
              onTap: hasQuiz ? () => Navigator.pop(ctx, 'quiz') : null,
            ),
            ListTile(
              enabled: hasContent,
              leading: const Icon(Icons.auto_awesome_rounded),
              title: Text(tr(ctx, 'أسئلة جديدة من المحتوى الحالي', 'New questions from current content')),
              subtitle: Text(tr(ctx, 'تختار عدد الأسئلة (1 – 30)', 'You choose the number (1–30)')),
              onTap: hasContent ? () => Navigator.pop(ctx, 'new') : null,
            ),
          ],
        ),
      ),
    );
    if (choice == null || !mounted) return null;
    if (choice == 'quiz') {
      final all = ss.quizzes.values.expand((x) => x).toList();
      final n = await _askCount(all.length > 30 ? 30 : all.length);
      if (n == null || !mounted) return null;
      return all.take(n).toList();
    }
    final n = await _askCount(30);
    if (n == null || !mounted) return null;
    final cfg = await StudySession.cfg();
    if (!mounted) return null;
    if (cfg == null) {
      toast(context, tr(context, 'أدخل مفتاح API من صفحة الإعدادات أولاً', 'Add your API key in Settings first'));
      return null;
    }
    return ContentEngine.genQuiz(cfg, ss.content, 'medium', n, ss.history);
  }

  /// يسأل عن عدد أسئلة التحدي (من 1 إلى [max])
  Future<int?> _askCount(int max) async {
    if (max < 1) return null;
    var n = max < 5 ? max : 5;
    return showDialog<int>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(tr(ctx, 'عدد أسئلة التحدي', 'Number of challenge questions')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('$n', style: const TextStyle(fontSize: 34, fontWeight: FontWeight.bold)),
              if (max > 1)
                Slider(
                  value: n.toDouble(),
                  min: 1,
                  max: max.toDouble(),
                  divisions: max > 1 ? max - 1 : null,
                  label: '$n',
                  onChanged: (v) => setD(() => n = v.round()),
                ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr(ctx, 'إلغاء', 'Cancel'))),
            FilledButton(onPressed: () => Navigator.pop(ctx, n), child: Text(tr(ctx, 'إرسال التحدي', 'Send challenge'))),
          ],
        ),
      ),
    );
  }

  Future<void> _createChallenge(String friendCode) async {
    final ar = isAr(context);
    setState(() => _busy = true);
    try {
      final qs = await _pickChallengeQuestions();
      if (qs == null || qs.isEmpty || !mounted) return;
      final challengeCode = 'CH-${1000 + Random().nextInt(9000)}';
      final payload = jsonEncode(qs);
      final title = ar ? 'تحدي مراجعة' : 'Review challenge';
      final body = ar
          ? '⚔️ أرسلت لك تحدياً في الاختبارات! كود التحدي: $challengeCode'
          : '⚔️ I sent you a quiz challenge! Challenge code: $challengeCode';
      try {
        await OnlineSyncService.pushMessage(
          toCode: friendCode,
          fromCode: _myCode,
          body: body,
          type: 'challenge',
          payload: payload,
          challengeCode: challengeCode,
          title: title,
        );
      } catch (_) {
        if (mounted) toast(context, tr(context, 'تعذر إرسال التحدي. تأكد من الإنترنت وحاول مرة أخرى.', 'Could not send the challenge. Check your connection.'));
        return;
      }
      await LocalDB.instance.saveChallenge(challengeCode, title, payload, 0, friendCode);
      await LocalDB.instance.sendMessage(
        friendCode: friendCode,
        senderCode: _myCode,
        body: body,
        msgType: 'challenge',
        challengePayload: payload,
      );
      await _refresh();
      if (mounted) toast(context, tr(context, 'تم إرسال التحدي ($challengeCode) إلى الصديق!', 'Challenge ($challengeCode) sent!'));
    } catch (e) {
      if (mounted) toast(context, ContentEngine.errText(e, ar));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _playChallenge(Map<String, dynamic> ch) async {
    final ar = isAr(context);
    final decoded = jsonDecode(ch['quiz_json'].toString()) as List;
    final qs = decoded.map((e) => Map<String, dynamic>.from(e as Map)).toList();
    final code = ch['challenge_code'].toString();
    final opponent = ch['opponent_code'].toString();
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => QuizPlayerScreen(
        questions: qs,
        title: ch['title'].toString(),
        maxHints: 1,
        onFinished: (score) async {
          await LocalDB.instance.updateChallenge(code, myScore: score, status: 'played');
          try {
            await OnlineSyncService.pushMessage(
              toCode: opponent,
              fromCode: _myCode,
              body: ar
                  ? '🏁 أنهيت التحدي $code بنتيجة $score/${qs.length}'
                  : '🏁 I finished challenge $code with $score/${qs.length}',
              type: 'challenge_result',
              payload: '$score',
              challengeCode: code,
            );
          } catch (_) {}
          await _refresh();
        },
      ),
    ));
    await _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final myCode = _myCode.isEmpty ? '---' : _myCode;
    final cs = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: Text(tr(context, 'الأصدقاء والتحديات', 'Friends & Challenges'))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (!OnlineSyncService.isConfigured) const _OfflineBanner(),
          GradientCard(
            colors: [cs.secondary, cs.primary],
            child: Row(
              children: [
                const Icon(Icons.qr_code_2, color: Colors.white, size: 42),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(tr(context, 'رقمك الفريد للتواصل مع الأصدقاء:', 'Your unique number for friends:'),
                          style: const TextStyle(color: Colors.white70)),
                      Text(
                        myCode,
                        textDirection: TextDirection.ltr,
                        style: const TextStyle(color: Colors.white, fontSize: 24, fontWeight: FontWeight.bold, letterSpacing: 1.5),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: myCode));
                    toast(context, tr(context, 'تم نسخ رقمك الخاص', 'Your number was copied'));
                  },
                  icon: const Icon(Icons.copy, color: Colors.white),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Card(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(tr(context, '➕ إضافة صديق عبر رقمه الخاص', '➕ Add a friend by their number'),
                      style: const TextStyle(fontWeight: FontWeight.bold)),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _codeCtrl,
                          textCapitalization: TextCapitalization.characters,
                          textDirection: TextDirection.ltr,
                          decoration: const InputDecoration(hintText: 'AB-492011'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: _nameCtrl,
                          decoration: InputDecoration(hintText: tr(context, 'الاسم (اختياري)', 'Name (optional)')),
                        ),
                      ),
                      IconButton.filled(onPressed: _addFriend, icon: const Icon(Icons.person_add)),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          Text(tr(context, '💬 قائمة الأصدقاء', '💬 Friends'),
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
          if (_friends.isEmpty)
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text(tr(context, 'أضف صديقك برقمه وابدأ المحادثة والتحدي.', 'Add a friend by number to chat and challenge.'),
                  textAlign: TextAlign.center, style: const TextStyle(color: Colors.grey)),
            ),
          for (final f in _friends)
            Card(
              child: ListTile(
                leading: UserAvatar(
                  name: f['friend_name'].toString(),
                  b64: _profiles[f['friend_code'].toString()]?['avatar']?.toString(),
                ),
                title: NameWithBadge(
                  name: f['friend_name'].toString(),
                  verified: _profiles[f['friend_code'].toString()]?['verified'] == true,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: Text('${f['friend_code']}', textDirection: TextDirection.ltr),
                trailing: Wrap(
                  spacing: 4,
                  children: [
                    IconButton(
                      tooltip: tr(context, 'محادثة', 'Chat'),
                      icon: const Icon(Icons.chat, color: Colors.teal),
                      onPressed: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => FriendChatScreen(
                            friendCode: f['friend_code'].toString(),
                            friendName: f['friend_name'].toString(),
                            myCode: _myCode,
                          ),
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip: tr(context, 'تحدي اختبار', 'Quiz challenge'),
                      icon: const Icon(Icons.sports_esports, color: Colors.deepOrange),
                      onPressed: _busy ? null : () => _createChallenge(f['friend_code'].toString()),
                    ),
                  ],
                ),
              ),
            ),
          if (_busy) const Padding(padding: EdgeInsets.all(8), child: LinearProgressIndicator()),
          const SizedBox(height: 16),
          Text(tr(context, '🏆 سجل التحديات', '🏆 Challenges'),
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
          for (final ch in _challenges)
            Card(
              child: ListTile(
                leading: const Icon(Icons.emoji_events, color: Colors.amber),
                title: Text('${ch['title']} (${ch['challenge_code']})'),
                subtitle: Text(
                    '${tr(context, 'ضد', 'vs')}: ${ch['opponent_code']}\n${tr(context, 'نتيجتك', 'You')}: ${ch['my_score']}  |  ${tr(context, 'نتيجته', 'Them')}: ${ch['status'] == 'done' || ch['opponent_score'] > 0 ? ch['opponent_score'] : '—'}'),
                isThreeLine: true,
                trailing: FilledButton(
                  onPressed: () => _playChallenge(ch),
                  child: Text(tr(context, 'ابدأ', 'Play')),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _OfflineBanner extends StatelessWidget {
  const _OfflineBanner();

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.amber.withAlpha(70),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Text(tr(
        context,
        '⚠️ الاتصال الأونلاين غير مفعّل في هذه النسخة، فالرسائل لن تصل للأصدقاء. راجع README_AR.md لإعداد السيرفر.',
        '⚠️ Online mode is not enabled in this build, so messages will not reach friends. See README_AR.md to set up the server.',
      )),
    );
  }
}

class FriendChatScreen extends StatefulWidget {
  final String friendCode;
  final String friendName;
  final String myCode;
  const FriendChatScreen({
    super.key,
    required this.friendCode,
    required this.friendName,
    required this.myCode,
  });

  @override
  State<FriendChatScreen> createState() => _FriendChatScreenState();
}

class _FriendChatScreenState extends State<FriendChatScreen> {
  final _msgCtrl = TextEditingController();
  final _scroll = ScrollController();
  List<Map<String, dynamic>> _msgs = [];
  Map<String, dynamic> _profile = const {};
  ChatTheme _theme = kChatThemes.first;
  bool _sending = false;

  String get _themeKey => 'chat_theme_${widget.friendCode}';

  @override
  void initState() {
    super.initState();
    _load();
    _loadTheme();
    OnlineSyncService.profileWithAvatar(widget.friendCode).then((p) {
      if (mounted) setState(() => _profile = p);
    });
    OnlineSyncService.changes.addListener(_load);
  }

  @override
  void dispose() {
    OnlineSyncService.changes.removeListener(_load);
    _msgCtrl.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _loadTheme() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final id = prefs.getString(_themeKey);
      if (mounted) setState(() => _theme = chatThemeById(id));
    } catch (_) {}
  }

  Future<void> _setTheme(ChatTheme t) async {
    setState(() => _theme = t);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_themeKey, t.id);
    } catch (_) {}
  }

  void _pickTheme() {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(tr(ctx, '🎨 ثيم المحادثة', '🎨 Chat theme'),
                  style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final t in kChatThemes)
                    ChoiceChip(
                      avatar: t.useScheme
                          ? null
                          : CircleAvatar(backgroundColor: t.mine, radius: 8),
                      label: Text(isAr(ctx) ? t.ar : t.en),
                      selected: _theme.id == t.id,
                      onSelected: (_) {
                        _setTheme(t);
                        Navigator.pop(ctx);
                      },
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _load() async {
    final m = await LocalDB.instance.getMessages(widget.friendCode);
    if (!mounted) return;
    setState(() => _msgs = m);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.jumpTo(_scroll.position.maxScrollExtent);
      }
    });
  }

  Future<void> _send() async {
    final txt = _msgCtrl.text.trim();
    if (txt.isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      // نرسل أونلاين أولاً؛ لو فشل نترك النص في الخانة ليعيد المحاولة
      await OnlineSyncService.pushMessage(
        toCode: widget.friendCode,
        fromCode: widget.myCode,
        body: txt,
      );
      _msgCtrl.clear();
      await LocalDB.instance.sendMessage(
        friendCode: widget.friendCode,
        senderCode: widget.myCode,
        body: txt,
      );
      await _load();
    } catch (_) {
      if (mounted) {
        toast(context, tr(context, 'تعذر إرسال الرسالة. تأكد من الإنترنت وحاول مرة أخرى.', 'Could not send. Check your connection and try again.'));
      }
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  /// نسخ نص من المحادثة: رسالة كاملة، أو تحديد جزء منها، أو المحادثة كلها
  void _messageMenu(Map<String, dynamic> m) {
    final body = m['body'].toString();
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.copy_rounded),
              title: Text(tr(ctx, 'نسخ الرسالة', 'Copy message')),
              onTap: () {
                Navigator.pop(ctx);
                copyText(context, body);
              },
            ),
            ListTile(
              leading: const Icon(Icons.select_all_rounded),
              title: Text(tr(ctx, 'تحديد جزء من النص ونسخه', 'Select part of the text')),
              onTap: () {
                Navigator.pop(ctx);
                _selectDialog(body);
              },
            ),
          ],
        ),
      ),
    );
  }

  void _selectDialog(String body) {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        content: SingleChildScrollView(child: SelectableText(body, style: const TextStyle(height: 1.6))),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr(ctx, 'إغلاق', 'Close'))),
          FilledButton(
            onPressed: () {
              Navigator.pop(ctx);
              copyText(context, body);
            },
            child: Text(tr(ctx, 'نسخ الكل', 'Copy all')),
          ),
        ],
      ),
    );
  }

  String get _wholeChat {
    final me = tr(context, 'أنا', 'Me');
    return _msgs
        .map((m) => '${m['sender_code'] == widget.myCode ? me : widget.friendName}: ${m['body']}')
        .join('\n');
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final bg = _theme.useScheme ? null : _theme.bg;
    final mineColor = _theme.useScheme ? cs.primaryContainer : _theme.mine;
    final theirsColor = _theme.useScheme ? cs.surfaceContainerHighest : _theme.theirs;
    final mineText = _theme.useScheme ? cs.onPrimaryContainer : _theme.mineText;
    final theirsText = _theme.useScheme ? cs.onSurface : _theme.theirsText;
    final dark = bg != null && bg.computeLuminance() < 0.3;

    return Scaffold(
      backgroundColor: bg,
      appBar: AppBar(
        title: Row(
          children: [
            UserAvatar(name: widget.friendName, b64: _profile['avatar']?.toString(), radius: 17),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  NameWithBadge(
                    name: widget.friendName,
                    verified: _profile['verified'] == true,
                    style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
                  ),
                  Text(widget.friendCode,
                      textDirection: TextDirection.ltr, style: const TextStyle(fontSize: 11)),
                ],
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: tr(context, 'ثيم المحادثة', 'Chat theme'),
            icon: const Icon(Icons.palette_outlined),
            onPressed: _pickTheme,
          ),
          IconButton(
            tooltip: tr(context, 'نسخ المحادثة', 'Copy chat'),
            icon: const Icon(Icons.copy_all_rounded),
            onPressed: _msgs.isEmpty ? null : () => copyText(context, _wholeChat),
          ),
        ],
      ),
      body: Column(
        children: [
          if (!OnlineSyncService.isConfigured)
            const Padding(padding: EdgeInsets.all(12), child: _OfflineBanner()),
          Expanded(
            child: ListView.builder(
              controller: _scroll,
              padding: const EdgeInsets.all(12),
              itemCount: _msgs.length,
              itemBuilder: (_, i) {
                final m = _msgs[i];
                final isMine = m['sender_code'] == widget.myCode;
                final bubble = GestureDetector(
                  onLongPress: () => _messageMenu(m),
                  child: Container(
                    constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.72),
                    margin: const EdgeInsets.symmetric(vertical: 4, horizontal: 6),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: isMine ? mineColor : theirsColor,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: Text(m['body'].toString(),
                        style: TextStyle(color: isMine ? mineText : theirsText, height: 1.45)),
                  ),
                );
                return Align(
                  alignment: isMine ? AlignmentDirectional.centerEnd : AlignmentDirectional.centerStart,
                  child: isMine
                      ? bubble
                      : Row(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            UserAvatar(name: widget.friendName, b64: _profile['avatar']?.toString(), radius: 14),
                            Flexible(child: bubble),
                          ],
                        ),
                );
              },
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
                      controller: _msgCtrl,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _send(),
                      style: TextStyle(color: dark ? Colors.white : null),
                      decoration: InputDecoration(
                        hintText: tr(context, 'اكتب رسالتك...', 'Type a message...'),
                        hintStyle: TextStyle(color: dark ? Colors.white54 : null),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(24)),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filled(
                    onPressed: _sending ? null : _send,
                    icon: const Icon(Icons.send),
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
