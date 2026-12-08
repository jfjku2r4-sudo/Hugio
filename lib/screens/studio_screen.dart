import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'dart:convert';
import 'package:pdf/widgets.dart' as pw;
import '../l10n.dart';
import '../saved_results.dart';
import '../services/ai_service.dart';
import '../services/local_db.dart';
import '../services/session.dart';
import '../services/text_utils.dart';
import '../widgets.dart';
import 'chat_screen.dart';
import 'questions_screen.dart';
import 'quiz_screens.dart';
import 'search_screen.dart';

class StudioScreen extends StatefulWidget {
  const StudioScreen({super.key});

  @override
  State<StudioScreen> createState() => _StudioScreenState();
}

class _StudioScreenState extends State<StudioScreen> {
  final _ss = StudySession.I;
  final _ytCtrl = TextEditingController();
  bool _busy = false;
  String _status = '';

  @override
  void initState() {
    super.initState();
    _ss.addListener(_onChange);
  }

  @override
  void dispose() {
    _ss.removeListener(_onChange);
    _ytCtrl.dispose();
    super.dispose();
  }

  void _onChange() {
    if (mounted) setState(() {});
  }

  // ------------------------------------------------------------ مساعدات

  Future<AiCfg?> _cfg() async {
    final c = await StudySession.cfg();
    if (c == null && mounted) {
      toast(context, tr(context, 'أدخل مفتاح API من صفحة الإعدادات أولاً', 'Add your API key in Settings first'));
    }
    return c;
  }

  /// يشغّل مهمة طويلة مع مؤشر تقدم ومعالجة أخطاء موحدة
  Future<void> _run(String status, Future<void> Function() job) async {
    final ar = isAr(context);
    setState(() {
      _busy = true;
      _status = status;
    });
    try {
      await job();
    } catch (e) {
      if (mounted) toast(context, ContentEngine.errText(e, ar));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _push(Widget w) => Navigator.of(context).push(MaterialPageRoute(builder: (_) => w));

  String _mimeFor(String ext) {
    switch (ext.toLowerCase()) {
      case 'pdf':
        return 'application/pdf';
      case 'png':
        return 'image/png';
      case 'webp':
        return 'image/webp';
      case 'mp4':
        return 'video/mp4';
      case 'mov':
        return 'video/quicktime';
      case 'mkv':
        return 'video/x-matroska';
      case 'webm':
        return 'video/webm';
      case 'avi':
        return 'video/x-msvideo';
      case '3gp':
        return 'video/3gpp';
      default:
        return 'image/jpeg';
    }
  }

  // ------------------------------------------------------------ الاستخراج

  Future<void> _pickFiles() async {
    final cfg = await _cfg();
    if (cfg == null) return;
    final res = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['pdf', 'jpg', 'jpeg', 'png', 'webp'],
      allowMultiple: true,
    );
    if (res == null || res.files.isEmpty || !mounted) return;
    final ar = isAr(context);
    await _run(tr(context, 'جارٍ تحليل الملفات واستخراج المحتوى...', 'Analyzing files and extracting content...'),
        () async {
      var items = <FileItem>[];
      for (final f in res.files) {
        final p = f.path;
        if (p == null) continue;
        final ext = (f.extension ?? p.split('.').last).toLowerCase();
        items.add(FileItem(await File(p).readAsBytes(), _mimeFor(ext), f.name));
      }
      if (items.isEmpty) return;
      items = await ContentEngine.prepareImages(items);
      final raw = await ContentEngine.extractFiles(cfg, items);
      final allImg = items.every((f) => f.isImage);
      var units = parsePages(raw, allImg ? (ar ? 'صورة' : 'Image') : (ar ? 'صفحة' : 'Page'));
      units = units.where((u) => u.text.isNotEmpty).toList();
      if (units.isEmpty) throw Exception(ar ? 'لم أجد نصًا في الملفات.' : 'No text found in the files.');
      _ss.setContent(newUnits: units, kind: allImg ? 'image' : 'page', src: 'files', newFiles: items);
      _ss.contentId = await LocalDB.instance
          .saveContent(items.map((f) => f.name).join(' + '), 'files', _ss.storageText);
      if (mounted) {
        toast(context, ar ? '✅ تم استخراج ${_ss.content.length} حرف' : '✅ Extracted ${_ss.content.length} characters');
      }
    });
  }

  Future<void> _pickVideo() async {
    final cfg = await _cfg();
    if (cfg == null) return;
    final res = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['mp4', 'mov', 'mkv', 'webm', 'avi', '3gp'],
    );
    final path = res?.files.single.path;
    if (res == null || path == null || !mounted) return;
    final ext = (res.files.single.extension ?? path.split('.').last);
    final ar = isAr(context);
    await _run(
        tr(context, 'جارٍ رفع الفيديو وتحليله... قد يستغرق دقائق', 'Uploading and analyzing the video... this may take minutes'),
        () async {
      final units = await ContentEngine.extractUploadedVideo(cfg, path, _mimeFor(ext), onRound: (r) {
        if (mounted && r > 1) {
          setState(() => _status = ar ? 'استكمال الاستخراج (جزء $r)...' : 'Continuing extraction (part $r)...');
        }
      });
      await _afterVideo(units, res.files.single.name, 'video');
    });
  }

