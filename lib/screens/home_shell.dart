import 'package:flutter/material.dart';
import '../l10n.dart';
import '../services/local_db.dart';
import '../services/notification_service.dart';
import '../services/sync_service.dart';
import '../services/update_service.dart';
import 'studio_screen.dart';
import 'pomodoro_schedule_screen.dart';
import 'friends_challenge_screen.dart';
import 'settings_developer_screen.dart';
import 'assistant_screen.dart';
import 'posts_screen.dart';
import 'developer_screen.dart';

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
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) UpdateService.check(context);
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _startSync() async {
    final u = await LocalDB.instance.getCurrentUser();
    if (u == null) return;
    OnlineSyncService.start(u['unique_code'].toString(), u['name'].toString());
    // إشعارات حقيقية: إذن الإشعارات + الفحص الدوري في الخلفية + تذكير الجدول
    await NotificationService.init();
    await NotificationService.requestPermission();
    await NotificationService.rescheduleStudyReminders();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // عند الرجوع للتطبيق نسحب الرسائل الجديدة فوراً
    OnlineSyncService.appForeground = state == AppLifecycleState.resumed;
    if (state == AppLifecycleState.resumed) {
      OnlineSyncService.pollOnce();
    }
  }

  final _pages = const [
    StudioScreen(),
    AssistantHub(),
    PomodoroScheduleScreen(),
    FriendsChallengeScreen(),
    PostsScreen(),
    SettingsDeveloperScreen(),
    DeveloperScreen(),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      // IndexedStack يحافظ على حالة كل تبويب (مؤقت البومودورو، المحتوى المستخرج...)
      body: IndexedStack(index: _index, children: _pages),
      bottomNavigationBar: NavigationBar(
        height: 64,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: [
          NavigationDestination(
            icon: const Icon(Icons.auto_stories_outlined),
            selectedIcon: const Icon(Icons.auto_stories),
            label: tr(context, 'الاستوديو', 'Studio'),
          ),
          NavigationDestination(
            icon: const Icon(Icons.smart_toy_outlined),
            selectedIcon: const Icon(Icons.smart_toy),
            label: tr(context, 'المساعد', 'Assistant'),
          ),
          NavigationDestination(
            icon: const Icon(Icons.timer_outlined),
            selectedIcon: const Icon(Icons.timer),
            label: tr(context, 'التركيز', 'Focus'),
          ),
          NavigationDestination(
            icon: const Icon(Icons.groups_outlined),
            selectedIcon: const Icon(Icons.groups),
            label: tr(context, 'الأصدقاء', 'Friends'),
          ),
          NavigationDestination(
            icon: const Icon(Icons.forum_outlined),
            selectedIcon: const Icon(Icons.forum),
            label: tr(context, 'المنشورات', 'Posts'),
          ),
          NavigationDestination(
            icon: const Icon(Icons.settings_outlined),
            selectedIcon: const Icon(Icons.settings),
            label: tr(context, 'الإعدادات', 'Settings'),
          ),
          NavigationDestination(
            icon: const Icon(Icons.verified_outlined),
            selectedIcon: const Icon(Icons.verified),
            label: tr(context, 'المطور', 'Developer'),
          ),
        ],
      ),
    );
  }
}
