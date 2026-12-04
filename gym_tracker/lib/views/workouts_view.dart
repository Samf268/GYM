import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:image_picker/image_picker.dart';
import '../services/ai_service.dart';
import '../theme/gym_theme.dart';
import 'active_workout_view.dart';
import 'exercise_catalog_view.dart';

typedef ExerciseMap = Map<String, dynamic>;

class WorkoutsView extends StatefulWidget {
  const WorkoutsView({super.key});

  @override
  State<WorkoutsView> createState() => _WorkoutsViewState();
}

class _WorkoutsViewState extends State<WorkoutsView> {
  final List<String> _days = ['Seg', 'Ter', 'Qua', 'Qui', 'Sex', 'Sáb', 'Dom'];
  late String _selectedDay;

  Map<String, List<ExerciseMap>> _workouts = {};

  @override
  void initState() {
    super.initState();
    _selectedDay = _days[DateTime.now().weekday - 1];
    _loadWorkouts();
  }

  String _generateExerciseId() {
    return '${DateTime.now().microsecondsSinceEpoch}_${UniqueKey().hashCode}';
  }

  ExerciseMap _normalizeExercise(Map raw) {
    final map = ExerciseMap.from(raw);
    if (map['id'] == null || map['id'].toString().trim().isEmpty) {
      map['id'] = _generateExerciseId();
    }
    map['name'] = map['name']?.toString() ?? '';
    map['sets'] = map['sets']?.toString() ?? '4';
    map['reps'] = map['reps']?.toString() ?? '10-12';
    map['rest'] = map['rest']?.toString() ?? '60';
    map['load'] = map['load']?.toString() ?? '0';
    return map;
  }

  Future<void> _loadWorkouts() async {
    final prefs = await SharedPreferences.getInstance();
    final user = FirebaseAuth.instance.currentUser;
    final uid = user?.uid ?? 'default';

    final String? savedData = prefs.getString('gym_workouts_$uid');

    if (savedData != null) {
      try {
        final Map<String, dynamic> decodedData = jsonDecode(savedData);
        final Map<String, List<ExerciseMap>> parsed = {};

        for (final entry in decodedData.entries) {
          if (entry.value is List) {
            parsed[entry.key] = <ExerciseMap>[for (final item in (entry.value as List)) if (item is Map) _normalizeExercise(item)];
          }
        }
        for (final day in _days) {
          parsed[day] ??= [];
        }

        if (mounted) {
          setState(() => _workouts = parsed);
        }
        return;
      } catch (e) {
        debugPrint('Erro ao carregar treinos: $e');
      }
    }

    if (mounted) {
      setState(() {
        for (final day in _days) {
          _workouts[day] = [];
        }
      });
    }
  }

  Future<void> _saveWorkouts() async {
    final prefs = await SharedPreferences.getInstance();
    final user = FirebaseAuth.instance.currentUser;
    final uid = user?.uid ?? 'default';
    await prefs.setString('gym_workouts_$uid', jsonEncode(_workouts));
  }

