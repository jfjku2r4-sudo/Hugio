import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../l10n.dart';
import '../main.dart';
import '../services/ai_service.dart';
import '../services/avatar_utils.dart';
import '../services/local_db.dart';
import '../services/notification_service.dart';
import '../services/session.dart';
import '../services/sync_service.dart';
import '../widgets.dart';
import 'auth_screen.dart';

const String kDeveloperName = 'محمد عبد الله';
const String kDeveloperNameEn = 'Mohamed Abdullah';
const String kWhatsApp = '01156595034';
const String kWhatsAppIntl = '201156595034';
const String kFacebookUrl = 'https://www.facebook.com/share/1EEp7TzfLT/';
const String kInstagramUrl = 'https://www.instagram.com/mohammed2751794?knvt=MTAwdnV3OGdyc2plMA==';
const String kWhatsAppUrl = 'https://wa.me/$kWhatsAppIntl';

class SettingsDeveloperScreen extends StatefulWidget {
  const SettingsDeveloperScreen({super.key});

  @override
  State<SettingsDeveloperScreen> createState() => _SettingsDeveloperScreenState();
}

class _SettingsDeveloperScreenState extends State<SettingsDeveloperScreen> {
  Map<String, dynamic>? _user;
  final _keyCtrl = TextEditingController();
  String _selectedModel = 'gemini-2.5-flash';
  List<String> _models = ['gemini-2.5-flash', 'gemini-2.5-pro', 'gemini-2.0-flash'];
  bool _checking = false;
  bool _notif = true;
  bool _uploading = false;
  bool _verified = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _keyCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final u = await LocalDB.instance.getCurrentUser();
    final notifOn = await NotificationService.isEnabled();
    List<String> saved = [];
    try {
      final p = await SharedPreferences.getInstance();
      saved = List<String>.from(jsonDecode(p.getString('models') ?? '[]') as List);
    } catch (_) {}
    if (!mounted) return;
    setState(() {
      _user = u;
      _notif = notifOn;
      _keyCtrl.text = (u?['api_key'] ?? '').toString();
      _selectedModel = (u?['model'] ?? 'gemini-2.5-flash').toString();
      if (saved.isNotEmpty) _models = saved;
      if (!_models.contains(_selectedModel)) _models = [_selectedModel, ..._models];
    });
    // حالة التوثيق (من verified/{رقمي} في Firebase)
    final code = (u?['unique_code'] ?? '').toString();
    if (code.isNotEmpty) {
      final prof = await OnlineSyncService.profileWithAvatar(code, force: true);
      if (mounted) setState(() => _verified = prof['verified'] == true);
    }
  }

  /// تغيير صورتي: تُحفظ على الجهاز وتُرفع للسحابة فتظهر لكل أصدقائي
  Future<void> _changePhoto() async {
    final picked = await ImagePicker().pickImage(source: ImageSource.gallery);
    if (picked == null || !mounted) return;
    setState(() => _uploading = true);
    try {
      final bytes = await compute(makeAvatarThumb, await File(picked.path).readAsBytes());
      final dir = await getApplicationDocumentsDirectory();
      final f = File('${dir.path}/avatar_${DateTime.now().millisecondsSinceEpoch}.jpg');
      await f.writeAsBytes(bytes);
      await LocalDB.instance.updateUserConfig(coverPath: f.path);
      final code = (_user?['unique_code'] ?? '').toString();
      final ok = await OnlineSyncService.uploadAvatar(code, base64Encode(bytes));
      await _load();
      if (mounted) {
        toast(
          context,
          ok
              ? tr(context, 'تم تحديث صورتك وستظهر لكل أصدقائك ✅', 'Photo updated — your friends will see it ✅')
              : tr(context, 'تم حفظ الصورة على جهازك، لكن تعذر رفعها (تأكد من الإنترنت وأعد المحاولة)',
                  'Saved locally, but upload failed (check your connection and retry)'),
        );
      }
    } catch (e) {
      if (mounted) toast(context, tr(context, 'تعذر تغيير الصورة', 'Could not change the photo'));
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  /// يتحقق من المفتاح ويجلب قائمة الموديلات المتاحة له
  Future<void> _verifyKey() async {
    final ar = isAr(context);
    final key = _keyCtrl.text.trim();
    if (key.isEmpty) {
      toast(context, tr(context, 'اكتب مفتاح API أولاً', 'Enter your API key first'));
      return;
    }
    setState(() => _checking = true);
    try {
      final list = await ContentEngine.listModels(key);
      if (list.isEmpty) throw Exception(ar ? 'لا توجد موديلات متاحة لهذا المفتاح' : 'No models available for this key');
      try {
        final p = await SharedPreferences.getInstance();
        await p.setString('models', jsonEncode(list));
      } catch (_) {}
      await LocalDB.instance.updateUserConfig(apiKey: key);
      if (!mounted) return;
      setState(() {
        _models = list;
        if (!list.contains(_selectedModel)) {
          _selectedModel = list.contains('gemini-2.5-flash') ? 'gemini-2.5-flash' : list.first;
        }
      });
      toast(context, ar ? '✅ المفتاح صالح (${list.length} موديل)' : '✅ Key is valid (${list.length} models)');
    } catch (e) {
      if (mounted) {
        toast(context, ContentEngine.errText(e, ar));
      }
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  Future<void> _save() async {
    await LocalDB.instance.updateUserConfig(apiKey: _keyCtrl.text.trim(), model: _selectedModel);
    if (mounted) toast(context, tr(context, 'تم حفظ الإعدادات بنجاح ✅', 'Settings saved ✅'));
  }

  Future<void> _logout() async {
    await NotificationService.disable();
    await OnlineSyncService.clearIdentity();
    OnlineSyncService.stop();
    StudySession.I.clear();
    await LocalDB.instance.logout();
    if (!mounted) return;
    Navigator.of(context).pushAndRemoveUntil(
      MaterialPageRoute(builder: (_) => const AuthScreen()),
      (_) => false,
    );
  }

  Widget _assetAvatar(String asset, String title, double radius) {
    final provider = AssetImage(asset);
    return GestureDetector(
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => ImageViewerScreen(image: provider, title: title)),
      ),
      child: CircleAvatar(radius: radius, backgroundImage: provider),
    );
  }

  Widget _social(IconData icon, String label, Color color, VoidCallback onTap) {
    return Expanded(
      child: Material(
        color: color,
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Column(
              children: [
                Icon(icon, color: Colors.white),
                const SizedBox(height: 4),
                Text(label, style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _card(Widget child) => Card(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: Padding(padding: const EdgeInsets.all(16), child: child),
      );

  @override
  Widget build(BuildContext context) {
    final cover = (_user?['cover_path'] ?? '').toString();
    final ar = isAr(context);
    final cs = Theme.of(context).colorScheme;
    final app = StudySparkApp.of(context);
    final themeId = app?.themeId ?? 'violet';

    return Scaffold(
      appBar: AppBar(title: Text(tr(context, 'الإعدادات', 'Settings'))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // بطاقة حسابي (الضغط على الصورة يعرضها فقط، والتغيير من الزر)
          Card(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Stack(
                    clipBehavior: Clip.none,
                    children: [
                      UserAvatar(
                        name: (_user?['name'] ?? '').toString(),
                        filePath: cover,
                        radius: 40,
                      ),
                      PositionedDirectional(
                        end: -6,
                        bottom: -6,
                        child: _uploading
                            ? const SizedBox(
                                width: 30, height: 30, child: CircularProgressIndicator(strokeWidth: 3))
                            : Material(
                                color: cs.primary,
                                shape: const CircleBorder(),
                                child: InkWell(
                                  customBorder: const CircleBorder(),
                                  onTap: _changePhoto,
                                  child: const Padding(
                                    padding: EdgeInsets.all(6),
                                    child: Icon(Icons.photo_camera_rounded, color: Colors.white, size: 18),
                                  ),
                                ),
                              ),
                      ),
                    ],
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        NameWithBadge(
                          name: (_user?['name'] ?? '').toString(),
                          verified: _verified,
                          style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 2),
                        Text('${tr(context, 'رقمي الخاص', 'My number')}: ${_user?['unique_code'] ?? ''}',
                            textDirection: TextDirection.ltr),
                        const SizedBox(height: 2),
                        Text(
                          tr(context, 'صورتك تظهر لكل أصدقائك. اضغط 📷 لتغييرها.',
                              'Your photo is visible to all friends. Tap 📷 to change it.'),
                          style: const TextStyle(fontSize: 12, color: Colors.grey),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),

          // المظهر واللغة
          _card(Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(tr(context, '🎨 المظهر واللغة', '🎨 Appearance & language'),
                  style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final p in kPalettes)
                    ChoiceChip(
                      avatar: CircleAvatar(backgroundColor: p.primary, radius: 8),
                      label: Text(ar ? p.ar : p.en),
                      selected: themeId == p.id,
                      onSelected: (_) {
                        app?.setTheme(p.id);
                        setState(() {});
                      },
                    ),
                ],
              ),
              const SizedBox(height: 8),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(tr(context, 'الوضع الداكن', 'Dark mode')),
                value: app?.darkMode ?? false,
                onChanged: (_) {
                  app?.toggleDark();
                  setState(() {});
                },
              ),
              OutlinedButton.icon(
                onPressed: () => app?.setLocale(Locale(ar ? 'en' : 'ar')),
                icon: const Icon(Icons.language),
                label: Text(ar ? 'Switch to English' : 'التبديل إلى العربية'),
              ),
            ],
          )),
          const SizedBox(height: 14),

          // الإشعارات
          _card(SwitchListTile(
            contentPadding: EdgeInsets.zero,
            secondary: const Icon(Icons.notifications_active_rounded),
            title: Text(tr(context, '🔔 إشعارات الرسائل والتحديات', '🔔 Message & challenge notifications')),
            subtitle: Text(tr(context, 'تصلك حتى والتطبيق مقفول', 'Delivered even when the app is closed')),
            value: _notif,
            onChanged: (v) async {
              setState(() => _notif = v);
              await NotificationService.setEnabled(v);
            },
          )),
          const SizedBox(height: 14),

          // المفتاح والموديل
          _card(Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(tr(context, '🔑 مفتاح الذكاء والموديل', '🔑 AI key & model'),
                  style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
              const SizedBox(height: 4),
              Text(
                tr(context, 'احصل على مفتاح مجاني من aistudio.google.com', 'Get a free key from aistudio.google.com'),
                style: const TextStyle(color: Colors.grey, fontSize: 12),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _keyCtrl,
                obscureText: true,
                textDirection: TextDirection.ltr,
                decoration: InputDecoration(
                  labelText: 'API Key',
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
                ),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: _checking ? null : _verifyKey,
                icon: _checking
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.verified_outlined),
                label: Text(tr(context, 'تحقق من المفتاح وحمّل الموديلات', 'Verify key & load models')),
              ),
              const SizedBox(height: 10),
              InputDecorator(
                decoration: InputDecoration(
                  labelText: tr(context, 'الموديل النشط', 'Active model'),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                ),
                child: DropdownButtonHideUnderline(
                  child: DropdownButton<String>(
                    isExpanded: true,
                    value: _selectedModel,
                    items: [
                      for (final m in _models) DropdownMenuItem<String>(value: m, child: Text(m)),
                    ],
                    onChanged: (v) => setState(() => _selectedModel = v ?? _selectedModel),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              FilledButton(onPressed: _save, child: Text(tr(context, 'حفظ الإعدادات', 'Save settings'))),
            ],
          )),
          const SizedBox(height: 14),

          // صفحة المطوّر
          Card(
            color: cs.primaryContainer,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      _assetAvatar('assets/developer.png', ar ? kDeveloperName : kDeveloperNameEn, 46),
                      const SizedBox(width: 18),
                      _assetAvatar('assets/app_logo.png', 'StudySpark', 46),
                    ],
                  ),
                  const SizedBox(height: 12),
                  NameWithBadge(
                    name: ar ? kDeveloperName : kDeveloperNameEn,
                    verified: true,
                    style: const TextStyle(fontSize: 19, fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 2),
                  Text(tr(context, 'مطوّر التطبيق • حساب موثّق', 'App developer • Verified account'),
                      style: const TextStyle(fontSize: 13)),
                  const SizedBox(height: 14),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      _social(Icons.facebook, 'Facebook', const Color(0xFF1877F2), () => openUrl(context, kFacebookUrl)),
                      const SizedBox(width: 10),
                      _social(Icons.camera_alt_rounded, 'Instagram', const Color(0xFFE1306C), () => openUrl(context, kInstagramUrl)),
                      const SizedBox(width: 10),
                      _social(Icons.chat_rounded, 'WhatsApp', const Color(0xFF25D366), () => openUrl(context, kWhatsAppUrl)),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(tr(context, 'جميع الحقوق محفوظة © 2026', 'All rights reserved © 2026'),
                      style: const TextStyle(fontSize: 12)),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          OutlinedButton.icon(
            onPressed: _logout,
            icon: const Icon(Icons.logout, color: Colors.red),
            label: Text(tr(context, 'تسجيل الخروج', 'Sign out'), style: const TextStyle(color: Colors.red)),
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}