  Future<void> _youtube() async {
    final url = ytUrl(_ytCtrl.text.trim());
    if (url == null) {
      toast(context, tr(context, 'رابط يوتيوب غير صالح', 'Invalid YouTube link'));
      return;
    }
    final cfg = await _cfg();
    if (cfg == null) return;
    final ar = isAr(context);
    await _run(
        tr(context, 'جارٍ تحليل الفيديو واستخراج الكلام... قد يستغرق دقائق', 'Analyzing the video... this may take minutes'),
        () async {
      final units = await ContentEngine.extractYoutube(cfg, url, onRound: (r) {
        if (mounted && r > 1) {
          setState(() => _status = ar ? 'استكمال الاستخراج (جزء $r)...' : 'Continuing extraction (part $r)...');
        }
      });
      await _afterVideo(units, url, 'youtube');
      _ytCtrl.clear();
    });
  }

  Future<void> _afterVideo(List<Unit> units, String title, String type) async {
    final ar = isAr(context);
    if (units.every((u) => u.text.trim().isEmpty)) {
      throw Exception(ar
          ? 'لم أستطع استخراج كلام من الفيديو (قد لا يحتوي على كلام مسموع، أو الموديل لا يدعم الفيديو).'
          : 'Could not extract speech from the video (no audible speech, or the model does not support video).');
    }
    _ss.setContent(newUnits: units, kind: 'video', src: 'video');
    _ss.contentId = await LocalDB.instance.saveContent(title, type, _ss.storageText);
    if (mounted) {
      toast(context, ar ? '✅ تم استخراج ${units.length} مقطع' : '✅ Extracted ${units.length} segments');
    }
  }

  // ------------------------------------------------------------ الإجراءات

  /// زر أداة: لو فيه نتائج محفوظة سابقًا تظهر (مع إنشاء جديد)، وكل ناتج جديد يُحفظ داخل الزر نفسه ولا يُحذف إلا بيدك
  Future<void> _tool({
    required String kind,
    required String heading,
    required String newLabel,
    required Future<void> Function() onNew,
  }) {
    return showSavedOrCreate(
      context,
      contentId: _ss.contentId,
      kind: kind,
      heading: heading,
      newLabel: newLabel,
      onNew: onNew,
      onOpen: (row) async {
        if (mounted) _push(resultScreenFromRow(row));
      },
    );
  }

  /// يحفظ نتيجة ويعرضها
  Future<void> _saveAndShow(String kind, String title, List<ResultBlock> blocks,
      {String file = 'result.txt', String? hint}) async {
    await saveBlocksResult(_ss.contentId, kind, title, blocks, file: file, hint: hint);
    if (mounted) _push(ResultScreen(title: title, blocks: blocks, fileName: file, hint: hint));
  }

