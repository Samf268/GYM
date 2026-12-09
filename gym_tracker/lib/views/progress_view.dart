import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:fl_chart/fl_chart.dart';
import '../theme/gym_theme.dart';

typedef WorkoutRecord = Map<String, dynamic>;

class ProgressView extends StatefulWidget {
  const ProgressView({super.key});

  @override
  State<ProgressView> createState() => _ProgressViewState();
}

class _ProgressViewState extends State<ProgressView> {
  bool _isLoading = true;
  List<dynamic> _history = [];
  List<FlSpot> _chartData = [];
  double _maxVolume = 100;
  double _weeklyTotalVolume = 0;

  @override
  void initState() {
    super.initState();
    _syncAndLoadHistory();
  }

  Future<void> _syncAndLoadHistory() async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      if (user == null) {
        if (mounted) setState(() => _isLoading = false);
        return;
      }

      final uid = user.uid;
      final prefs = await SharedPreferences.getInstance();

      try {
        final snapshot = await FirebaseFirestore.instance
            .collection('workout_history')
            .where('userUid', isEqualTo: uid)
            .get();

        List<dynamic> cloudHistory = snapshot.docs.map((doc) {
          var data = doc.data();
          data['docId'] = doc.id;
          return data;
        }).toList();

        cloudHistory.sort((a, b) {
          String dateA = a['dateIso'] ?? '';
          String dateB = b['dateIso'] ?? '';
          return dateB.compareTo(dateA);
        });

        await prefs.setString('workout_history_$uid', jsonEncode(cloudHistory));
        _history = cloudHistory;
      } catch (e) {
        debugPrint('Modo offline: carregando histórico local. Erro: $e');
        final String? localData = prefs.getString('workout_history_$uid');
        if (localData != null) {
          _history = jsonDecode(localData);
        }
      }

