import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'theme/gym_theme.dart';

import 'views/home_view.dart';
import 'views/workouts_view.dart';
import 'views/progress_view.dart';
import 'views/profile_view.dart';
import 'views/onboarding_view.dart';
import 'firebase_options.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Firebase.initializeApp(
    options: DefaultFirebaseOptions.currentPlatform,
  );
  await GymThemeController.load();
  runApp(const GymTrackerApp());
}

class GymTrackerApp extends StatelessWidget {
  const GymTrackerApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: GymThemeController.themeMode,
      builder: (context, currentThemeMode, _) {
        return MaterialApp(
          title: 'GymTracker',
          debugShowCheckedModeBanner: false,
          theme: GymTheme.light(),
          darkTheme: GymTheme.dark(),
          themeMode: currentThemeMode,
          home: StreamBuilder<User?>(
            stream: FirebaseAuth.instance.authStateChanges(),
            builder: (context, snapshot) {
              final c = context.gym;

              if (snapshot.connectionState == ConnectionState.waiting) {
                return Scaffold(
                  backgroundColor: c.bgCanvas,
                  body: Center(
                    child: CircularProgressIndicator(color: c.accent),
                  ),
                );
              }

              if (snapshot.hasData) {
                return const MainNavigator();
              }

              return OnboardingView(onFinish: () {});
            },
          ),
        );
      },
    );
  }
}

class _NavItem {
  final IconData icon;
  final String label;
  const _NavItem(this.icon, this.label);
}

class MainNavigator extends StatefulWidget {
  const MainNavigator({super.key});

  @override
  State<MainNavigator> createState() => _MainNavigatorState();
}

class _MainNavigatorState extends State<MainNavigator> {
  int _currentIndex = 0;

  static const List<_NavItem> _navItems = [
    _NavItem(LucideIcons.home, 'Início'),
    _NavItem(LucideIcons.dumbbell, 'Treinos'),
    _NavItem(LucideIcons.barChart2, 'Progresso'),
    _NavItem(LucideIcons.user, 'Perfil'),
  ];

  final List<Widget> _views = const [
    HomeView(),
    WorkoutsView(),
    ProgressView(),
    ProfileView(),
  ];

  void _onTabSelected(int index) {
    if (_currentIndex != index) {
      HapticFeedback.selectionClick();
      setState(() => _currentIndex = index);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.gym;
    final bool reduceMotion = MediaQuery.disableAnimationsOf(context);
    final SystemUiOverlayStyle overlayStyle = c.isDark
        ? SystemUiOverlayStyle.light.copyWith(
            statusBarColor: Colors.transparent,
            systemNavigationBarColor: c.bgCanvas,
            systemNavigationBarIconBrightness: Brightness.light,
          )
        : SystemUiOverlayStyle.dark.copyWith(
            statusBarColor: Colors.transparent,
            systemNavigationBarColor: c.bgCanvas,
            systemNavigationBarIconBrightness: Brightness.dark,
          );

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: overlayStyle,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final bool useRail = constraints.maxWidth >= 720;

          final Widget activeBody = AnimatedSwitcher(
            duration: reduceMotion
                ? Duration.zero
                : const Duration(milliseconds: 160),
            switchInCurve: Curves.easeOut,
            switchOutCurve: Curves.easeIn,
            child: KeyedSubtree(
              key: ValueKey<int>(_currentIndex),
              child: _views[_currentIndex],
            ),
          );

          if (useRail) {
            return Scaffold(
              backgroundColor: c.bgCanvas,
              body: Row(
                children: [
                  Container(
                    decoration: BoxDecoration(
                      color: c.surfacePrimary,
                      border: Border(
                        right: BorderSide(color: c.borderSubtle, width: 1),
                      ),
                    ),
                    child: SafeArea(
                      child: NavigationRail(
                        selectedIndex: _currentIndex,
                        onDestinationSelected: _onTabSelected,
                        backgroundColor: Colors.transparent,
                        minWidth: 88,
                        groupAlignment: -0.85,
                        labelType: NavigationRailLabelType.all,
                        indicatorColor: c.accentSoft,
                        indicatorShape: const StadiumBorder(),
                        selectedIconTheme:
                            IconThemeData(color: c.accent, size: 22),
                        unselectedIconTheme:
                            IconThemeData(color: c.textSecondary, size: 22),
                        selectedLabelTextStyle: TextStyle(
                          color: c.accent,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                        unselectedLabelTextStyle: TextStyle(
                          color: c.textSecondary,
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                        ),
                        destinations: _navItems
                            .map(
                              (item) => NavigationRailDestination(
                                icon: Icon(item.icon),
                                label: Text(item.label),
                              ),
                            )
                            .toList(),
                      ),
                    ),
                  ),
                  Expanded(child: activeBody),
                ],
              ),
            );
          }

          // Celular: Cápsula flutuante Liquid Glass respeitando SafeArea
          return Scaffold(
            backgroundColor: c.bgCanvas,
            body: activeBody,
            bottomNavigationBar: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
                child: GymGlassCapsule(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                  child: Row(
                    children: List.generate(_navItems.length, (index) {
                      final item = _navItems[index];
                      final bool selected = _currentIndex == index;
                      return Expanded(
                        child: Semantics(
                          button: true,
                          selected: selected,
                          label: item.label,
                          child: InkWell(
                            borderRadius: BorderRadius.circular(24),
                            onTap: () => _onTabSelected(index),
                            child: AnimatedContainer(
                              duration: reduceMotion
                                  ? Duration.zero
                                  : const Duration(milliseconds: 180),
                              curve: Curves.easeOutCubic,
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              decoration: BoxDecoration(
                                color: selected
                                    ? c.accentSoft
                                    : Colors.transparent,
                                borderRadius: BorderRadius.circular(24),
                              ),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    item.icon,
                                    size: 21,
                                    color:
                                        selected ? c.accent : c.textSecondary,
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    item.label,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color:
                                          selected ? c.accent : c.textSecondary,
                                      fontSize: 11,
                                      fontWeight: selected
                                          ? FontWeight.w700
                                          : FontWeight.w500,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      );
                    }),
                  ),
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}