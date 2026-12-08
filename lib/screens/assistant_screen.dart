import 'dart:convert';
import 'package:flutter/material.dart';
import '../l10n.dart';
import '../services/ai_service.dart';
import '../services/local_db.dart';
import '../services/session.dart';
import '../widgets.dart';
import 'tool_hub_screen.dart';

/// قسم المساعد الذكي: محادثات حرة بدون ملفات، كل محادثة تُحفظ وتُستكمل لاحقًا
class AssistantHub extends StatelessWidget {
  const AssistantHub({super.key});

  @override
  Widget build(BuildContext context) {
    return ToolHubScreen(
      tool: 'assistant',
      title: tr(context, 'المساعد الذكي', 'AI Assistant'),
      icon: Icons.smart_toy_rounded,
      color: const Color(0xFF0EA5E9),
      newLabel: tr(context, 'محادثة جديدة مع المساعد', 'New chat with the assistant'),
      needsContent: false,
      onCreate: () async {
        await Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AssistantChatScreen()));
      },
      onOpen: (row) async {
        List<Map<String, String>> hist = [];
        try {
          final d = jsonDecode(row['body'].toString()) as List;
          hist = [
            for (final m in d) {'role': (m['role'] ?? 'user').toString(), 'text': (m['text'] ?? '').toString()}
          ];
        } catch (_) {}
        await Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => AssistantChatScreen(history: hist, outputId: row['id'] as int)));
      },
    );
  }
}

class AssistantChatScreen extends StatefulWidget {
  final List<Map<String, String>>? history;
  final int? outputId;
  const AssistantChatScreen({super.key, this.history, this.outputId});

  @override
  State<AssistantChatScreen> createState() => _AssistantChatScreenState();
}

class _AssistantChatScreenState extends State<AssistantChatScreen> {
  final _ctrl = TextEditingController();
  final _scroll = ScrollController();
  late List<Map<String, String>> _msgs;
  int? _outId;
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    _msgs = widget.history != null ? List<Map<String, String>>.from(widget.history!) : [];
    _outId = widget.outputId;
  }

  @override
  void dispose() {
    _ctrl.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _toBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(_scroll.position.maxScrollExtent,
            duration: const Duration(milliseconds: 250), curve: Curves.easeOut);
      }
    });
  }

  Future<void> _send() async {
    final q = _ctrl.text.trim();
    if (q.isEmpty || _sending) return;
    final ar = isAr(context);
    final cfg = await StudySession.cfg();
    if (!mounted) return;
    if (cfg == null) {
      toast(context, tr(context, 'أدخل مفتاح API من صفحة الإعدادات أولاً', 'Add your API key in Settings first'));
      return;
    }
    _ctrl.clear();
    setState(() => _sending = true);
    final future = ContentEngine.assistantReply(cfg, _msgs, q);
    setState(() {});
    _toBottom();
    try {
      await future;
      final body = jsonEncode(_msgs);
      if (_outId == null) {
        final t = q.length > 50 ? '${q.substring(0, 50)}…' : q;
        _outId = await LocalDB.instance.saveOutput(tool: 'assistant', title: t, body: body);
      } else {
        await LocalDB.instance.updateOutput(_outId!, body: body);
      }
    } catch (e) {
      if (mounted) {
        _ctrl.text = q;
        toast(context, ContentEngine.errText(e, ar));
      }
    } finally {
      if (mounted) setState(() => _sending = false);
      _toBottom();
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: Text(tr(context, 'المساعد الذكي', 'AI Assistant'))),
      body: Column(
        children: [
          Expanded(
            child: _msgs.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(32),
                      child: Text(
                        tr(context, 'اسألني عن أي شيء في دراستك — بدون الحاجة لرفع أي ملف.',
                            'Ask me anything about your studies — no files needed.'),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  )
                : ListView.builder(
                    controller: _scroll,
                    padding: const EdgeInsets.all(12),
                    itemCount: _msgs.length + (_sending ? 1 : 0),
                    itemBuilder: (_, i) {
                      if (i >= _msgs.length) {
                        return const Padding(
                          padding: EdgeInsets.all(12),
                          child: Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5)),
                          ),
                        );
                      }
                      final m = _msgs[i];
                      final mine = m['role'] == 'user';
                      return Align(
                        alignment: mine ? AlignmentDirectional.centerEnd : AlignmentDirectional.centerStart,
                        child: Container(
                          constraints: BoxConstraints(maxWidth: MediaQuery.of(context).size.width * 0.82),
                          margin: const EdgeInsets.symmetric(vertical: 4),
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: mine ? cs.primaryContainer : cs.surfaceContainerHighest,
                            borderRadius: BorderRadius.circular(18),
                          ),
                          child: SelectableText(m['text'] ?? '', style: const TextStyle(height: 1.6)),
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
                      controller: _ctrl,
                      minLines: 1,
                      maxLines: 4,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _send(),
                      decoration: InputDecoration(
                        hintText: tr(context, 'اكتب سؤالك...', 'Type your question...'),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(24)),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filled(onPressed: _sending ? null : _send, icon: const Icon(Icons.send_rounded)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
