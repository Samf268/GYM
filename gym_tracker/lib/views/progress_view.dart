import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:fl_chart/fl_chart.dart';
import '../models/workout.dart';
import '../services/workout_analytics_service.dart';
import '../services/workout_history_service.dart';
import '../theme/gym_theme.dart';
import '../widgets/training_tools_sheet.dart';

class ProgressView extends StatefulWidget {
  const ProgressView({super.key});

  @override
  State<ProgressView> createState() => _ProgressViewState();
}

class _ProgressViewState extends State<ProgressView> {
  bool _isLoading = true;
  List<WorkoutSession> _history = [];
  List<FlSpot> _chartData = [];
  double _maxVolume = 100;
  double _weeklyTotalVolume = 0;

  WeeklyStreakStats _streak = const WeeklyStreakStats(
    currentStreakWeeks: 0,
    bestStreakWeeks: 0,
    workoutsThisWeek: 0,
    totalWorkouts: 0,
  );
  List<MuscleGroupVolume> _muscleVolume7d = [];
  List<ExercisePr> _prs = [];
  String? _selectedExercise;
  List<ExerciseProgressPoint> _exercisePoints = [];

  @override
  void initState() {
    super.initState();
    _syncAndLoadHistory();
  }

  Future<void> _syncAndLoadHistory() async {
    try {
      final local = await WorkoutHistoryService.loadLocalHistory();
      if (mounted) {
        setState(() {
          _history = local;
          _recomputeAnalytics();
          _isLoading = false;
        });
      }

      final merged = await WorkoutHistoryService.syncAndLoadHistory();
      if (mounted) {
        setState(() {
          _history = merged;
          _recomputeAnalytics();
          _isLoading = false;
        });
      }
    } catch (e) {
      debugPrint('Erro ao carregar histórico: $e');
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _recomputeAnalytics() {
    _calculateChartData();
    _streak = WorkoutAnalyticsService.computeWeeklyStreak(_history);
    _muscleVolume7d =
        WorkoutAnalyticsService.computeMuscleGroupVolumeLast7Days(_history);
    _prs = WorkoutAnalyticsService.computeExercisePrs(_history);

    if (_prs.isEmpty) {
      _selectedExercise = null;
      _exercisePoints = [];
      return;
    }

    final bool stillExists = _selectedExercise != null &&
        _prs.any((p) => p.exerciseName == _selectedExercise);
    _selectedExercise =
        stillExists ? _selectedExercise : _prs.first.exerciseName;
    _exercisePoints = WorkoutAnalyticsService.computeExerciseProgression(
      _history,
      _selectedExercise!,
    );
  }

  void _selectExercise(String exerciseName) {
    HapticFeedback.selectionClick();
    setState(() {
      _selectedExercise = exerciseName;
      _exercisePoints = WorkoutAnalyticsService.computeExerciseProgression(
        _history,
        exerciseName,
      );
    });
  }

  void _calculateChartData() {
    final now = DateTime.now();
    final List<FlSpot> spots = [];
    double maxVol = 0;
    double totalWeek = 0;

    for (int i = 6; i >= 0; i--) {
      final DateTime targetDate = now.subtract(Duration(days: i));
      double dailyVolume = 0;

      for (final workout in _history) {
        final wDate = workout.localDate;
        if (wDate.year == targetDate.year &&
            wDate.month == targetDate.month &&
            wDate.day == targetDate.day) {
          dailyVolume += workout.totalVolume;
        }
      }

      totalWeek += dailyVolume;
      if (dailyVolume > maxVol) maxVol = dailyVolume;
      spots.add(FlSpot((6 - i).toDouble(), dailyVolume));
    }

    _chartData = spots;
    _weeklyTotalVolume = totalWeek;
    _maxVolume = maxVol > 0 ? maxVol + (maxVol * 0.22) : 100;
  }

  Future<bool> _confirmDeleteWorkoutDialog(
      String workoutName, String workoutDate) async {
    final c = context.gym;

    final bool? confirmed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return AlertDialog(
          backgroundColor: c.surfacePrimary,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
            side: BorderSide(color: c.signalDestructive.withOpacity(0.35)),
          ),
          title: Row(
            children: [
              Icon(LucideIcons.circleAlert,
                  color: c.signalDestructive, size: 24),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Apagar do histórico?',
                  style: TextStyle(
                    color: c.textPrimary,
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          content: Text(
            'Deseja mesmo apagar "$workoutName" ($workoutDate) do seu histórico?',
            style: TextStyle(color: c.textSecondary, fontSize: 14, height: 1.4),
          ),
          actionsPadding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
          actions: [
            Row(
              children: [
                Expanded(
                  child: SizedBox(
                    height: 46,
                    child: ElevatedButton(
                      onPressed: () => Navigator.pop(dialogContext, false),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: c.accent,
                        foregroundColor: c.onAccent,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      child: const Text(
                        'Manter',
                        style: TextStyle(
                            fontWeight: FontWeight.w800, fontSize: 14),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: SizedBox(
                    height: 46,
                    child: OutlinedButton(
                      onPressed: () => Navigator.pop(dialogContext, true),
                      style: OutlinedButton.styleFrom(
                        side: BorderSide(color: c.signalDestructive),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      child: Text(
                        'Apagar',
                        style: TextStyle(
                          color: c.signalDestructive,
                          fontWeight: FontWeight.w800,
                          fontSize: 14,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ],
        );
      },
    );

    return confirmed ?? false;
  }

  Future<void> _deleteWorkout(int index) async {
    HapticFeedback.lightImpact();
    final WorkoutSession deletedWorkout = _history[index];

    setState(() {
      _history.removeAt(index);
      _recomputeAnalytics();
    });

    try {
      await WorkoutHistoryService.deleteWorkout(
        deletedWorkout.id,
        uid: deletedWorkout.userUid,
      );

      if (!mounted) return;
      ScaffoldMessenger.of(context).clearSnackBars();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('Treino apagado do histórico.'),
          duration: const Duration(seconds: 5),
          action: SnackBarAction(
            label: 'Desfazer',
            onPressed: () => _restoreDeletedWorkout(index, deletedWorkout),
          ),
        ),
      );
    } catch (e) {
      debugPrint('Erro ao apagar treino: $e');
    }
  }

  Future<void> _restoreDeletedWorkout(
      int originalIndex, WorkoutSession workoutToRestore) async {
    try {
      await WorkoutHistoryService.restoreWorkout(workoutToRestore);

      if (!mounted) return;
      setState(() {
        final safeIndex = originalIndex.clamp(0, _history.length);
        _history.insert(
          safeIndex,
          workoutToRestore.copyWith(
            updatedAtUtc: DateTime.now().toUtc(),
            isSynced: false,
          ),
        );
        _recomputeAnalytics();
      });

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('Treino restaurado.'),
          backgroundColor: context.gym.accent,
          duration: const Duration(seconds: 2),
        ),
      );
    } catch (e) {
      debugPrint('Erro ao restaurar treino: $e');
    }
  }

  String _formatDate(DateTime date) {
    final d = date.toLocal();
    return '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
  }

  String _formatShortDate(DateTime date) {
    final d = date.toLocal();
    return '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}';
  }

  String _formatWeight(double weight) {
    if (weight == weight.roundToDouble()) {
      return weight.toInt().toString();
    }
    return weight
        .toStringAsFixed(2)
        .replaceFirst(RegExp(r'0+$'), '')
        .replaceFirst(RegExp(r'\.$'), '');
  }

  String _formatVolume(double volume) {
    if (volume >= 1000) {
      return '${(volume / 1000).toStringAsFixed(1)} t';
    }
    return '${volume.round()} kg';
  }

  Widget _buildSummaryStrip(GymColors c) {
    return Row(
      children: [
        Expanded(
          child: _buildKpiTile(
            c,
            icon: LucideIcons.flame,
            iconColor: c.signalEnergy,
            value: '${_streak.currentStreakWeeks} sem',
            label: 'Streak semanal',
            footnote: 'Recorde: ${_streak.bestStreakWeeks} sem',
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _buildKpiTile(
            c,
            icon: Icons.calendar_today_rounded,
            iconColor: c.accent,
            value: '${_streak.workoutsThisWeek}',
            label: 'Esta semana',
            footnote: '${_streak.totalWorkouts} no total',
          ),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: _buildKpiTile(
            c,
            icon: Icons.emoji_events_rounded,
            iconColor: c.signalSuccess,
            value: '${_prs.length}',
            label: 'PRs ativos',
            footnote: _prs.isNotEmpty
                ? 'Top ${_formatWeight(_prs.first.bestEstimated1Rm)} kg'
                : 'Sem cargas',
          ),
        ),
      ],
    );
  }

  Widget _buildKpiTile(
    GymColors c, {
    required IconData icon,
    required Color iconColor,
    required String value,
    required String label,
    required String footnote,
  }) {
    return GymSurfaceCard(
      borderRadius: 20,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 32,
            height: 32,
            decoration: BoxDecoration(
              color: iconColor.withOpacity(0.14),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, color: iconColor, size: 17),
          ),
          const SizedBox(height: 10),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GymTheme.tabular(
              TextStyle(
                color: c.textPrimary,
                fontSize: 18,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.4,
              ),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: c.textSecondary,
              fontSize: 11,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            footnote,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GymTheme.tabular(
              TextStyle(
                color: c.textSecondary,
                fontSize: 10,
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMuscleGroupCard(GymColors c) {
    if (_muscleVolume7d.isEmpty) return const SizedBox.shrink();

    final double topVol = _muscleVolume7d.first.totalVolume;
    final int topSets = _muscleVolume7d
        .map((g) => g.completedSets)
        .reduce((a, b) => a > b ? a : b);

    return GymSurfaceCard(
      borderRadius: 24,
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.bar_chart_rounded, color: c.accent, size: 19),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Volume por grupo muscular (7 dias)',
                  style: TextStyle(
                    color: c.textSecondary,
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          ..._muscleVolume7d.map((item) {
            final double ratio = topVol > 0
                ? (item.totalVolume / topVol).clamp(0.08, 1.0)
                : (topSets > 0
                    ? (item.completedSets / topSets).clamp(0.08, 1.0)
                    : 0.1);

            return Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        item.muscleGroup,
                        style: TextStyle(
                          color: c.textPrimary,
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        '${item.completedSets} ${item.completedSets == 1 ? "série" : "séries"} • ${_formatVolume(item.totalVolume)}',
                        style: GymTheme.tabular(
                          TextStyle(
                            color: c.textSecondary,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: LinearProgressIndicator(
                      value: ratio,
                      minHeight: 8,
                      backgroundColor: c.surfaceElevated,
                      valueColor: AlwaysStoppedAnimation<Color>(c.accent),
                    ),
                  ),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }

  Widget _buildPrAndProgressionCard(GymColors c) {
    if (_prs.isEmpty || _selectedExercise == null) {
      return const SizedBox.shrink();
    }

    final selectedPr = _prs.firstWhere(
      (p) => p.exerciseName == _selectedExercise,
      orElse: () => _prs.first,
    );

    final List<FlSpot> spots = [];
    double minVal = double.infinity;
    double maxVal = 0;

    for (int i = 0; i < _exercisePoints.length; i++) {
      final val = _exercisePoints[i].estimated1Rm;
      spots.add(FlSpot(i.toDouble(), val));
      if (val < minVal) minVal = val;
      if (val > maxVal) maxVal = val;
    }

    final double chartMinY =
        minVal == double.infinity ? 0 : (minVal * 0.85).floorToDouble();
    final double chartMaxY = maxVal <= chartMinY
        ? chartMinY + 20
        : (maxVal * 1.12).ceilToDouble();

    return GymSurfaceCard(
      borderRadius: 24,
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.emoji_events_rounded,
                  color: c.signalSuccess, size: 19),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'PRs e 1RM estimado por exercício',
                  style: TextStyle(
                    color: c.textSecondary,
                    fontWeight: FontWeight.w700,
                    fontSize: 13,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          DropdownButtonFormField<String>(
            value: selectedPr.exerciseName,
            isExpanded: true,
            dropdownColor: c.surfaceElevated,
            style: GymText.callout(c).copyWith(fontWeight: FontWeight.w700),
            decoration: InputDecoration(
              filled: true,
              fillColor: c.bgCanvas,
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide(color: c.borderSubtle),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide(color: c.borderSubtle),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide(color: c.accent, width: 1.5),
              ),
            ),
            items: _prs
                .map(
                  (pr) => DropdownMenuItem<String>(
                    value: pr.exerciseName,
                    child: Text(
                      pr.exerciseName,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                )
                .toList(),
            onChanged: (val) {
              if (val != null) _selectExercise(val);
            },
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: c.bgCanvas,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: c.borderSubtle),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Maior carga', style: GymText.caption1(c)),
                      const SizedBox(height: 4),
                      Text(
                        '${_formatWeight(selectedPr.maxWeight)} kg × ${selectedPr.maxWeightReps}',
                        style: GymTheme.tabular(
                          TextStyle(
                            color: c.textPrimary,
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: c.bgCanvas,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: c.borderSubtle),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('1RM estimado (Epley)', style: GymText.caption1(c)),
                      const SizedBox(height: 4),
                      Text(
                        '${_formatWeight(selectedPr.bestEstimated1Rm)} kg',
                        style: GymTheme.tabular(
                          TextStyle(
                            color: c.accent,
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          if (spots.length >= 2)
            SizedBox(
              height: 150,
              child: LineChart(
                LineChartData(
                  gridData: FlGridData(
                    show: true,
                    drawVerticalLine: false,
                    getDrawingHorizontalLine: (value) => FlLine(
                      color: c.borderSubtle,
                      strokeWidth: 1,
                    ),
                  ),
                  lineTouchData: LineTouchData(
                    touchTooltipData: LineTouchTooltipData(
                      getTooltipItems: (touched) {
                        return touched.map((spot) {
                          final idx = spot.x.toInt().clamp(
                                0,
                                _exercisePoints.length - 1,
                              );
                          final pt = _exercisePoints[idx];
                          return LineTooltipItem(
                            '${_formatShortDate(pt.dateLocal)}\n1RM: ${pt.estimated1Rm.toStringAsFixed(1)} kg\nMáx: ${_formatWeight(pt.maxWeight)} kg',
                            GymTheme.tabular(
                              TextStyle(
                                color: c.onAccent,
                                fontWeight: FontWeight.w700,
                                fontSize: 11,
                              ),
                            ),
                          );
                        }).toList();
                      },
                    ),
                  ),
                  titlesData: FlTitlesData(
                    rightTitles: const AxisTitles(
                      sideTitles: SideTitles(showTitles: false),
                    ),
                    topTitles: const AxisTitles(
                      sideTitles: SideTitles(showTitles: false),
                    ),
                    leftTitles: const AxisTitles(
                      sideTitles: SideTitles(showTitles: false),
                    ),
                    bottomTitles: AxisTitles(
                      sideTitles: SideTitles(
                        showTitles: true,
                        reservedSize: 24,
                        interval: spots.length > 5
                            ? (spots.length / 4).ceilToDouble()
                            : 1,
                        getTitlesWidget: (value, meta) {
                          final idx = value.toInt();
                          if (value != value.roundToDouble() ||
                              idx < 0 ||
                              idx >= _exercisePoints.length) {
                            return const SizedBox.shrink();
                          }
                          return SideTitleWidget(
                            axisSide: meta.axisSide,
                            space: 6,
                            child: Text(
                              _formatShortDate(_exercisePoints[idx].dateLocal),
                              style: GymTheme.tabular(
                                TextStyle(
                                  color: c.textSecondary,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                  borderData: FlBorderData(show: false),
                  minX: 0,
                  maxX: (spots.length - 1).toDouble(),
                  minY: chartMinY,
                  maxY: chartMaxY,
                  lineBarsData: [
                    LineChartBarData(
                      spots: spots,
                      isCurved: true,
                      preventCurveOverShooting: true,
                      color: c.signalSuccess,
                      barWidth: 3,
                      isStrokeCapRound: true,
                      dotData: FlDotData(
                        show: true,
                        getDotPainter: (spot, percent, barData, index) {
                          return FlDotCirclePainter(
                            radius: 3.5,
                            color: c.signalSuccess,
                            strokeWidth: 2,
                            strokeColor: c.surfacePrimary,
                          );
                        },
                      ),
                      belowBarData: BarAreaData(
                        show: true,
                        color: c.signalSuccess.withOpacity(0.14),
                      ),
                    ),
                  ],
                ),
              ),
            )
          else
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              decoration: BoxDecoration(
                color: c.bgCanvas,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: c.borderSubtle),
              ),
              child: Text(
                'Conclua mais 1 sessão com ${selectedPr.exerciseName} para ver a curva de progressão de 1RM.',
                style: GymText.caption1(c),
              ),
            ),
          if (_prs.length > 1) ...[
            const SizedBox(height: 16),
            Divider(color: c.borderSubtle, height: 1),
            const SizedBox(height: 12),
            Text(
              'Principais recordes (toque para ver a curva)',
              style: GymText.caption1(c).copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 8),
            ..._prs.take(5).map((pr) {
              final bool isSelected = pr.exerciseName == selectedPr.exerciseName;
              return InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => _selectExercise(pr.exerciseName),
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
                  margin: const EdgeInsets.only(bottom: 4),
                  decoration: BoxDecoration(
                    color: isSelected ? c.accentSoft : Colors.transparent,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              pr.exerciseName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: isSelected ? c.accent : c.textPrimary,
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              '${pr.muscleGroup} • ${_formatShortDate(pr.best1RmDateLocal)}',
                              style: GymText.caption1(c),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            '${_formatWeight(pr.maxWeight)} kg × ${pr.maxWeightReps}',
                            style: GymTheme.tabular(
                              TextStyle(
                                color: c.textPrimary,
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          Text(
                            '1RM ${_formatWeight(pr.bestEstimated1Rm)} kg',
                            style: GymTheme.tabular(
                              TextStyle(
                                color: c.accent,
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              );
            }),
          ],
        ],
      ),
    );
  }

  List<Widget> _buildWorkoutDetails(
      GymColors c, List<ExerciseLog> exercisesData) {
    if (exercisesData.isEmpty) {
      return [
        Padding(
          padding: const EdgeInsets.all(8.0),
          child: Text(
            'Nenhum detalhe salvo.',
            style: TextStyle(color: c.textSecondary, fontSize: 13),
          ),
        ),
      ];
    }

    return exercisesData.map((ex) {
      final completedSets = ex.sets.where((s) => s.isCompleted).toList();
      if (completedSets.isEmpty) return const SizedBox.shrink();

      return Padding(
        padding: const EdgeInsets.only(bottom: 14.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              ex.name,
              style: TextStyle(
                color: c.accent,
                fontWeight: FontWeight.w700,
                fontSize: 14,
              ),
            ),
            const SizedBox(height: 8),
            ...completedSets.asMap().entries.map((entry) {
              final setIndex = entry.key;
              final setData = entry.value;

              final String weight = _formatWeight(setData.weight);
              final String reps = setData.reps.toString();

              return Padding(
                padding: const EdgeInsets.only(left: 10, bottom: 6),
                child: Row(
                  children: [
                    Text(
                      'Série ${setIndex + 1}',
                      style: GymTheme.tabular(
                        TextStyle(
                          color: c.textSecondary,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 3),
                      decoration: BoxDecoration(
                        color: c.surfaceElevated,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        '$weight kg',
                        style: GymTheme.tabular(
                          TextStyle(
                            color: c.textPrimary,
                            fontWeight: FontWeight.w700,
                            fontSize: 13,
                          ),
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: Text(
                        '×',
                        style: TextStyle(color: c.textSecondary, fontSize: 13),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 10, vertical: 3),
                      decoration: BoxDecoration(
                        color: c.surfaceElevated,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        '$reps reps',
                        style: GymTheme.tabular(
                          TextStyle(
                            color: c.textPrimary,
                            fontWeight: FontWeight.w700,
                            fontSize: 13,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              );
            }),
          ],
        ),
      );
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.gym;
    final double bottomInset = MediaQuery.of(context).padding.bottom;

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
              onRefresh: _syncAndLoadHistory,
              child: CustomScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                slivers: [
                  SliverToBoxAdapter(
                    child: Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 820),
                        child: Padding(
                          padding: EdgeInsets.fromLTRB(
                            horizontalPad,
                            20,
                            horizontalPad,
                            16,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    'Seu progresso',
                                    style: TextStyle(
                                      color: c.textPrimary,
                                      fontSize: 28,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: -0.7,
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: 'Calculadora de anilhas e RPE/RIR',
                                    onPressed: () {
                                      HapticFeedback.selectionClick();
                                      TrainingToolsSheet.show(context);
                                    },
                                    icon: Container(
                                      padding: const EdgeInsets.all(8),
                                      decoration: BoxDecoration(
                                        color: c.surfacePrimary,
                                        borderRadius: BorderRadius.circular(12),
                                        border:
                                            Border.all(color: c.borderSubtle),
                                      ),
                                      child: Icon(
                                        Icons.calculate_rounded,
                                        color: c.accent,
                                        size: 20,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 16),

                              // --- STREAK SEMANAL, FREQUÊNCIA E PRS ---
                              _buildSummaryStrip(c),
                              const SizedBox(height: 16),

                              // --- GRÁFICO DE VOLUME SEMANAL ---
                              GymSurfaceCard(
                                borderRadius: 24,
                                padding: const EdgeInsets.all(20),
                                child: SizedBox(
                                  height: 200,
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        mainAxisAlignment:
                                            MainAxisAlignment.spaceBetween,
                                        children: [
                                          Row(
                                            children: [
                                              Icon(LucideIcons.trendingUp,
                                                  color: c.accent, size: 18),
                                              const SizedBox(width: 8),
                                              Text(
                                                'Volume dos últimos 7 dias',
                                                style: TextStyle(
                                                  color: c.textSecondary,
                                                  fontWeight: FontWeight.w700,
                                                  fontSize: 13,
                                                ),
                                              ),
                                            ],
                                          ),
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 10, vertical: 4),
                                            decoration: BoxDecoration(
                                              color: c.accentSoft,
                                              borderRadius:
                                                  BorderRadius.circular(8),
                                            ),
                                            child: Text(
                                              _formatVolume(_weeklyTotalVolume),
                                              style: GymTheme.tabular(
                                                TextStyle(
                                                  color: c.accent,
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.w800,
                                                ),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 20),
                                      Expanded(
                                        child: LineChart(
                                          LineChartData(
                                            gridData: FlGridData(
                                              show: true,
                                              drawVerticalLine: false,
                                              getDrawingHorizontalLine:
                                                  (value) => FlLine(
                                                color: c.borderSubtle,
                                                strokeWidth: 1,
                                              ),
                                            ),
                                            lineTouchData: LineTouchData(
                                              touchTooltipData:
                                                  LineTouchTooltipData(
                                                getTooltipItems: (spots) {
                                                  return spots.map((spot) {
                                                    return LineTooltipItem(
                                                      '${spot.y.round()} kg',
                                                      GymTheme.tabular(
                                                        TextStyle(
                                                          color: c.onAccent,
                                                          fontWeight:
                                                              FontWeight.w800,
                                                          fontSize: 12,
                                                        ),
                                                      ),
                                                    );
                                                  }).toList();
                                                },
                                              ),
                                            ),
                                            titlesData: FlTitlesData(
                                              show: true,
                                              rightTitles: const AxisTitles(
                                                sideTitles: SideTitles(
                                                    showTitles: false),
                                              ),
                                              topTitles: const AxisTitles(
                                                sideTitles: SideTitles(
                                                    showTitles: false),
                                              ),
                                              leftTitles: const AxisTitles(
                                                sideTitles: SideTitles(
                                                    showTitles: false),
                                              ),
                                              bottomTitles: AxisTitles(
                                                sideTitles: SideTitles(
                                                  showTitles: true,
                                                  interval: 1,
                                                  reservedSize: 28,
                                                  getTitlesWidget:
                                                      (value, meta) {
                                                    if (value !=
                                                        value.roundToDouble()) {
                                                      return const SizedBox
                                                          .shrink();
                                                    }
                                                    final int idx =
                                                        value.toInt();
                                                    if (idx < 0 || idx > 6) {
                                                      return const SizedBox
                                                          .shrink();
                                                    }
                                                    final date = DateTime.now()
                                                        .subtract(Duration(
                                                            days: 6 - idx));
                                                    const days = [
                                                      'Dom',
                                                      'Seg',
                                                      'Ter',
                                                      'Qua',
                                                      'Qui',
                                                      'Sex',
                                                      'Sáb'
                                                    ];
                                                    final bool isToday =
                                                        idx == 6;

                                                    return SideTitleWidget(
                                                      axisSide: meta.axisSide,
                                                      space: 8,
                                                      child: Text(
                                                        days[date.weekday % 7],
                                                        style: TextStyle(
                                                          color: isToday
                                                              ? c.textPrimary
                                                              : c.textSecondary,
                                                          fontSize: 12,
                                                          fontWeight: isToday
                                                              ? FontWeight.w800
                                                              : FontWeight.w600,
                                                        ),
                                                      ),
                                                    );
                                                  },
                                                ),
                                              ),
                                            ),
                                            borderData:
                                                FlBorderData(show: false),
                                            minX: 0,
                                            maxX: 6,
                                            minY: 0,
                                            maxY: _maxVolume,
                                            lineBarsData: [
                                              LineChartBarData(
                                                spots: _chartData,
                                                isCurved: true,
                                                preventCurveOverShooting: true,
                                                color: c.accent,
                                                barWidth: 3.5,
                                                isStrokeCapRound: true,
                                                dotData: FlDotData(
                                                  show: _weeklyTotalVolume > 0,
                                                  getDotPainter: (spot, percent,
                                                      barData, index) {
                                                    return FlDotCirclePainter(
                                                      radius:
                                                          spot.y > 0 ? 4 : 0,
                                                      color: c.accent,
                                                      strokeWidth: 2,
                                                      strokeColor:
                                                          c.surfacePrimary,
                                                    );
                                                  },
                                                ),
                                                belowBarData: BarAreaData(
                                                  show: true,
                                                  color: c.accent
                                                      .withOpacity(0.14),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),

                              if (_muscleVolume7d.isNotEmpty) ...[
                                const SizedBox(height: 16),
                                _buildMuscleGroupCard(c),
                              ],

                              if (_prs.isNotEmpty) ...[
                                const SizedBox(height: 16),
                                _buildPrAndProgressionCard(c),
                              ],

                              const SizedBox(height: 24),
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    'Histórico',
                                    style: TextStyle(
                                      color: c.textSecondary,
                                      fontSize: 13,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  if (_history.isNotEmpty)
                                    Text(
                                      'Arraste para a esquerda para apagar',
                                      style: TextStyle(
                                        color: c.textSecondary,
                                        fontSize: 12,
                                      ),
                                    ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),

                  // --- LISTA DE HISTÓRICO OU ESTADO VAZIO ---
                  if (_history.isEmpty)
                    SliverFillRemaining(
                      hasScrollBody: false,
                      child: Center(
                        child: Padding(
                          padding:
                              EdgeInsets.fromLTRB(32, 32, 32, bottomInset + 32),
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Container(
                                width: 64,
                                height: 64,
                                decoration: BoxDecoration(
                                  color: c.surfacePrimary,
                                  shape: BoxShape.circle,
                                  border: Border.all(color: c.borderSubtle),
                                ),
                                child: Icon(
                                  LucideIcons.trendingUp,
                                  size: 28,
                                  color: c.textSecondary,
                                ),
                              ),
                              const SizedBox(height: 16),
                              Text(
                                'Nenhum treino registrado ainda',
                                style: TextStyle(
                                  color: c.textPrimary,
                                  fontSize: 17,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                'Conclua seu primeiro treino para acompanhar a evolução de volume e cargas aqui.',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: c.textSecondary,
                                  fontSize: 14,
                                  height: 1.4,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    )
                  else
                    SliverPadding(
                      padding: EdgeInsets.fromLTRB(
                        horizontalPad,
                        0,
                        horizontalPad,
                        bottomInset + 24,
                      ),
                      sliver: SliverList(
                        delegate: SliverChildBuilderDelegate(
                          (context, index) {
                            final workout = _history[index];
                            final String wName = workout.name;
                            final String wDate = _formatDate(workout.localDate);
                            final int calories = workout.calories;
                            final int exercisesCount = workout.exercises.length;

                            return Center(
                              child: ConstrainedBox(
                                constraints:
                                    const BoxConstraints(maxWidth: 820),
                                child: Dismissible(
                                  key: ValueKey(workout.id),
                                  direction: DismissDirection.endToStart,
                                  confirmDismiss: (direction) async {
                                    return await _confirmDeleteWorkoutDialog(
                                        wName, wDate);
                                  },
                                  background: Container(
                                    margin: const EdgeInsets.only(bottom: 14),
                                    alignment: Alignment.centerRight,
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 24),
                                    decoration: BoxDecoration(
                                      color: c.signalDestructive,
                                      borderRadius: BorderRadius.circular(20),
                                    ),
                                    child: const Icon(LucideIcons.trash2,
                                        color: Colors.white),
                                  ),
                                  onDismissed: (direction) =>
                                      _deleteWorkout(index),
                                  child: GymSurfaceCard(
                                    margin: const EdgeInsets.only(bottom: 14),
                                    padding: EdgeInsets.zero,
                                    borderRadius: 20,
                                    child: Theme(
                                      data: Theme.of(context).copyWith(
                                          dividerColor: Colors.transparent),
                                      child: ExpansionTile(
                                        iconColor: c.accent,
                                        collapsedIconColor: c.textSecondary,
                                        tilePadding: const EdgeInsets.symmetric(
                                            horizontal: 16, vertical: 8),
                                        childrenPadding:
                                            const EdgeInsets.fromLTRB(
                                                20, 0, 20, 20),
                                        title: Row(
                                          children: [
                                            Container(
                                              width: 44,
                                              height: 44,
                                              decoration: BoxDecoration(
                                                color: c.accentSoft,
                                                borderRadius:
                                                    BorderRadius.circular(12),
                                              ),
                                              child: Icon(LucideIcons.dumbbell,
                                                  color: c.accent, size: 22),
                                            ),
                                            const SizedBox(width: 14),
                                            Expanded(
                                              child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  Text(
                                                    wName,
                                                    style: TextStyle(
                                                      color: c.textPrimary,
                                                      fontSize: 16,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                    ),
                                                  ),
                                                  const SizedBox(height: 4),
                                                  Wrap(
                                                    crossAxisAlignment:
                                                        WrapCrossAlignment
                                                            .center,
                                                    spacing: 8,
                                                    children: [
                                                      Text(
                                                        '$exercisesCount ${exercisesCount == 1 ? "exercício" : "exercícios"}',
                                                        style: TextStyle(
                                                          color:
                                                              c.textSecondary,
                                                          fontSize: 13,
                                                        ),
                                                      ),
                                                      if (calories > 0)
                                                        Row(
                                                          mainAxisSize:
                                                              MainAxisSize.min,
                                                          children: [
                                                            Icon(
                                                              LucideIcons.flame,
                                                              size: 13,
                                                              color: c
                                                                  .signalEnergy,
                                                            ),
                                                            const SizedBox(
                                                                width: 3),
                                                            Text(
                                                              '$calories kcal',
                                                              style: GymTheme
                                                                  .tabular(
                                                                TextStyle(
                                                                  color: c
                                                                      .signalEnergy,
                                                                  fontSize: 13,
                                                                  fontWeight:
                                                                      FontWeight
                                                                          .w700,
                                                                ),
                                                              ),
                                                            ),
                                                          ],
                                                        ),
                                                    ],
                                                  ),
                                                ],
                                              ),
                                            ),
                                            const SizedBox(width: 8),
                                            Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.end,
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Text(
                                                  wDate,
                                                  style: GymTheme.tabular(
                                                    TextStyle(
                                                      color: c.textSecondary,
                                                      fontSize: 13,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                    ),
                                                  ),
                                                ),
                                                if (!workout.isSynced)
                                                  Padding(
                                                    padding:
                                                        const EdgeInsets.only(
                                                            top: 3),
                                                    child: Tooltip(
                                                      message:
                                                          'Aguardando sincronização com a nuvem',
                                                      child: Icon(
                                                        Icons.cloud_off_rounded,
                                                        size: 14,
                                                        color: c.textSecondary,
                                                      ),
                                                    ),
                                                  ),
                                              ],
                                            ),
                                          ],
                                        ),
                                        children: _buildWorkoutDetails(
                                            c, workout.exercises),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            );
                          },
                          childCount: _history.length,
                        ),
                      ),
                    ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}