  void _removeExerciseWithUndo(String id) {
    final list = _workouts[_selectedDay];
    if (list == null) return;
    final int index = list.indexWhere((ex) => ex['id'] == id);
    if (index == -1) return;

    HapticFeedback.lightImpact();
    final ExerciseMap removed = ExerciseMap.from(list[index]);
    final String dayKey = _selectedDay;

    setState(() {
      list.removeAt(index);
    });
    _saveWorkouts();

    final String label = (removed['name']?.toString().trim().isNotEmpty ?? false)
        ? removed['name'].toString()
        : 'Exercício';

    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('"$label" removido de $dayKey.'),
        duration: const Duration(seconds: 4),
        action: SnackBarAction(
          label: 'Desfazer',
          onPressed: () {
            if (!mounted) return;
            setState(() {
              _workouts[dayKey] ??= [];
              final safeIdx = index.clamp(0, _workouts[dayKey]!.length);
              _workouts[dayKey]!.insert(safeIdx, removed);
            });
            _saveWorkouts();
          },
        ),
      ),
    );
  }

  void _updateExercise(String id, String field, String value) {
    final list = _workouts[_selectedDay];
    if (list == null) return;
    final int index = list.indexWhere((ex) => ex['id'] == id);
    if (index != -1) {
      list[index][field] = value;
      _saveWorkouts();
    }
  }

  Future<void> _importFromImage(BuildContext context) async {
    final ImagePicker picker = ImagePicker();
    final XFile? image = await picker.pickImage(
      source: ImageSource.gallery,
      imageQuality: 80,
    );

    if (image == null || !context.mounted) return;

    final c = context.gym;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
          decoration: BoxDecoration(
            color: c.surfacePrimary,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: c.borderSubtle),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircularProgressIndicator(color: c.accent),
              const SizedBox(height: 16),
              Text(
                'Lendo ficha...',
                style: TextStyle(
                  color: c.textPrimary,
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  decoration: TextDecoration.none,
                ),
              ),
            ],
          ),
        ),
      ),
    );

    try {
      final bytes = await image.readAsBytes();
      final base64Image = base64Encode(bytes);

      final jsonResponse = await AiWorkoutService.analyzeWorkoutImage(base64Image);
      final data = jsonDecode(jsonResponse);
      final List<dynamic> exercisesList = data['exercises'] ?? [];

      final List<ExerciseMap> newExercises = exercisesList.map((ex) {
        return _normalizeExercise({
          'id': _generateExerciseId(),
          'name': ex['name']?.toString() ?? 'Exercício',
          'sets': ex['sets']?.toString() ?? '4',
          'reps': ex['reps']?.toString() ?? '10-12',
          'rest': '60',
          'load': ex['load']?.toString() ?? '0',
        });
      }).toList();

      if (!context.mounted) return;
      Navigator.pop(context);

      setState(() {
        _workouts[_selectedDay] ??= [];
        _workouts[_selectedDay]!.addAll(newExercises);
      });
      _saveWorkouts();

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('${newExercises.length} exercícios importados para $_selectedDay.'),
          backgroundColor: context.gym.accent,
        ),
      );
    } catch (e) {
      if (!context.mounted) return;
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Não foi possível ler a imagem: ${e.toString().replaceAll('Exception: ', '')}',
          ),
          backgroundColor: context.gym.signalDestructive,
        ),
      );
    }
  }

  void _showAddOptions(BuildContext context) {
    HapticFeedback.selectionClick();
    final c = context.gym;

    showModalBottomSheet(
      context: context,
      backgroundColor: c.surfacePrimary,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetContext) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 38,
                    height: 4,
                    decoration: BoxDecoration(
                      color: c.textSecondary.withOpacity(0.35),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Text(
                    'Adicionar em $_selectedDay',
                    style: TextStyle(
                      color: c.textPrimary,
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                _buildOptionTile(
                  c,
                  icon: LucideIcons.pencil,
                  iconColor: c.textPrimary,
                  title: 'Escolher do catálogo',
                  subtitle: 'Navegar por grupo muscular com demonstração',
                  onTap: () async {
                    Navigator.pop(sheetContext);

                    final dynamic selectedList = await Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => ExerciseCatalogView(initialDay: _selectedDay),
                      ),
                    );

                    if (selectedList is List && selectedList.isNotEmpty) {
                      setState(() {
                        _workouts[_selectedDay] ??= [];
                        for (final item in selectedList) {
                          if (item is Map) {
                            _workouts[_selectedDay]!.add(_normalizeExercise(item));
                          }
                        }
                      });
                      _saveWorkouts();
                    }
                  },
                ),
                _buildOptionTile(
                  c,
                  icon: LucideIcons.camera,
                  iconColor: Colors.blueAccent,
                  title: 'Ler ficha por foto ou print',
                  subtitle: 'Extrair exercícios automaticamente da imagem',
                  onTap: () {
                    Navigator.pop(sheetContext);
                    _importFromImage(context);
                  },
                ),
                _buildOptionTile(
                  c,
                  icon: LucideIcons.sparkles,
                  iconColor: c.accent,
                  title: 'Gerar dia com IA',
                  subtitle: 'Montar treino para o músculo desejado',
                  onTap: () {
                    Navigator.pop(sheetContext);
                    _showAiWorkoutDialog(context);
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildOptionTile(
    GymColors c, {
    required IconData icon,
    required Color iconColor,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      leading: Container(
        width: 44,
        height: 44,
        decoration: BoxDecoration(
          color: c.surfaceElevated,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Icon(icon, color: iconColor, size: 20),
      ),
      title: Text(
        title,
        style: TextStyle(
          color: c.textPrimary,
          fontSize: 15,
          fontWeight: FontWeight.w700,
        ),
      ),
      subtitle: Text(
        subtitle,
        style: TextStyle(color: c.textSecondary, fontSize: 13),
      ),
      onTap: onTap,
    );
  }

  Future<void> _showAiWorkoutDialog(BuildContext context) async {
    final c = context.gym;
    final TextEditingController muscleController = TextEditingController();
    bool isLoading = false;

    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) {
        return StatefulBuilder(
          builder: (context, setStateDialog) {
            return AlertDialog(
              backgroundColor: c.surfacePrimary,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(24),
                side: BorderSide(color: c.borderSubtle),
              ),
              title: Row(
                children: [
                  Icon(LucideIcons.bot, color: c.accent, size: 22),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Gerar treino para $_selectedDay',
                      style: TextStyle(
                        color: c.textPrimary,
                        fontWeight: FontWeight.w800,
                        fontSize: 18,
                      ),
                    ),
                  ),
                ],
              ),
              content: isLoading
                  ? SizedBox(
                      height: 96,
                      child: Center(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            CircularProgressIndicator(color: c.accent),
                            const SizedBox(height: 14),
                            Text(
                              'Montando treino ideal...',
                              style: TextStyle(color: c.textSecondary, fontSize: 13),
                            ),
                          ],
                        ),
                      ),
                    )
                  : TextField(
                      controller: muscleController,
                      autofocus: true,
                      style: TextStyle(
                        color: c.textPrimary,
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                      decoration: InputDecoration(
                        hintText: 'Ex.: Costas e bíceps',
                        hintStyle: TextStyle(color: c.textSecondary),
                        filled: true,
                        fillColor: c.bgCanvas,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 14,
                        ),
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
                    ),
              actions: isLoading
                  ? []
                  : [
                      TextButton(
                        onPressed: () => Navigator.pop(dialogContext),
                        child: Text(
                          'Cancelar',
                          style: TextStyle(
                            color: c.textSecondary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      ElevatedButton(
                        onPressed: () async {
                          if (muscleController.text.trim().isEmpty) return;
                          setStateDialog(() => isLoading = true);

                          try {
                            final jsonResponse = await AiWorkoutService.generateWorkout(
                              muscleController.text.trim(),
                            );
                            final data = jsonDecode(jsonResponse);
                            final List<dynamic> exercisesList = data['exercises'] ?? [];

                            final List<ExerciseMap> newExercises = exercisesList.map((ex) {
                              return _normalizeExercise({
                                'id': _generateExerciseId(),
                                'name': ex['name']?.toString() ?? 'Exercício',
                                'sets': ex['sets']?.toString() ?? '4',
                                'reps': ex['reps']?.toString() ?? '10-12',
                                'rest': '60',
                                'load': ex['load']?.toString() ?? '0',
                              });
                            }).toList();

                            if (!dialogContext.mounted) return;
                            Navigator.pop(dialogContext);

                            setState(() {
                              _workouts[_selectedDay] ??= [];
                              _workouts[_selectedDay]!.addAll(newExercises);
                            });
                            _saveWorkouts();
                          } catch (e) {
                            setStateDialog(() => isLoading = false);
                            if (context.mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(
                                  content: Text(
                                    e.toString().replaceAll('Exception: ', ''),
                                  ),
                                  backgroundColor: c.signalDestructive,
                                ),
                              );
                            }
                          }
                        },
                        style: ElevatedButton.styleFrom(
                          backgroundColor: c.accent,
                          foregroundColor: c.onAccent,
                          elevation: 0,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        child: const Text(
                          'Gerar',
                          style: TextStyle(fontWeight: FontWeight.w800),
                        ),
                      ),
                    ],
            );
          },
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.gym;
    final currentExercises = _workouts[_selectedDay] ?? [];

    return Scaffold(
      backgroundColor: c.bgCanvas,
      body: SafeArea(
        bottom: false,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final bool isWide = constraints.maxWidth >= 720;
            final double horizontalPad = isWide ? 32 : 20;

            return Column(
              children: [
                // --- CABEÇALHO + SELETOR DE DIAS ---
                Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 820),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: EdgeInsets.fromLTRB(
                            horizontalPad,
                            20,
                            horizontalPad,
                            16,
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Seus treinos',
                                    style: TextStyle(
                                      color: c.textPrimary,
                                      fontSize: 28,
                                      fontWeight: FontWeight.w800,
                                      letterSpacing: -0.7,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    currentExercises.isEmpty
                                        ? '$_selectedDay • Sem exercícios planejados'
                                        : '$_selectedDay • ${currentExercises.length} ${currentExercises.length == 1 ? "exercício" : "exercícios"}',
                                    style: TextStyle(
                                      color: c.textSecondary,
                                      fontSize: 14,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ],
                              ),
                              Semantics(
                                button: true,
                                label: 'Adicionar exercício em $_selectedDay',
                                child: SizedBox(
                                  width: 44,
                                  height: 44,
                                  child: IconButton(
                                    tooltip: 'Adicionar exercício',
                                    onPressed: () => _showAddOptions(context),
                                    style: IconButton.styleFrom(
                                      backgroundColor: c.accentSoft,
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(14),
                                        side: BorderSide(
                                          color: c.accent.withOpacity(0.35),
                                        ),
                                      ),
                                    ),
                                    icon: Icon(LucideIcons.plus, color: c.accent, size: 22),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),

                        // Abas dos dias da semana
                        SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          padding: EdgeInsets.symmetric(horizontal: horizontalPad),
                          child: Row(
                            children: _days.map((day) {
                              final bool isSelected = _selectedDay == day;
                              final bool hasExercises =
                                  (_workouts[day]?.isNotEmpty ?? false);

                              return Padding(
                                padding: const EdgeInsets.only(right: 8),
                                child: Semantics(
                                  button: true,
                                  selected: isSelected,
                                  label: 'Treino de $day',
                                  child: InkWell(
                                    borderRadius: BorderRadius.circular(14),
                                    onTap: () {
                                      HapticFeedback.selectionClick();
                                      setState(() => _selectedDay = day);
                                    },
                                    child: AnimatedContainer(
                                      duration: const Duration(milliseconds: 160),
                                      height: 44,
                                      padding: const EdgeInsets.symmetric(horizontal: 18),
                                      alignment: Alignment.center,
                                      decoration: BoxDecoration(
                                        color: isSelected
                                            ? c.accent
                                            : c.surfacePrimary,
                                        borderRadius: BorderRadius.circular(14),
                                        border: Border.all(
                                          color: isSelected
                                              ? c.accent
                                              : c.borderSubtle,
                                        ),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Text(
                                            day,
                                            style: TextStyle(
                                              color: isSelected
                                                  ? c.onAccent
                                                  : c.textPrimary,
                                              fontWeight: isSelected
                                                  ? FontWeight.w800
                                                  : FontWeight.w600,
                                              fontSize: 14,
                                            ),
                                          ),
                                          if (hasExercises && !isSelected) ...[
                                            const SizedBox(width: 6),
                                            Container(
                                              width: 6,
                                              height: 6,
                                              decoration: BoxDecoration(
                                                color: c.accent,
                                                shape: BoxShape.circle,
                                              ),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            }).toList(),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

                const SizedBox(height: 18),

                // --- CONTEÚDO PRINCIPAL ---
                Expanded(
                  child: currentExercises.isEmpty
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 32),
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
                                    LucideIcons.dumbbell,
                                    size: 28,
                                    color: c.textSecondary,
                                  ),
                                ),
                                const SizedBox(height: 16),
                                Text(
                                  'Dia de descanso?',
                                  style: TextStyle(
                                    color: c.textPrimary,
                                    fontSize: 18,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  'Nenhum exercício planejado para $_selectedDay.',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    color: c.textSecondary,
                                    fontSize: 14,
                                  ),
                                ),
                                const SizedBox(height: 20),
                                SizedBox(
                                  height: 48,
                                  child: ElevatedButton.icon(
                                    onPressed: () => _showAddOptions(context),
                                    icon: Icon(LucideIcons.plus,
                                        color: c.onAccent, size: 18),
                                    label: Text(
                                      'Adicionar exercícios',
                                      style: TextStyle(
                                        color: c.onAccent,
                                        fontSize: 15,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: c.accent,
                                      elevation: 0,
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 20),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(14),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        )
                      : Column(
                          children: [
                            Expanded(
                              child: Center(
                                child: ConstrainedBox(
                                  constraints: const BoxConstraints(maxWidth: 820),
                                  child: ListView.builder(
                                    padding: EdgeInsets.fromLTRB(
                                      horizontalPad,
                                      0,
                                      horizontalPad,
                                      20,
                                    ),
                                    itemCount: currentExercises.length,
                                    itemBuilder: (context, index) {
                                      final ex = currentExercises[index];
                                      final String exId = ex['id'].toString();

                                      return Container(
                                        key: ValueKey('card_${_selectedDay}_$exId'),
                                        margin: const EdgeInsets.only(bottom: 14),
                                        padding: const EdgeInsets.all(16),
                                        decoration: BoxDecoration(
                                          color: c.surfacePrimary,
                                          borderRadius: BorderRadius.circular(20),
                                          border: Border.all(color: c.borderSubtle),
                                        ),
                                        child: Column(
                                          children: [
                                            Row(
                                              children: [
                                                Container(
                                                  width: 32,
                                                  height: 32,
                                                  alignment: Alignment.center,
                                                  decoration: BoxDecoration(
                                                    color: c.accentSoft,
                                                    borderRadius:
                                                        BorderRadius.circular(10),
                                                  ),
                                                  child: Text(
                                                    '${index + 1}',
                                                    style: GymTheme.tabular(
                                                      TextStyle(
                                                        color: c.accent,
                                                        fontSize: 14,
                                                        fontWeight: FontWeight.w800,
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                                const SizedBox(width: 12),
                                                Expanded(
                                                  child: TextFormField(
                                                    key: ValueKey(
                                                        'name_${_selectedDay}_$exId'),
                                                    initialValue:
                                                        ex['name']?.toString() ?? '',
                                                    style: TextStyle(
                                                      color: c.textPrimary,
                                                      fontSize: 16,
                                                      fontWeight: FontWeight.w700,
                                                    ),
                                                    decoration: InputDecoration(
                                                      hintText: 'Nome do exercício',
                                                      hintStyle: TextStyle(
                                                          color: c.textSecondary),
                                                      border: InputBorder.none,
                                                      isDense: true,
                                                      contentPadding:
                                                          const EdgeInsets.symmetric(
                                                              vertical: 6),
                                                    ),
                                                    onChanged: (val) =>
                                                        _updateExercise(
                                                            exId, 'name', val),
                                                  ),
                                                ),
                                                SizedBox(
                                                  width: 44,
                                                  height: 44,
                                                  child: IconButton(
                                                    tooltip: 'Remover exercício',
                                                    onPressed: () =>
                                                        _removeExerciseWithUndo(exId),
                                                    icon: Icon(
                                                      LucideIcons.trash2,
                                                      color: c.signalDestructive,
                                                      size: 20,
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ),
                                            const SizedBox(height: 12),
                                            Row(
                                              children: [
                                                _buildEditableMetric(
                                                  c,
                                                  fieldKey:
                                                      'sets_${_selectedDay}_$exId',
                                                  label: 'Séries',
                                                  initialValue:
                                                      ex['sets'].toString(),
                                                  onChanged: (val) =>
                                                      _updateExercise(
                                                          exId, 'sets', val),
                                                ),
                                                const SizedBox(width: 8),
                                                _buildEditableMetric(
                                                  c,
                                                  fieldKey:
                                                      'reps_${_selectedDay}_$exId',
                                                  label: 'Reps',
                                                  initialValue:
                                                      ex['reps'].toString(),
                                                  onChanged: (val) =>
                                                      _updateExercise(
                                                          exId, 'reps', val),
                                                ),
                                                const SizedBox(width: 8),
                                                _buildEditableMetric(
                                                  c,
                                                  fieldKey:
                                                      'rest_${_selectedDay}_$exId',
                                                  label: 'Pausa (s)',
                                                  initialValue:
                                                      ex['rest'].toString(),
                                                  onChanged: (val) =>
                                                      _updateExercise(
                                                          exId, 'rest', val),
                                                ),
                                                const SizedBox(width: 8),
                                                _buildEditableMetric(
                                                  c,
                                                  fieldKey:
                                                      'load_${_selectedDay}_$exId',
                                                  label: 'Carga (kg)',
                                                  initialValue:
                                                      ex['load'].toString(),
                                                  onChanged: (val) =>
                                                      _updateExercise(
                                                          exId, 'load', val),
                                                ),
                                              ],
                                            ),
                                          ],
                                        ),
                                      );
                                    },
                                  ),
                                ),
                              ),
                            ),

                            // Barra de ação flutuante translúcida
                            GymGlassBar(
                              padding: EdgeInsets.fromLTRB(
                                horizontalPad,
                                12,
                                horizontalPad,
                                16,
                              ),
                              child: Center(
                                child: ConstrainedBox(
                                  constraints: const BoxConstraints(maxWidth: 820),
                                  child: SizedBox(
                                    width: double.infinity,
                                    height: 52,
                                    child: ElevatedButton.icon(
                                      onPressed: () {
                                        HapticFeedback.mediumImpact();
                                        Navigator.push(
                                          context,
                                          MaterialPageRoute(
                                            builder: (context) => ActiveWorkoutView(
                                              day: _selectedDay,
                                              exercises: currentExercises,
                                            ),
                                          ),
                                        );
                                      },
                                      icon: Icon(LucideIcons.play,
                                          color: c.onAccent, size: 20),
                                      label: Text(
                                        'Iniciar treino de $_selectedDay',
                                        style: TextStyle(
                                          color: c.onAccent,
                                          fontSize: 16,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      ),
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor: c.accent,
                                        elevation: 0,
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(14),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildEditableMetric(
    GymColors c, {
    required String fieldKey,
    required String label,
    required String initialValue,
    required ValueChanged<String> onChanged,
  }) {
    return Expanded(
      child: Column(
        children: [
          Container(
            height: 42,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: c.bgCanvas,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: c.borderSubtle),
            ),
            child: TextFormField(
              key: ValueKey(fieldKey),
              initialValue: initialValue,
              textAlign: TextAlign.center,
              keyboardType: TextInputType.text,
              style: GymTheme.tabular(
                TextStyle(
                  color: c.textPrimary,
                  fontWeight: FontWeight.w700,
                  fontSize: 15,
                ),
              ),
              decoration: const InputDecoration(
                border: InputBorder.none,
                isDense: true,
                contentPadding: EdgeInsets.symmetric(vertical: 8, horizontal: 4),
              ),
              onChanged: onChanged,
            ),
          ),
          const SizedBox(height: 5),
          Text(
            label,
            style: TextStyle(
              color: c.textSecondary,
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}