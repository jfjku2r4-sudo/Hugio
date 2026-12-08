import 'package:flutter/material.dart';
import '../l10n.dart';
import '../services/avatar_utils.dart';
import '../services/local_db.dart';
import '../services/notification_service.dart';
import '../services/sync_service.dart';
import 'comments_screen.dart';
import 'studio_screen.dart';
import 'pomodoro_schedule_screen.dart';
import 'friends_challenge_screen.dart';
import 'settings_developer_screen.dart';

class HomeShell extends StatefulWidget {
  const HomeShell({super.key});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> with WidgetsBindingObserver {
  int _index = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _startSync();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _startSync() async {
    final u = await LocalDB.instance.getCurrentUser();
    if (u == null) return;
    final code = u['unique_code'].toString();
    OnlineSyncService.start(code, u['name'].toString());
    ensureAvatarUploaded(code, (u['cover_path'] ?? '').toString());
    // إشعارات حقيقية حتى والتطبيق مقفول
    NotificationService.enable();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      // التطبيق ظاهر: نوقف سحب الخلفية ونسحب الرسائل هنا فوراً
      NotificationService.setForeground(true);
      _startSync();
    } else if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden) {
      // التطبيق في الخلفية: خدمة الإشعارات هي اللي بتسحب وتعرض الإشعارات
      OnlineSyncService.stop();
      NotificationService.setForeground(false);
    }
  }

  final _pages = const [
    StudioScreen(),
    PomodoroScheduleScreen(),
    FriendsChallengeScreen(),
    CommentsScreen(),
    SettingsDeveloperScreen(),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      // IndexedStack يحافظ على حالة كل تبويب (مؤقت البومودورو، المحتوى المستخرج...)
      body: IndexedStack(index: _index, children: _pages),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: [
          NavigationDestination(
            icon: const Icon(Icons.auto_stories_outlined),
            selectedIcon: const Icon(Icons.auto_stories),
            label: tr(context, 'الاستوديو', 'Studio'),
          ),
          NavigationDestination(
            icon: const Icon(Icons.timer_outlined),
            selectedIcon: const Icon(Icons.timer),
            label: tr(context, 'التركيز والجدول', 'Focus & Plan'),
          ),
          NavigationDestination(
            icon: const Icon(Icons.groups_outlined),
            selectedIcon: const Icon(Icons.groups),
            label: tr(context, 'الأصدقاء', 'Friends'),
          ),
          NavigationDestination(
            icon: const Icon(Icons.forum_outlined),
            selectedIcon: const Icon(Icons.forum),
            label: tr(context, 'التعليقات', 'Comments'),
          ),
          NavigationDestination(
            icon: const Icon(Icons.settings_outlined),
            selectedIcon: const Icon(Icons.settings),
            label: tr(context, 'الإعدادات', 'Settings'),
          ),
        ],
      ),
    );
  }
}
