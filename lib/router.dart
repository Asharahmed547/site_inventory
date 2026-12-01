import 'dart:async';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'theme.dart';
import 'login_page.dart';
import 'main.dart';
import 'daily_report_page.dart';
import 'history_page.dart';
import 'ai_chat_page.dart';
import 'settings_audit_page.dart';

class _AuthRefreshNotifier extends ChangeNotifier {
  late final StreamSubscription<AuthState> _sub;
  _AuthRefreshNotifier() {
    _sub = supabase.auth.onAuthStateChange.listen((_) => notifyListeners());
  }
  @override
  void dispose() {
    _sub.cancel();
    super.dispose();
  }
}

final GoRouter appRouter = GoRouter(
  initialLocation: '/dashboard',
  refreshListenable: _AuthRefreshNotifier(),
  redirect: (context, state) {
    final loggedIn = supabase.auth.currentSession != null;
    final onLogin = state.matchedLocation == '/login';
    if (!loggedIn && !onLogin) return '/login';
    if (loggedIn && onLogin) return '/dashboard';
    return null;
  },
  routes: [
    GoRoute(
      path: '/login',
      builder: (context, state) => const LoginPage(),
    ),
    ShellRoute(
      builder: (context, state, child) => AdaptiveAppShell(
        location: state.matchedLocation,
        child: child,
      ),
      routes: [
        GoRoute(
          path: '/dashboard',
          builder: (context, state) => const DashboardScreen(),
        ),
        GoRoute(
          path: '/report',
          builder: (context, state) => const DailyReportScreen(),
        ),
        GoRoute(
          path: '/history',
          builder: (context, state) => const HistoryScreen(),
        ),
        GoRoute(
          path: '/assistant',
          builder: (context, state) => const AiChatPage(),
        ),
        GoRoute(
          path: '/settings',
          builder: (context, state) => const SettingsAuditPage(),
        ),
      ],
    ),
  ],
);

class AdaptiveAppShell extends StatelessWidget {
  final String location;
  final Widget child;

  const AdaptiveAppShell({
    super.key,
    required this.location,
    required this.child,
  });

  static const _destinations = [
    (path: '/dashboard', label: 'Dashboard', icon: LucideIcons.layoutDashboard),
    (path: '/report', label: 'Daily Report', icon: LucideIcons.clipboardCheck),
    (path: '/history', label: 'History', icon: LucideIcons.history),
    (path: '/assistant', label: 'AI Chat', icon: LucideIcons.sparkles),
    (path: '/settings', label: 'Settings', icon: LucideIcons.settings),
  ];

  int get _selectedIndex {
    final idx = _destinations.indexWhere((d) => location.startsWith(d.path));
    return idx < 0 ? 0 : idx;
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final isDesktop = constraints.maxWidth >= AppSpacing.desktopBreakpoint;
        final border = Theme.of(context).colorScheme.outline;
        final surface = Theme.of(context).colorScheme.surface;

        if (isDesktop) {
          return Scaffold(
            body: Row(
              children: [
                Container(
                  decoration: BoxDecoration(
                    color: surface,
                    border: Border(right: BorderSide(color: border)),
                  ),
                  child: NavigationRail(
                    selectedIndex: _selectedIndex,
                    extended: constraints.maxWidth >= 980,
                    minExtendedWidth: 210,
                    onDestinationSelected: (i) => context.go(_destinations[i].path),
                    leading: Padding(
                      padding: const EdgeInsets.fromLTRB(12, 16, 12, 20),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 34,
                            height: 34,
                            decoration: BoxDecoration(
                              color: AppColors.brand,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            alignment: Alignment.center,
                            child: const Text(
                              'M',
                              style: TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w700,
                                fontSize: 16,
                              ),
                            ),
                          ),
                          if (constraints.maxWidth >= 980) ...[
                            const SizedBox(width: 10),
                            const Text(
                              'Memon Estate',
                              style: TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 16,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    destinations: [
                      for (final d in _destinations)
                        NavigationRailDestination(
                          icon: Icon(d.icon),
                          label: Text(d.label),
                        ),
                    ],
                  ),
                ),
                Expanded(child: child),
              ],
            ),
          );
        }

        return Scaffold(
          body: child,
          bottomNavigationBar: Container(
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: border)),
            ),
            child: NavigationBar(
              selectedIndex: _selectedIndex,
              onDestinationSelected: (i) => context.go(_destinations[i].path),
              destinations: [
                for (final d in _destinations)
                  NavigationDestination(
                    icon: Icon(d.icon, size: 20),
                    label: d.label,
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}
