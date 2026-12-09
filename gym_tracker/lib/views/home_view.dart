import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../services/health_service.dart';
import '../theme/gym_theme.dart';
import 'ai_generation_view.dart';
import 'active_workout_view.dart';

class HomeView extends StatefulWidget {
  const HomeView({super.key});

  @override
  State<HomeView> createState() => _HomeViewState();
}

class _HomeViewState extends State<HomeView> {
  bool _isLoading = true;
  String _userName = 'Atleta';
  String _userGoal = 'Hipertrofia';

  int _totalWorkouts = 0;
  int _workoutsThisWeek = 0;
  int _streak = 0;
  int _todayCalories = 0;

  bool _isHealthConnected = false;
  bool _isSyncingHealth = false;
  int _todaySteps = 0;

  bool _hasSavedActiveSession = false;

  final List<String> _daysOfWeek = ['Seg', 'Ter', 'Qua', 'Qui', 'Sex', 'Sáb', 'Dom'];
  List<bool> _weekActivity = List.filled(7, false);

  String _todayDayStr = '';
  String _todayWorkoutTitle = '';
  bool _hasWorkoutToday = false;
  List<Map<String, dynamic>> _todayExercises = [];

  @override
  void initState() {
    super.initState();
    _todayDayStr = _daysOfWeek[DateTime.now().weekday - 1];
    _todayWorkoutTitle = 'Treino de $_todayDayStr';
    _loadData();
  }

  Future<void> _loadData() async {
    final user = FirebaseAuth.instance.currentUser;
    final uid = user?.uid ?? 'default';
    final prefs = await SharedPreferences.getInstance();

    String? finalName = prefs.getString('userName') ?? prefs.getString('name');
    if (finalName == null || finalName.trim().isEmpty) {
      if (user != null && user.displayName != null && user.displayName!.trim().isNotEmpty) {
        finalName = user.displayName;
      }
    }
    if ((finalName == null || finalName.trim().isEmpty) && user != null) {
      try {
        final doc = await FirebaseFirestore.instance.collection('users').doc(uid).get();
        if (doc.exists && doc.data()!.containsKey('name')) {
          finalName = doc.data()!['name'];
          await prefs.setString('userName', finalName!);
        }
      } catch (e) {
        debugPrint('Erro Firestore: $e');
      }
    }
    if (finalName == null || finalName.trim().isEmpty) {
      finalName = user?.email?.split('@').first ?? 'Atleta';
    }

    _userName = finalName;
    _userGoal = prefs.getString('userGoal') ?? 'Hipertrofia';

    // Verifica se há uma sessão de treino pausada/em andamento
    final String? activeSession = prefs.getString('active_workout_session_$uid');
    _hasSavedActiveSession = activeSession != null && activeSession.isNotEmpty;

    final String? historyJson = prefs.getString('workout_history_$uid');
    if (historyJson != null) {
      try {
        List<dynamic> history = jsonDecode(historyJson);
        _calculateStats(history);
      } catch (e) {
        debugPrint('Erro ao decodificar histórico: $e');
      }
    }

    _hasWorkoutToday = false;
    _todayExercises = [];
    _todayWorkoutTitle = 'Treino de $_todayDayStr';

    final String? workoutsJson = prefs.getString('gym_workouts_$uid');
    if (workoutsJson != null) {
      try {
        Map<String, dynamic> plans = jsonDecode(workoutsJson);

        if (plans.containsKey(_todayDayStr) &&
            plans[_todayDayStr] is List &&
            (plans[_todayDayStr] as List).isNotEmpty) {
          _hasWorkoutToday = true;
          _todayExercises = List<Map<String, dynamic>>.from(plans[_todayDayStr]);
          final String? customTitle = prefs.getString('workout_title_${uid}_$_todayDayStr');
          if (customTitle != null && customTitle.isNotEmpty) {
            _todayWorkoutTitle = customTitle;
          }
        } else {
          for (final entry in plans.entries.toList().reversed) {
            if (!_daysOfWeek.contains(entry.key) &&
                entry.value is List &&
                (entry.value as List).isNotEmpty) {
              _hasWorkoutToday = true;
              _todayWorkoutTitle = entry.key;
              _todayExercises = List<Map<String, dynamic>>.from(entry.value);

              plans[_todayDayStr] = entry.value;
              await prefs.setString('gym_workouts_$uid', jsonEncode(plans));
              await prefs.setString('workout_title_${uid}_$_todayDayStr', entry.key);
              break;
            }
          }
        }
      } catch (e) {
        debugPrint('Erro ao ler plano de hoje: $e');
      }
    }

    _isHealthConnected = prefs.getBool('health_connected_$uid') ?? false;
    if (_isHealthConnected) {
      _todaySteps = await HealthService.getTodaySteps();
    }

    if (mounted) setState(() => _isLoading = false);
  }

