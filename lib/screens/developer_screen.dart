import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import '../l10n.dart';
import '../services/update_service.dart';
import '../widgets.dart';
import 'settings_developer_screen.dart';

/// صفحة المطور — قسم مستقل بعيد عن الإعدادات
class DeveloperScreen extends StatefulWidget {
  const DeveloperScreen({super.key});

  @override
  State<DeveloperScreen> createState() => _DeveloperScreenState();
}

class _DeveloperScreenState extends State<DeveloperScreen> {
  bool _hasDevPhoto = false;

  @override
  void initState() {
    super.initState();
    rootBundle.load(kDeveloperPhoto).then((_) {
      if (mounted) setState(() => _hasDevPhoto = true);
    }).catchError((_) {});
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final ar = isAr(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(tr(context, 'المطور', 'Developer'), style: const TextStyle(fontWeight: FontWeight.bold)),
        centerTitle: true,
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            child: ListTile(
              leading: const Icon(Icons.system_update_rounded),
              title: Text(tr(context, 'التحقق من التحديثات', 'Check for updates')),
              subtitle: Text(tr(context, 'النسخة الحالية: v${UpdateService.buildNumber}', 'Current version: v${UpdateService.buildNumber}')),
              onTap: () => UpdateService.check(context, manual: true),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            color: cs.primaryContainer,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(
                children: [
                  UserAvatar(
                    name: ar ? kDeveloperName : kDeveloperNameEn,
                    radius: 48,
                    asset: _hasDevPhoto ? kDeveloperPhoto : null,
                    verified: true,
                  ),
                  const SizedBox(height: 10),
                  Text(tr(context, 'صفحة المطور', 'Developer'),
                      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 4),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Flexible(
                        child: Text(
                          tr(context, 'تصميم وتطوير: $kDeveloperName', 'Designed & developed by: $kDeveloperNameEn'),
                          textAlign: TextAlign.center,
                          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                        ),
                      ),
                      const SizedBox(width: 4),
                      const VerifiedBadge(size: 18),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(tr(context, 'حساب موثّق', 'Verified account'), style: const TextStyle(fontSize: 12)),
                  const SizedBox(height: 10),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      IconButton.filled(
                        tooltip: 'Facebook',
                        style: IconButton.styleFrom(backgroundColor: const Color(0xFF1877F2)),
                        onPressed: () => openLink(context, kFacebookLink),
                        icon: const Icon(Icons.facebook),
                      ),
                      const SizedBox(width: 10),
                      IconButton.filled(
                        tooltip: 'Instagram',
                        style: IconButton.styleFrom(backgroundColor: const Color(0xFFE1306C)),
                        onPressed: () => openLink(context, kInstagramLink),
                        icon: const Icon(Icons.camera_alt_rounded),
                      ),
                      const SizedBox(width: 10),
                      IconButton.filled(
                        tooltip: 'WhatsApp',
                        style: IconButton.styleFrom(backgroundColor: const Color(0xFF25D366)),
                        onPressed: () => openLink(context, kWhatsAppLink),
                        icon: const Icon(Icons.chat),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(tr(context, 'جميع الحقوق محفوظة © 2026', 'All rights reserved © 2026'),
                      style: const TextStyle(fontSize: 13)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
