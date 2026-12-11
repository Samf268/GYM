import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'theme/gym_theme.dart';
import 'services/update_service.dart';
import 'services/rest_notification_service.dart';

import 'views/home_view.dart';
import 'views/workouts_view.dart';
import 'views/progress_view.dart';
import 'views/profile_view.dart';
import 'views/onboarding_view.dart';
import 'views/initial_assessment_view.dart';
import 'firebase_options.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await AppUpdateService.getCurrentVersion();
  await RestNotificationService.initialize();
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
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
                final uid = snapshot.data!.uid;
                return _PostLoginGate(key: ValueKey(uid), uid: uid);
              }

              return OnboardingView(onFinish: () {});
            },
          ),
        );
      },
    );
  }
}

class _PostLoginGate extends StatefulWidget {
  final String uid;
  const _PostLoginGate({super.key, required this.uid});

  @override
  State<_PostLoginGate> createState() => _PostLoginGateState();
}

class _PostLoginGateState extends State<_PostLoginGate> {
  bool? _assessmentDone;

  @override
  void initState() {
    super.initState();
    _checkAssessmentStatus();
  }

  Future<void> _checkAssessmentStatus() async {
    final prefs = await SharedPreferences.getInstance();
    bool done = prefs.getBool('assessment_done_${widget.uid}') ?? false;

    if (!done) {
      try {
        final doc = await FirebaseFirestore.instance
            .collection('users')
            .doc(widget.uid)
            .get();
        if (doc.exists && doc.data()?['assessmentDone'] == true) {
          done = true;
          await prefs.setBool('assessment_done_${widget.uid}', true);
        }
      } catch (e) {
        debugPrint('Erro ao verificar avaliação inicial: $e');
      }
    }

    if (mounted) {
      setState(() => _assessmentDone = done);
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.gym;

    if (_assessmentDone == null) {
      return Scaffold(
        backgroundColor: c.bgCanvas,
        body: Center(child: CircularProgressIndicator(color: c.accent)),
      );
    }

    if (_assessmentDone == false) {
      return InitialAssessmentView(
        onCompleted: () {
          if (mounted) {
            setState(() => _assessmentDone = true);
          }
        },
      );
    }

    return const MainNavigator();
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

  @override
  void initState() {
    super.initState();
    _checkOtaSilently();
  }

  Future<void> _checkOtaSilently() async {
    final info = await AppUpdateService.checkForUpdate();
    if (!mounted || info == null || !info.hasUpdate) return;
    await AppUpdateService.showUpdateDialog(context, info);
  }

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
            systemNavigationBarColor: Colors.transparent,
            systemNavigationBarDividerColor: Colors.transparent,
            systemNavigationBarIconBrightness: Brightness.light,
          )
        : SystemUiOverlayStyle.dark.copyWith(
            statusBarColor: Colors.transparent,
            systemNavigationBarColor: Colors.transparent,
            systemNavigationBarDividerColor: Colors.transparent,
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

          // Tablet / DeX: barra lateral flutuante Liquid Glass
          if (useRail) {
            return Scaffold(
              backgroundColor: c.bgCanvas,
              body: Stack(
                children: [
                  Positioned.fill(
                    child: Padding(
                      padding: const EdgeInsets.only(left: 108),
                      child: activeBody,
                    ),
                  ),
                  Positioned(
                    left: 16,
                    top: 16,
                    bottom: 16,
                    child: SafeArea(
                      child: SizedBox(
                        width: 82,
                        child: GymGlassCapsule(
                          borderRadius: 28,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 14,
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.max,
                            children: [
                              const SizedBox(height: 6),
                              ...List.generate(_navItems.length, (index) {
                                final item = _navItems[index];
                                final bool selected = _currentIndex == index;
                                return Padding(
                                  padding: const EdgeInsets.only(bottom: 8),
                                  child: _buildGlassTabItem(
                                    c,
                                    item: item,
                                    selected: selected,
                                    reduceMotion: reduceMotion,
                                    onTap: () => _onTabSelected(index),
                                  ),
                                );
                              }),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            );
          }

          // Celular: cápsula flutuante Liquid Glass real (conteúdo rola por trás)
          final media = MediaQuery.of(context);

          return Scaffold(
            backgroundColor: c.bgCanvas,
            extendBody: true,
            body: MediaQuery(
              data: media.copyWith(
                padding: media.padding.copyWith(
                  bottom: media.padding.bottom + 88,
                ),
              ),
              child: activeBody,
            ),
            bottomNavigationBar: SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 0, 18, 12),
                child: GymGlassCapsule(
                  borderRadius: 34,
                  padding: const EdgeInsets.all(6),
                  child: Row(
                    children: List.generate(_navItems.length, (index) {
                      final item = _navItems[index];
                      final bool selected = _currentIndex == index;
                      return Expanded(
                        child: _buildGlassTabItem(
                          c,
                          item: item,
                          selected: selected,
                          reduceMotion: reduceMotion,
                          onTap: () => _onTabSelected(index),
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

  Widget _buildGlassTabItem(
    GymColors c, {
    required _NavItem item,
    required bool selected,
    required bool reduceMotion,
    required VoidCallback onTap,
  }) {
    final Color pillFill = c.isDark
        ? Colors.white.withOpacity(0.14)
        : Colors.black.withOpacity(0.08);
    final Color pillBorder = c.isDark
        ? Colors.white.withOpacity(0.18)
        : Colors.white.withOpacity(0.75);

    return Semantics(
      button: true,
      selected: selected,
      label: item.label,
      child: InkWell(
        borderRadius: BorderRadius.circular(26),
        onTap: onTap,
        child: AnimatedContainer(
          duration: reduceMotion
              ? Duration.zero
              : const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          width: double.infinity,
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
          decoration: BoxDecoration(
            color: selected ? pillFill : Colors.transparent,
            borderRadius: BorderRadius.circular(26),
            border: selected ? Border.all(color: pillBorder, width: 0.8) : null,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                item.icon,
                size: 21,
                color: selected ? c.accent : c.textSecondary,
              ),
              const SizedBox(height: 3),
              Text(
                item.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: selected ? c.accent : c.textSecondary,
                  fontSize: 11,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