  Future<void> _openAiGeneratorAndPlanForToday() async {
    HapticFeedback.selectionClick();
    final user = FirebaseAuth.instance.currentUser;
    final uid = user?.uid ?? 'default';
    final prefs = await SharedPreferences.getInstance();

    Map<String, dynamic> beforePlans = {};
    final String? beforeJson = prefs.getString('gym_workouts_$uid');
    if (beforeJson != null) {
      try {
        beforePlans = Map<String, dynamic>.from(jsonDecode(beforeJson));
      } catch (_) {}
    }

    if (!mounted) return;
    await Navigator.push(context, MaterialPageRoute(builder: (_) => const AiGenerationView()));

    final String? afterJson = prefs.getString('gym_workouts_$uid');
    if (afterJson != null) {
      try {
        Map<String, dynamic> afterPlans = Map<String, dynamic>.from(jsonDecode(afterJson));
        String? newlyGeneratedKey;
        List<dynamic>? newlyGeneratedExercises;

        for (final entry in afterPlans.entries) {
          if (entry.value is List && (entry.value as List).isNotEmpty) {
            final beforeVal = jsonEncode(beforePlans[entry.key]);
            final afterVal = jsonEncode(entry.value);
            if (!beforePlans.containsKey(entry.key) || beforeVal != afterVal) {
              newlyGeneratedKey = entry.key;
              newlyGeneratedExercises = entry.value as List<dynamic>;
            }
          }
        }

        if (newlyGeneratedExercises != null && newlyGeneratedExercises.isNotEmpty) {
          afterPlans[_todayDayStr] = newlyGeneratedExercises;
          await prefs.setString('gym_workouts_$uid', jsonEncode(afterPlans));

          if (newlyGeneratedKey != null && !_daysOfWeek.contains(newlyGeneratedKey)) {
            await prefs.setString('workout_title_${uid}_$_todayDayStr', newlyGeneratedKey);
          } else {
            await prefs.remove('workout_title_${uid}_$_todayDayStr');
          }

          if (user != null) {
            FirebaseFirestore.instance
                .collection('users')
                .doc(uid)
                .set({'workouts': afterPlans}, SetOptions(merge: true))
                .catchError((_) {});
          }
        }
      } catch (e) {
        debugPrint('Erro ao vincular treino gerado ao dia de hoje: $e');
      }
    }

    await _loadData();
  }