  Future<void> _summary() => _tool(
        kind: 'summary',
        heading: tr(context, '📄 الملخصات المحفوظة', '📄 Saved summaries'),
        newLabel: tr(context, 'إنشاء ملخص جديد', 'Create a new summary'),
        onNew: _newSummary,
      );

  Future<void> _newSummary() async {
    final cfg = await _cfg();
    if (cfg == null) return;
    final title = tr(context, 'الملخص', 'Summary');
    await _run(tr(context, 'جارٍ إنشاء الملخص...', 'Creating the summary...'), () async {
      final s = await ContentEngine.summarize(cfg, _ss.content);
      await _saveAndShow('summary', title, [ResultBlock('', s)], file: 'summary.txt');
    });
  }

  Future<void> _videoPrompt() => _tool(
        kind: 'video_prompt',
        heading: tr(context, '🎬 البرومبتات المحفوظة', '🎬 Saved prompts'),
        newLabel: tr(context, 'إنشاء برومبت جديد', 'Create a new prompt'),
        onNew: _newVideoPrompt,
      );

  Future<void> _newVideoPrompt() async {
    final cfg = await _cfg();
    if (cfg == null) return;
    final title = tr(context, 'برومبت شرح المحتوى في فيديو', 'Video explainer prompt');
    final hint = tr(context, 'انسخ البرومبت والصقه في أداة توليد الفيديو.', 'Copy this prompt into a video generator.');
    await _run(tr(context, 'جارٍ كتابة البرومبت...', 'Writing the prompt...'), () async {
      final s = await ContentEngine.writePrompt(cfg, videoExplainPrompt(_ss.content), temp: 0.6);
      await _saveAndShow('video_prompt', title, [ResultBlock('', s)], file: 'video_prompt.txt', hint: hint);
    });
  }

  Future<void> _imagePrompt(String key) {
    final st = imgStyles[key]!;
    final label = isAr(context) ? st[0] : st[1];
    return _tool(
      kind: 'img_$key',
      heading: tr(context, '🖼️ المحفوظ: $label', '🖼️ Saved: $label'),
      newLabel: tr(context, 'إنشاء برومبت جديد', 'Create a new prompt'),
      onNew: () => _newImagePrompt(key),
    );
  }

  Future<void> _newImagePrompt(String key) async {
    final cfg = await _cfg();
    if (cfg == null) return;
    final st = imgStyles[key]!;
    final label = isAr(context) ? st[0] : st[1];
    final hint = tr(context, 'انسخ البرومبت والصقه في أداة توليد الصور.', 'Copy this prompt into an image generator.');
    await _run(tr(context, 'جارٍ تجهيز برومبت الصورة...', 'Preparing the image prompt...'), () async {
      final s = await ContentEngine.writePrompt(
          cfg, imagePromptRequest(st[2], _ss.content, dense: key == 'mgraph'));
      await _saveAndShow('img_$key', label, [ResultBlock('', s)], file: 'image_prompt.txt', hint: hint);
    });
  }

  Future<void> _mergePdf() async {
    final images = _ss.files.where((f) => f.isImage).toList();
    await _run(tr(context, 'جارٍ إنشاء ملف PDF...', 'Creating the PDF...'), () async {
      final doc = pw.Document();
      for (final f in images) {
        final image = pw.MemoryImage(f.data);
        doc.addPage(pw.Page(
          margin: pw.EdgeInsets.zero,
          build: (ctx) => pw.Center(child: pw.Image(image, fit: pw.BoxFit.contain)),
        ));
      }
      final bytes = await doc.save();
      if (mounted) await shareBytesFile(context, 'images.pdf', bytes);
    });
  }

  Future<void> _pagePrompts() => _tool(
        kind: 'pdf_pages',
        heading: tr(context, '📑 المحفوظ', '📑 Saved'),
        newLabel: tr(context, 'إنشاء برومبتات جديدة', 'Create new prompts'),
        onNew: _newPagePrompts,
      );