      _calculateChartData();
    } catch (e) {
      debugPrint('Erro ao carregar histórico: $e');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _calculateChartData() {
    final now = DateTime.now();
    List<FlSpot> spots = [];
    double maxVol = 0;
    double totalWeek = 0;

    for (int i = 6; i >= 0; i--) {
      DateTime targetDate = now.subtract(Duration(days: i));
      String targetDateStr =
          '${targetDate.year}-${targetDate.month.toString().padLeft(2, '0')}-${targetDate.day.toString().padLeft(2, '0')}';

      double dailyVolume = 0;

      for (var workout in _history) {
        if (workout is! Map) continue;

        String wDateIso = workout['dateIso']?.toString() ?? '';
        if (wDateIso.isEmpty) continue;

        DateTime? wDate = DateTime.tryParse(wDateIso);
        if (wDate != null) {
          String wDateStr =
              '${wDate.year}-${wDate.month.toString().padLeft(2, '0')}-${wDate.day.toString().padLeft(2, '0')}';

          if (wDateStr == targetDateStr && workout['exercises'] is List) {
            for (var ex in workout['exercises']) {
              if (ex['sets'] is List) {
                for (var set in ex['sets']) {
                  if (set['isCompleted'] == true || set['isCompleted'] == 'true') {
                    double weight =
                        double.tryParse(set['weight']?.toString() ?? '0') ?? 0;
                    double reps =
                        double.tryParse(set['reps']?.toString() ?? '0') ?? 0;
                    dailyVolume += (weight * reps);
                  }
                }
              }
            }
          }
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
              Icon(LucideIcons.circleAlert, color: c.signalDestructive, size: 24),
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
                        style: TextStyle(fontWeight: FontWeight.w800, fontSize: 14),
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
    final WorkoutRecord deletedWorkout =
        WorkoutRecord.from(_history[index] as Map);
    final String? docId = deletedWorkout['docId']?.toString();

    setState(() {
      _history.removeAt(index);
      _calculateChartData();
    });

    try {
      final user = FirebaseAuth.instance.currentUser;
      final uid = user?.uid ?? 'default';

      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('workout_history_$uid', jsonEncode(_history));

      if (docId != null && docId.isNotEmpty) {
        await FirebaseFirestore.instance
            .collection('workout_history')
            .doc(docId)
            .delete();
      }

      if (mounted) {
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
      }
    } catch (e) {
      debugPrint('Erro ao apagar treino: $e');
    }
  }

  Future<void> _restoreDeletedWorkout(
      int originalIndex, WorkoutRecord workoutToRestore) async {
    try {
      final user = FirebaseAuth.instance.currentUser;
      final uid = user?.uid ?? 'default';

      final WorkoutRecord firestoreData = WorkoutRecord.from(workoutToRestore);
      firestoreData.remove('docId');

      final docRef = await FirebaseFirestore.instance
          .collection('workout_history')
          .add(firestoreData);
      workoutToRestore['docId'] = docRef.id;

      if (!mounted) return;
      setState(() {
        final safeIndex = originalIndex.clamp(0, _history.length);
        _history.insert(safeIndex, workoutToRestore);
        _calculateChartData();
      });

      final prefs = await SharedPreferences.getInstance();
      await prefs.setString('workout_history_$uid', jsonEncode(_history));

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

  String _formatDate(String? dateIso) {
    if (dateIso == null || dateIso.isEmpty) return 'Data indisponível';
    final d = DateTime.tryParse(dateIso);
    if (d == null) return 'Data inválida';
    return '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
  }

  String _formatVolume(double volume) {
    if (volume >= 1000) {
      return '${(volume / 1000).toStringAsFixed(1)} t';
    }
    return '${volume.round()} kg';
  }

  List<Widget> _buildWorkoutDetails(GymColors c, dynamic exercisesData) {
    if (exercisesData is! List || exercisesData.isEmpty) {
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
      if (ex is! Map) return const SizedBox.shrink();

      final String exName = ex['name']?.toString() ?? 'Exercício';
      final List sets = ex['sets'] is List ? ex['sets'] as List : [];

      final completedSets = sets
          .where((s) =>
              s is Map &&
              (s['isCompleted'] == true || s['isCompleted'] == 'true'))
          .toList();

      if (completedSets.isEmpty) return const SizedBox.shrink();

      return Padding(
        padding: const EdgeInsets.only(bottom: 14.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              exName,
              style: TextStyle(
                color: c.accent,
                fontWeight: FontWeight.w700,
                fontSize: 14,
              ),
            ),
            const SizedBox(height: 8),
            ...completedSets.asMap().entries.map((entry) {
              final setIndex = entry.key;
              final setData = entry.value as Map;

              final String weight =
                  (setData['weight']?.toString() ?? '0').replaceAll('.0', '');
              final String reps = setData['reps']?.toString() ?? '0';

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
                              Text(
                                'Seu progresso',
                                style: TextStyle(
                                  color: c.textPrimary,
                                  fontSize: 28,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: -0.7,
                                ),
                              ),
                              const SizedBox(height: 16),

                              // --- GRÁFICO DE VOLUME SEMANAL ---
                              Container(
                                height: 240,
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
                                            getDrawingHorizontalLine: (value) =>
                                                FlLine(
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
                                              sideTitles:
                                                  SideTitles(showTitles: false),
                                            ),
                                            topTitles: const AxisTitles(
                                              sideTitles:
                                                  SideTitles(showTitles: false),
                                            ),
                                            leftTitles: const AxisTitles(
                                              sideTitles:
                                                  SideTitles(showTitles: false),
                                            ),
                                            bottomTitles: AxisTitles(
                                              sideTitles: SideTitles(
                                                showTitles: true,
                                                interval: 1, // Evita dias repetidos em telas largas
                                                reservedSize: 28,
                                                getTitlesWidget: (value, meta) {
                                                  if (value !=
                                                      value.roundToDouble()) {
                                                    return const SizedBox.shrink();
                                                  }
                                                  final int idx = value.toInt();
                                                  if (idx < 0 || idx > 6) {
                                                    return const SizedBox.shrink();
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
                                                  final bool isToday = idx == 6;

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
                                          borderData: FlBorderData(show: false),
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
                                                color:
                                                    c.accent.withOpacity(0.14),
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),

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
                          padding: const EdgeInsets.all(32),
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
                        28,
                      ),
                      sliver: SliverList(
                        delegate: SliverChildBuilderDelegate(
                          (context, index) {
                            final workout = _history[index];
                            final String wName =
                                workout['name']?.toString() ?? 'Treino';
                            final String wDate =
                                _formatDate(workout['dateIso']?.toString());
                            final int? calories = int.tryParse(
                                workout['calories']?.toString() ?? '');

                            int exercisesCount = 0;
                            if (workout['exercises'] is List) {
                              exercisesCount =
                                  (workout['exercises'] as List).length;
                            }

                            final itemKey = ValueKey(workout['docId'] ??
                                '${workout['dateIso']}_$index');

                            return Center(
                              child: ConstrainedBox(
                                constraints:
                                    const BoxConstraints(maxWidth: 820),
                                child: Dismissible(
                                  key: itemKey,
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
                                  child: Container(
                                    margin: const EdgeInsets.only(bottom: 14),
                                    decoration: BoxDecoration(
                                      color: c.surfacePrimary,
                                      borderRadius: BorderRadius.circular(20),
                                      border: Border.all(color: c.borderSubtle),
                                    ),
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
                                                      if (calories != null &&
                                                          calories > 0)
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
                                            Text(
                                              wDate,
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
                                        children: _buildWorkoutDetails(
                                            c, workout['exercises']),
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