  Future<void> _startTodayWorkout() async {
    HapticFeedback.mediumImpact();
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (context) => ActiveWorkoutView(
          day: _todayWorkoutTitle,
          exercises: _todayExercises,
        ),
      ),
    );
    _loadData();
  }

  Future<void> _connectOrSyncHealth() async {
    HapticFeedback.selectionClick();
    setState(() => _isSyncingHealth = true);

    final user = FirebaseAuth.instance.currentUser;
    final uid = user?.uid ?? 'default';
    final prefs = await SharedPreferences.getInstance();

    final bool authorized = await HealthService.requestPermissions();
    if (authorized) {
      final int steps = await HealthService.getTodaySteps();
      await prefs.setBool('health_connected_$uid', true);

      if (mounted) {
        setState(() {
          _isHealthConnected = true;
          _todaySteps = steps;
          _isSyncingHealth = false;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('Health Connect atualizado.'),
            backgroundColor: context.gym.accent,
          ),
        );
      }
    } else {
      if (mounted) {
        setState(() => _isSyncingHealth = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('Verifique as permissões no app Health Connect.'),
            backgroundColor: context.gym.signalEnergy,
          ),
        );
      }
    }
  }

  void _calculateStats(List<dynamic> history) {
    _totalWorkouts = history.length;
    _workoutsThisWeek = 0;
    _todayCalories = 0;

    final now = DateTime.now();
    final String todayStr =
        '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';

    Set<String> historyDates = {};

    for (var w in history) {
      if (w is Map && w['dateIso'] != null) {
        final d = DateTime.tryParse(w['dateIso'].toString());
        if (d != null) {
          final String dStr =
              '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
          historyDates.add(dStr);

          if (dStr == todayStr) {
            int? wCal = int.tryParse(w['calories']?.toString() ?? '');
            if (wCal != null && wCal > 0) {
              _todayCalories += wCal;
            } else if (w['exercises'] is List) {
              int setsToday = 0;
              for (var ex in w['exercises']) {
                if (ex is Map && ex['sets'] is List) {
                  setsToday += (ex['sets'] as List).where((s) => s['isCompleted'] == true).length;
                }
              }
              _todayCalories += (setsToday * 8);
            }
          }
        }
      }
    }

    int currentWeekday = now.weekday;
    DateTime monday = now.subtract(Duration(days: currentWeekday - 1));

    for (int i = 0; i < 7; i++) {
      DateTime day = monday.add(Duration(days: i));
      String dateStr =
          '${day.year}-${day.month.toString().padLeft(2, '0')}-${day.day.toString().padLeft(2, '0')}';

      if (historyDates.contains(dateStr)) {
        _weekActivity[i] = true;
        _workoutsThisWeek++;
      } else {
        _weekActivity[i] = false;
      }
    }

    int currentStreak = 0;
    DateTime checkDate = now;
    String checkDateStr = todayStr;

    if (!historyDates.contains(checkDateStr)) {
      checkDate = checkDate.subtract(const Duration(days: 1));
      checkDateStr =
          '${checkDate.year}-${checkDate.month.toString().padLeft(2, '0')}-${checkDate.day.toString().padLeft(2, '0')}';
    }

    while (historyDates.contains(checkDateStr)) {
      currentStreak++;
      checkDate = checkDate.subtract(const Duration(days: 1));
      checkDateStr =
          '${checkDate.year}-${checkDate.month.toString().padLeft(2, '0')}-${checkDate.day.toString().padLeft(2, '0')}';
    }

    _streak = currentStreak;
  }

  String _getGreeting() {
    final hour = DateTime.now().hour;
    if (hour < 12) return 'Bom dia';
    if (hour < 18) return 'Boa tarde';
    return 'Boa noite';
  }

  String _formatPlanTitle(String raw) {
    if (raw.toLowerCase().startsWith('treino')) return raw;
    return 'Treino de $raw';
  }

  String _formatGoal(String goal) {
    if (goal.isEmpty) return 'Hipertrofia';
    final lower = goal.toLowerCase();
    return lower[0].toUpperCase() + lower.substring(1);
  }

  @override
  Widget build(BuildContext context) {
    final c = context.gym;

    if (_isLoading) {
      return Scaffold(
        backgroundColor: c.bgCanvas,
        body: Center(child: CircularProgressIndicator(color: c.accent)),
      );
    }

    return Scaffold(
      backgroundColor: c.bgCanvas,
      body: SafeArea(
        bottom: false,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final bool isWide = constraints.maxWidth >= 720;
            final double horizontalPad = isWide ? 32 : 20;

            return RefreshIndicator(
              color: c.accent,
              backgroundColor: c.surfacePrimary,
              onRefresh: _loadData,
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: EdgeInsets.fromLTRB(horizontalPad, 20, horizontalPad, MediaQuery.of(context).padding.bottom + 24),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 960),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // --- CABEÇALHO LIMPO ---
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${_getGreeting()}, ${_userName.split(' ').first}',
                                    style: TextStyle(
                                      color: c.textSecondary,
                                      fontSize: 15,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    'Resumo de hoje',
                                    style: TextStyle(
                                      color: c.textPrimary,
                                      fontSize: 28,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: -0.7,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Semantics(
                              label: 'Perfil de $_userName',
                              child: Container(
                                width: 44,
                                height: 44,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: c.surfacePrimary,
                                  shape: BoxShape.circle,
                                  border: Border.all(color: c.borderSubtle),
                                ),
                                child: Text(
                                  _userName.isNotEmpty ? _userName[0].toUpperCase() : 'A',
                                  style: TextStyle(
                                    color: c.accent,
                                    fontSize: 18,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 24),

                        // --- LAYOUT ADAPTATIVO: 2 COLUNAS NO TABLET/DEX, 1 NO CELULAR ---
                        if (isWide)
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(flex: 6, child: _buildTodayPlanCard(c)),
                              const SizedBox(width: 20),
                              Expanded(flex: 5, child: _buildEnergyAndHealthCard(c)),
                            ],
                          )
                        else ...[
                          _buildTodayPlanCard(c),
                          const SizedBox(height: 16),
                          _buildEnergyAndHealthCard(c),
                        ],

                        const SizedBox(height: 16),

                        // --- MÉTRICAS DE CONSISTÊNCIA (3 CARDS LIMPOS) ---
                        Row(
                          children: [
                            _buildStatCard(
                              c,
                              icon: LucideIcons.flame,
                              iconColor: c.signalEnergy,
                              value: '$_streak',
                              label: 'Sequência',
                            ),
                            const SizedBox(width: 12),
                            _buildStatCard(
                              c,
                              icon: LucideIcons.zap,
                              iconColor: c.accent,
                              value: '$_workoutsThisWeek',
                              label: 'Na semana',
                            ),
                            const SizedBox(width: 12),
                            _buildStatCard(
                              c,
                              icon: LucideIcons.trophy,
                              iconColor: c.textPrimary,
                              value: '$_totalWorkouts',
                              label: 'Total',
                            ),
                          ],
                        ),

                        const SizedBox(height: 16),

                        // --- ATIVIDADE DA SEMANA ---
                        _buildWeeklyActivityCard(c),
                      ],
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  /// Card principal de foco da tela: Plano de Hoje + ações claras sem sobreposição de FAB
  Widget _buildTodayPlanCard(GymColors c) {
    final bool canStart = _hasWorkoutToday || _hasSavedActiveSession;

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: c.surfacePrimary,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color: _hasSavedActiveSession ? c.accent.withOpacity(0.55) : c.borderSubtle,
          width: _hasSavedActiveSession ? 1.5 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(
                  color: c.accentSoft,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  _hasSavedActiveSession
                      ? 'Em andamento • $_todayDayStr'
                      : 'Hoje ($_todayDayStr) • ${_formatGoal(_userGoal)}',
                  style: TextStyle(
                    color: c.accent,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            _hasWorkoutToday ? _formatPlanTitle(_todayWorkoutTitle) : 'Dia de descanso',
            style: TextStyle(
              color: c.textPrimary,
              fontSize: 24,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.6,
            ),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 6),
          Text(
            _hasSavedActiveSession
                ? 'Você tem séries salvas prontas para continuar.'
                : _hasWorkoutToday
                    ? '${_todayExercises.length} exercícios planejados para hoje'
                    : 'Nenhum exercício agendado. Gere um treino personalizado com IA.',
            style: TextStyle(
              color: c.textSecondary,
              fontSize: 14,
              height: 1.35,
            ),
          ),
          const SizedBox(height: 20),

          // Ações com área de toque confortável (>= 48 pt)
          Row(
            children: [
              if (canStart) ...[
                Expanded(
                  flex: 3,
                  child: SizedBox(
                    height: 48,
                    child: ElevatedButton.icon(
                      onPressed: _startTodayWorkout,
                      icon: Icon(LucideIcons.play, color: c.onAccent, size: 18),
                      label: Text(
                        _hasSavedActiveSession ? 'Retomar treino' : 'Iniciar treino',
                        style: TextStyle(
                          color: c.onAccent,
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: c.accent,
                        elevation: 0,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
              ],
              Expanded(
                flex: canStart ? 2 : 1,
                child: SizedBox(
                  height: 48,
                  child: canStart
                      ? OutlinedButton.icon(
                          onPressed: _openAiGeneratorAndPlanForToday,
                          icon: Icon(LucideIcons.sparkles, color: c.textPrimary, size: 17),
                          label: Text(
                            'IA',
                            style: TextStyle(
                              color: c.textPrimary,
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          style: OutlinedButton.styleFrom(
                            backgroundColor: c.surfaceElevated,
                            side: BorderSide(color: c.borderSubtle),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                          ),
                        )
                      : ElevatedButton.icon(
                          onPressed: _openAiGeneratorAndPlanForToday,
                          icon: Icon(LucideIcons.sparkles, color: c.onAccent, size: 18),
                          label: Text(
                            'Gerar treino com IA',
                            style: TextStyle(
                              color: c.onAccent,
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: c.accent,
                            elevation: 0,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                          ),
                        ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// Painel de Telemetria Diária: Calorias Ativas + Passos (Health Connect)
  Widget _buildEnergyAndHealthCard(GymColors c) {
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: c.surfacePrimary,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: c.borderSubtle),
      ),
      child: Column(
        children: [
          Row(
            children: [
              // Bloco 1: Calorias ativas
              Expanded(
                child: Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: c.signalEnergy.withOpacity(0.14),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Icon(LucideIcons.flame, color: c.signalEnergy, size: 22),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Calorias ativas',
                            style: TextStyle(
                              color: c.textSecondary,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '$_todayCalories kcal',
                            style: GymTheme.tabular(
                              TextStyle(
                                color: c.textPrimary,
                                fontSize: 19,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              Container(width: 1, height: 38, color: c.borderSubtle),
              const SizedBox(width: 14),
              // Bloco 2: Passos
              Expanded(
                child: Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: c.accentSoft,
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Icon(LucideIcons.footprints, color: c.accent, size: 22),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Passos hoje',
                            style: TextStyle(
                              color: c.textSecondary,
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            _isHealthConnected ? '$_todaySteps' : '--',
                            style: GymTheme.tabular(
                              TextStyle(
                                color: c.textPrimary,
                                fontSize: 19,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Divider(color: c.borderSubtle, height: 1),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Row(
                  children: [
                    Icon(
                      LucideIcons.heartPulse,
                      color: _isHealthConnected ? c.accent : c.textSecondary,
                      size: 18,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _isHealthConnected ? 'Health Connect ativo' : 'Health Connect',
                        style: TextStyle(
                          color: c.textSecondary,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              _isSyncingHealth
                  ? SizedBox(
                      width: 24,
                      height: 24,
                      child: CircularProgressIndicator(color: c.accent, strokeWidth: 2),
                    )
                  : SizedBox(
                      height: 40,
                      child: TextButton(
                        onPressed: _connectOrSyncHealth,
                        style: TextButton.styleFrom(
                          backgroundColor: _isHealthConnected ? c.surfaceElevated : c.accent,
                          foregroundColor: _isHealthConnected ? c.accent : c.onAccent,
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        child: Text(
                          _isHealthConnected ? 'Atualizar' : 'Conectar',
                          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13),
                        ),
                      ),
                    ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildStatCard(
    GymColors c, {
    required IconData icon,
    required Color iconColor,
    required String value,
    required String label,
  }) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 18, horizontal: 12),
        decoration: BoxDecoration(
          color: c.surfacePrimary,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: c.borderSubtle),
        ),
        child: Column(
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, color: iconColor, size: 18),
                const SizedBox(width: 6),
                Text(
                  value,
                  style: GymTheme.tabular(
                    TextStyle(
                      color: c.textPrimary,
                      fontSize: 22,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              label,
              style: TextStyle(
                color: c.textSecondary,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildWeeklyActivityCard(GymColors c) {
    final int todayIndex = DateTime.now().weekday - 1;

    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: c.surfacePrimary,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: c.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Atividade da semana',
                style: TextStyle(
                  color: c.textPrimary,
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(
                '$_workoutsThisWeek de 7 dias',
                style: GymTheme.tabular(
                  TextStyle(
                    color: c.textSecondary,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: List.generate(7, (index) {
              final bool isActive = _weekActivity[index];
              final bool isToday = index == todayIndex;

              return Semantics(
                label: '${_daysOfWeek[index]}: ${isActive ? "treino concluído" : "sem treino"}',
                child: Column(
                  children: [
                    Container(
                      width: 38,
                      height: 38,
                      decoration: BoxDecoration(
                        color: isActive ? c.accent : c.surfaceElevated,
                        shape: BoxShape.circle,
                        border: isToday && !isActive
                            ? Border.all(color: c.accent, width: 1.5)
                            : null,
                      ),
                      child: isActive
                          ? Icon(LucideIcons.check, color: c.onAccent, size: 18)
                          : null,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      _daysOfWeek[index],
                      style: TextStyle(
                        color: isActive || isToday ? c.textPrimary : c.textSecondary,
                        fontSize: 12,
                        fontWeight: isActive || isToday ? FontWeight.w700 : FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              );
            }),
          ),
        ],
      ),
    );
  }
}