  Future<void> _newPagePrompts() async {
    final ctrl = TextEditingController(text: '4');
    final n = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr(ctx, 'كم صفحة تريد في ملف الـ PDF؟', 'How many pages in the PDF?')),
        content: TextField(
          controller: ctrl,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(hintText: tr(ctx, 'من 1 إلى 30', '1 to 30')),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr(ctx, 'إلغاء', 'Cancel'))),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, int.tryParse(ctrl.text.trim())),
            child: Text(tr(ctx, 'إنشاء', 'Create')),
          ),
        ],
      ),
    );
    if (n == null || n < 1 || n > 30 || !mounted) return;
    final pages = splitPages(_ss.units, _ss.unitKind, _ss.content, n);
    final blocks = <ResultBlock>[];
    for (var i = 0; i < pages.length; i++) {
      blocks.add(ResultBlock(
          tr(context, 'برومبت صفحة ${i + 1}/${pages.length}', 'Page prompt ${i + 1}/${pages.length}'),
          pagePrompt(i + 1, pages.length, pages[i])));
    }
    await _saveAndShow(
      'pdf_pages',
      tr(context, 'برومبت لكل صفحة PDF', 'One prompt per PDF page'),
      blocks,
      file: 'prompts.txt',
      hint: tr(context, 'انسخ كل برومبت والصقه في ChatGPT ثم ادمج الصفحات.', 'Paste each prompt into ChatGPT, then merge the pages.'),
    );
  }

  void _imageSheet() {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final e in imgStyles.entries)
              ListTile(
                title: Text(isAr(ctx) ? e.value[0] : e.value[1]),
                onTap: () {
                  Navigator.pop(ctx);
                  _imagePrompt(e.key);
                },
              ),
          ],
        ),
      ),
    );
  }

  void _fileSheet() {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) {
        final ar = isAr(ctx);
        return SafeArea(
          child: ListView(
            shrinkWrap: true,
            children: [
              if (_ss.hasImages)
                ListTile(
                  leading: const Icon(Icons.picture_as_pdf),
                  title: Text(tr(ctx, 'دمج الصور كما هي في ملف PDF', 'Merge the images into a PDF')),
                  onTap: () {
                    Navigator.pop(ctx);
                    _mergePdf();
                  },
                ),
              for (final e in fileStyles.entries)
                ListTile(
                  title: Text(ar ? e.value[0] : e.value[1]),
                  subtitle: Text(tr(ctx, 'برومبت للصقه في ChatGPT', 'Prompt to paste into ChatGPT')),
                  onTap: () {
                    Navigator.pop(ctx);
                    final label = ar ? e.value[0] : e.value[1];
                    _tool(
                      kind: 'file_${e.key}',
                      heading: tr(context, '📁 المحفوظ: $label', '📁 Saved: $label'),
                      newLabel: tr(context, 'إنشاء جديد', 'Create new'),
                      onNew: () => _saveAndShow(
                        'file_${e.key}',
                        label,
                        [for (final c in chunks(filePrompt(_ss.content, e.value[2]))) ResultBlock('', c)],
                        file: 'file_prompt.txt',
                      ),
                    );
                  },
                ),
              ListTile(
                title: Text(tr(ctx, '📝 ملف نصي منسّق', '📝 Formatted text document')),
                subtitle: Text(tr(ctx, 'برومبت للصقه في ChatGPT', 'Prompt to paste into ChatGPT')),
                onTap: () {
                  Navigator.pop(ctx);
                  _tool(
                    kind: 'pdf_text',
                    heading: tr(context, '📝 المحفوظ', '📝 Saved'),
                    newLabel: tr(context, 'إنشاء جديد', 'Create new'),
                    onNew: () => _saveAndShow(
                      'pdf_text',
                      tr(context, 'برومبت ملف نصي', 'Text document prompt'),
                      [ResultBlock('', pdfPrompt(_ss.content))],
                      file: 'pdf_prompt.txt',
                    ),
                  );
                },
              ),
              ListTile(
                title: Text(tr(ctx, '📑 برومبت لكل صفحة PDF', '📑 One prompt per PDF page')),
                onTap: () {
                  Navigator.pop(ctx);
                  _pagePrompts();
                },
              ),
            ],
          ),
        );
      },
    );
  }

  // ------------------------------------------------------------ أدوات بحفظ دائم

  Future<void> _quizTool() => showSavedOrCreate(
        context,
        contentId: _ss.contentId,
        kind: 'quiz',
        heading: tr(context, '📝 الاختبارات المحفوظة', '📝 Saved quizzes'),
        newLabel: tr(context, 'إنشاء اختبار جديد', 'Create a new quiz'),
        describe: (r) {
          var sub = savedStamp(r);
          try {
            final d = jsonDecode(r['data'].toString()) as Map;
            final total = (d['quizzes'] as Map).values.fold<int>(0, (a, l) => a + (l as List).length);
            sub = '${savedStamp(r)}  •  ${tr(context, '$total سؤال', '$total questions')}';
          } catch (_) {}
          return SavedLabel(r['title'].toString(), sub);
        },
        onNew: () async {
          if (mounted) _push(const QuizConfigScreen());
        },
        onOpen: (row) async {
          try {
            final d = jsonDecode(row['data'].toString()) as Map;
            final st = d['settings'] as Map;
            final settings = QuizSettings(
              mode: st['mode'].toString(),
              level: st['level'].toString(),
              n: (st['n'] as num).toInt(),
              hints: (st['hints'] as num).toInt(),
            );
            _ss.quizzes = {
              for (final e in (d['quizzes'] as Map).entries)
                e.key.toString(): [for (final q in e.value as List) Map<String, dynamic>.from(q as Map)]
            };
            _ss.scores = {};
            _ss.quizHints = settings.hints;
            if (mounted) _push(QuizHubScreen(settings: settings));
          } catch (_) {
            if (mounted) toast(context, tr(context, 'تعذر فتح هذا الاختبار', 'Could not open this quiz'));
          }
        },
      );

  Future<void> _chatTool() => showSavedOrCreate(
        context,
        contentId: _ss.contentId,
        kind: 'chat',
        heading: tr(context, '💬 المحادثات المحفوظة', '💬 Saved conversations'),
        newLabel: tr(context, 'محادثة جديدة', 'New conversation'),
        describe: (r) {
          var sub = savedStamp(r);
          try {
            final d = jsonDecode(r['data'].toString()) as List;
            sub = '${savedStamp(r)}  •  ${tr(context, '${d.length} رسالة', '${d.length} messages')}';
          } catch (_) {}
          return SavedLabel(r['title'].toString(), sub);
        },
        onNew: () async {
          _ss.chat = [];
          if (mounted) _push(const AiChatScreen());
        },
        onOpen: (row) async {
          try {
            final d = jsonDecode(row['data'].toString()) as List;
            _ss.chat = [for (final m in d) Map<String, String>.from(m as Map)];
            if (mounted) _push(AiChatScreen(resultId: row['id'] as int?));
          } catch (_) {
            if (mounted) toast(context, tr(context, 'تعذر فتح هذه المحادثة', 'Could not open this conversation'));
          }
        },
      );

  Future<void> _searchTool() => _tool(
        kind: 'search',
        heading: tr(context, '🔎 نتائج البحث المحفوظة', '🔎 Saved searches'),
        newLabel: tr(context, 'بحث جديد', 'New search'),
        onNew: () async {
          if (mounted) _push(const SearchScreen());
        },
      );

  Future<void> _questionsTool() => _tool(
        kind: 'questions',
        heading: tr(context, '❓ الأسئلة المحفوظة', '❓ Saved questions'),
        newLabel: tr(context, 'استخراج أسئلة جديد', 'Extract new questions'),
        onNew: () async {
          if (mounted) _push(const QuestionsScreen());
        },
      );

  Future<void> _library() async {
    final rows = List<Map<String, dynamic>>.from(await LocalDB.instance.getAllContents());
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) {
        return StatefulBuilder(builder: (ctx, setSheet) {
          return SafeArea(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.7),
              child: rows.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.all(32),
                      child: Text(tr(ctx, 'لا توجد محتويات محفوظة بعد', 'Nothing saved yet'),
                          textAlign: TextAlign.center),
                    )
                  : ListView(
                      shrinkWrap: true,
                      children: [
                        for (final r in List<Map<String, dynamic>>.from(rows))
                          ListTile(
                            leading: Icon((r['source_type'] == 'video' || r['source_type'] == 'youtube')
                                ? Icons.play_circle_outline
                                : Icons.description_outlined),
                            title: Text(r['title'].toString(), maxLines: 1, overflow: TextOverflow.ellipsis),
                            subtitle: Text(r['created_at'].toString().split('T').first),
                            trailing: IconButton(
                              icon: const Icon(Icons.delete_outline, color: Colors.red),
                              onPressed: () async {
                                await LocalDB.instance.deleteContent(r['id'] as int);
                                rows.removeWhere((x) => x['id'] == r['id']);
                                setSheet(() {});
                              },
                            ),
                            onTap: () {
                              Navigator.pop(ctx);
                              _loadSaved(r);
                            },
                          ),
                      ],
                    ),
            ),
          );
        });
      },
    );
  }

  void _loadSaved(Map<String, dynamic> r) {
    final raw = r['raw_text'].toString();
    final type = r['source_type'].toString();
    final video = type == 'video' || type == 'youtube';
    final ar = isAr(context);
    final units = video ? parseTimed(raw) : parsePages(raw, ar ? 'صفحة' : 'Page');
    _ss.setContent(newUnits: units, kind: video ? 'video' : 'page', src: video ? 'video' : 'files');
    _ss.contentId = r['id'] as int?;
    toast(context, tr(context, 'تم تحميل المحتوى المحفوظ', 'Saved content loaded'));
  }

  // ------------------------------------------------------------ الواجهة

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final has = _ss.hasContent;
    final tiles = <Widget>[
      ActionTile(icon: Icons.summarize_rounded, label: tr(context, 'ملخص', 'Summary'), color: const Color(0xFF7C3AED), onTap: _busy ? null : _summary),
      ActionTile(icon: Icons.quiz_rounded, label: tr(context, 'إنشاء اختبار', 'Create quiz'), color: const Color(0xFFEF4444), onTap: _busy ? null : _quizTool),
      ActionTile(icon: Icons.forum_rounded, label: tr(context, 'اسأل عن الملف', 'Ask about it'), color: const Color(0xFF0EA5E9), onTap: _busy ? null : _chatTool),
      ActionTile(icon: Icons.search_rounded, label: tr(context, 'بحث في المحتوى', 'Search content'), color: const Color(0xFF10B981), onTap: _busy ? null : _searchTool),
      ActionTile(icon: Icons.image_rounded, label: tr(context, 'برومبت صورة', 'Image prompt'), color: const Color(0xFFF59E0B), onTap: _busy ? null : _imageSheet),
      ActionTile(icon: Icons.movie_creation_rounded, label: tr(context, 'برومبت شرح فيديو', 'Video prompt'), color: const Color(0xFFEC4899), onTap: _busy ? null : _videoPrompt),
      ActionTile(icon: Icons.picture_as_pdf_rounded, label: tr(context, 'ملفات PDF', 'PDF files'), color: const Color(0xFFDC2626), onTap: _busy ? null : _fileSheet),
      if (_ss.hasImages)
        ActionTile(icon: Icons.help_center_rounded, label: tr(context, 'أسئلة الصور', 'Image questions'), color: const Color(0xFF6366F1), onTap: _busy ? null : _questionsTool),
      ActionTile(
        icon: Icons.text_snippet_rounded,
        label: tr(context, 'النص المستخرج', 'Extracted text'),
        color: const Color(0xFF14B8A6),
        onTap: _busy
            ? null
            : () => _push(ResultScreen(
                  title: tr(context, 'النص المستخرج', 'Extracted text'),
                  blocks: [
                    for (final u in _ss.units)
                      ResultBlock(u.label, u.text)
                  ],
                  fileName: 'extracted.txt',
                )),
      ),
    ];

    return Scaffold(
      appBar: AppBar(
        title: Text(tr(context, 'استوديو الدراسة', 'Study Studio'), style: const TextStyle(fontWeight: FontWeight.bold)),
        centerTitle: true,
        actions: [
          IconButton(
            tooltip: tr(context, 'المحفوظات', 'Saved'),
            icon: const Icon(Icons.history_rounded),
            onPressed: _busy ? null : _library,
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          GradientCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(tr(context, 'ابدأ من هنا ✨', 'Start here ✨'),
                    style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.bold)),
                const SizedBox(height: 4),
                Text(
                  tr(context, 'ارفع صور أو PDF أو فيديو، أو ضع رابط يوتيوب', 'Upload images, PDFs, a video, or paste a YouTube link'),
                  style: const TextStyle(color: Colors.white70),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: _busy ? null : _pickFiles,
                        style: FilledButton.styleFrom(backgroundColor: Colors.white, foregroundColor: cs.primary),
                        icon: const Icon(Icons.upload_file_rounded),
                        label: Text(tr(context, 'صور / PDF', 'Images / PDF')),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: _busy ? null : _pickVideo,
                        style: FilledButton.styleFrom(backgroundColor: Colors.white, foregroundColor: cs.secondary),
                        icon: const Icon(Icons.video_file_rounded),
                        label: Text(tr(context, 'فيديو', 'Video')),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _ytCtrl,
                        style: const TextStyle(color: Colors.white),
                        textDirection: TextDirection.ltr,
                        decoration: InputDecoration(
                          hintText: tr(context, 'رابط يوتيوب...', 'YouTube link...'),
                          hintStyle: const TextStyle(color: Colors.white60),
                          filled: true,
                          fillColor: Colors.white24,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                            borderSide: BorderSide.none,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton.filled(
                      onPressed: _busy ? null : _youtube,
                      style: IconButton.styleFrom(backgroundColor: Colors.white, foregroundColor: cs.primary),
                      icon: const Icon(Icons.play_arrow_rounded),
                    ),
                  ],
                ),
              ],
            ),
          ),
          if (_busy) ...[
            const SizedBox(height: 16),
            Card(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(_status, style: const TextStyle(fontWeight: FontWeight.w600)),
                    const SizedBox(height: 10),
                    const LinearProgressIndicator(),
                  ],
                ),
              ),
            ),
          ],
          const SizedBox(height: 16),
          if (!has)
            Card(
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Text(
                  tr(context, 'بعد استخراج المحتوى ستظهر هنا كل الأدوات: ملخص، اختبارات، محادثة، بحث، برومبتات، وأكثر.',
                      'After extracting content, all tools appear here: summary, quizzes, chat, search, prompts and more.'),
                  textAlign: TextAlign.center,
                ),
              ),
            )
          else ...[
            Card(
              color: cs.primaryContainer,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
              child: ListTile(
                leading: Icon(_ss.unitKind == 'video' ? Icons.play_circle_fill : Icons.description, color: cs.primary),
                title: Text(tr(context, 'المحتوى جاهز', 'Content ready'), style: const TextStyle(fontWeight: FontWeight.bold)),
                subtitle: Text(tr(
                    context,
                    '${_ss.content.length} حرف • ${_ss.units.length} ${_ss.unitKind == 'video' ? 'مقطع' : 'جزء'}',
                    '${_ss.content.length} chars • ${_ss.units.length} ${_ss.unitKind == 'video' ? 'segments' : 'parts'}')),
                trailing: IconButton(
                  icon: const Icon(Icons.close_rounded),
                  onPressed: _busy ? null : _ss.clear,
                ),
              ),
            ),
            const SizedBox(height: 12),
            GridView.count(
              crossAxisCount: 3,
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              childAspectRatio: 0.95,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              children: tiles,
            ),
          ],
        ],
      ),
    );
  }
}
