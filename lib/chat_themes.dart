import 'package:flutter/material.dart';

/// ثيم محادثة الأصدقاء (يُحفظ لكل محادثة على حدة)
class ChatTheme {
  final String id;
  final String ar;
  final String en;
  final Color bg;
  final Color mine;
  final Color theirs;
  final Color mineText;
  final Color theirsText;

  /// الثيم الافتراضي يتبع ألوان التطبيق
  final bool useScheme;
  const ChatTheme(
    this.id,
    this.ar,
    this.en,
    this.bg,
    this.mine,
    this.theirs,
    this.mineText,
    this.theirsText, {
    this.useScheme = false,
  });
}

const List<ChatTheme> kChatThemes = [
  ChatTheme('default', '🎨 الافتراضي', '🎨 Default', Color(0x00000000), Color(0x00000000),
      Color(0x00000000), Color(0x00000000), Color(0x00000000),
      useScheme: true),
  ChatTheme('ocean', '🌊 محيط', '🌊 Ocean', Color(0xFFE0F2FE), Color(0xFF0284C7), Color(0xFFFFFFFF),
      Color(0xFFFFFFFF), Color(0xFF0F172A)),
  ChatTheme('forest', '🌿 غابة', '🌿 Forest', Color(0xFFE8F5E9), Color(0xFF2E7D32), Color(0xFFFFFFFF),
      Color(0xFFFFFFFF), Color(0xFF1B3A1F)),
  ChatTheme('sunset', '🌇 غروب', '🌇 Sunset', Color(0xFFFFF1E6), Color(0xFFEA580C), Color(0xFFFFFFFF),
      Color(0xFFFFFFFF), Color(0xFF431407)),
  ChatTheme('rose', '🌸 وردي', '🌸 Rose', Color(0xFFFFE4EC), Color(0xFFDB2777), Color(0xFFFFFFFF),
      Color(0xFFFFFFFF), Color(0xFF4A0D28)),
  ChatTheme('lavender', '💜 لافندر', '💜 Lavender', Color(0xFFF3EEFF), Color(0xFF7C3AED),
      Color(0xFFFFFFFF), Color(0xFFFFFFFF), Color(0xFF2E1065)),
  ChatTheme('gold', '👑 ذهبي', '👑 Gold', Color(0xFFFFF8E1), Color(0xFFB7791F), Color(0xFFFFFFFF),
      Color(0xFFFFFFFF), Color(0xFF3F2A05)),
  ChatTheme('night', '🌙 ليلي', '🌙 Night', Color(0xFF0F172A), Color(0xFF4F46E5), Color(0xFF1E293B),
      Color(0xFFFFFFFF), Color(0xFFE2E8F0)),
  ChatTheme('black', '🖤 أسود', '🖤 Black', Color(0xFF000000), Color(0xFF16A34A), Color(0xFF1F1F1F),
      Color(0xFFFFFFFF), Color(0xFFF1F5F9)),
];

ChatTheme chatThemeById(String? id) =>
    kChatThemes.firstWhere((t) => t.id == id, orElse: () => kChatThemes.first);
