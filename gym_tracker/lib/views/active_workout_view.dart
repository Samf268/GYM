import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_ringtone_player/flutter_ringtone_player.dart';
import 'package:vibration/vibration.dart';
import '../services/ai_coach_service.dart';
import '../services/ai_service.dart';
import '../services/health_service.dart';
import '../services/workout_history_service.dart';
import '../models/workout.dart';
import '../theme/gym_theme.dart';
import '../widgets/exercise_quick_history_sheet.dart';
import '../services/rest_notification_service.dart';
import '../services/live_pr_service.dart';
import '../services/exercise_notes_service.dart';
import '../widgets/training_tools_sheet.dart';
import '../data/exercise_catalog.dart';
import '../widgets/animated_gym_icon.dart';
import '../widgets/exercise_media_preview.dart';

typedef WorkoutMap = Map<String, dynamic>;



class ActiveExercise {
  String name;
  List<SetLog> sets;
  int restSeconds;
  bool showMedia;
  int swapVersion;

  ActiveExercise({
    required this.name,
    required this.sets,
    required this.restSeconds,
    this.showMedia = true,
    this.swapVersion = 0,
  });

  WorkoutMap toMap() => {
        'name': name,
        'restSeconds': restSeconds,
        'showMedia': showMedia,
        'sets': sets.map((s) => s.toMap()).toList(),
      };

  factory ActiveExercise.fromMap(WorkoutMap map) {
    final List<SetLog> parsedSets = [];
    if (map['sets'] is List) {
      for (final item in (map['sets'] as List)) {
        if (item is Map) {
          parsedSets.add(SetLog.fromMap(WorkoutMap.from(item)));
        }
      }
    }
    return ActiveExercise(
      name: map['name']?.toString() ?? 'Exercício',
      restSeconds: int.tryParse(map['restSeconds']?.toString() ?? '60') ?? 60,
      showMedia: map['showMedia'] != false,
      sets: parsedSets,
    );
  }
}

class ActiveWorkoutView extends StatefulWidget {
  final String day;
  final List<dynamic> exercises;

  const ActiveWorkoutView({
    super.key,
    required this.day,
    required this.exercises,
  });

  @override
  State<ActiveWorkoutView> createState() => _ActiveWorkoutViewState();
}

class _ActiveWorkoutViewState extends State<ActiveWorkoutView>
    with WidgetsBindingObserver {
  bool _isLoading = true;
  bool _isSaving = false;
  List<ActiveExercise> _activeExercises = [];

  late DateTime _workoutStartTime;
  late String _sessionTitle;


  Timer? _workoutTimer;
  final ValueNotifier<int> _elapsedSeconds = ValueNotifier<int>(0);
  final ValueNotifier<bool> _isWorkoutPaused = ValueNotifier<bool>(false);

  Timer? _restTimer;
  final ValueNotifier<int> _restTime = ValueNotifier<int>(0);
  final ValueNotifier<bool> _isResting = ValueNotifier<bool>(false);
  DateTime? _restTargetTime;
  String? _restingExerciseName;

  List<WorkoutSession> _cachedHistory = [];
  LivePrTracker? _livePrTracker;
  NotesMap _exerciseNotes = {};
  final Set<String> _prExercisesInSession = {};

  String get _formattedHeaderTitle {
    final raw = _sessionTitle.trim();
    if (raw.toLowerCase().startsWith('treino')) {
      return raw;
    }
    return 'Treino de $raw';
  }

  String _formatTitle(String raw) {
    final trimmed = raw.trim();
    if (trimmed.toLowerCase().startsWith('treino')) return trimmed;
    return 'Treino de $trimmed';
  }

  String get _activeSessionStorageKey {
    final uid = FirebaseAuth.instance.currentUser?.uid ?? 'default';
    return 'active_workout_session_$uid';
  }

  int get _completedSetsCount {
    int count = 0;
    for (final ex in _activeExercises) {
      count += ex.sets.where((s) => s.isCompleted).length;
    }
    return count;
  }

  int get _totalSetsCount {
    int count = 0;
    for (final ex in _activeExercises) {
      count += ex.sets.length;
    }
    return count;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _workoutStartTime = DateTime.now();
    _sessionTitle = widget.day;
    _initializeWorkout();
    _loadAnalyticsAndNotes();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _workoutTimer?.cancel();
    _restTimer?.cancel();
    unawaited(RestNotificationService.cancelRestNotification());
    _elapsedSeconds.dispose();
    _isWorkoutPaused.dispose();
    _restTime.dispose();
    _isResting.dispose();
    super.dispose();
  }

  void _startWorkoutStopwatch() {
    _workoutTimer?.cancel();
    _workoutTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!_isWorkoutPaused.value) {
        _elapsedSeconds.value++;
        if (_elapsedSeconds.value % 5 == 0) {
          _saveActiveSessionState();
        }
      }
    });
  }

  void _toggleWorkoutPause() {
    HapticFeedback.selectionClick();
    _isWorkoutPaused.value = !_isWorkoutPaused.value;
    _saveActiveSessionState();
  }

  Future<void> _initializeWorkout() async {
    final bool restored = await _restoreActiveSessionIfAny();

    if (!restored) {
      _activeExercises = [];
      for (final ex in widget.exercises) {
        if (ex is! Map) continue;
        final int setsCount = int.tryParse(ex['sets']?.toString() ?? '4') ?? 4;
        final int restSecs = int.tryParse(ex['rest']?.toString() ?? '60') ?? 60;
        final double load = double.tryParse(ex['load']?.toString() ?? '0') ?? 0;

        int reps = 10;
        final String repsStr = ex['reps']?.toString() ?? '10';
        if (repsStr.contains('-')) {
          reps = int.tryParse(repsStr.split('-')[0].trim()) ?? 10;
        } else {
          reps = int.tryParse(repsStr.trim()) ?? 10;
        }

        final List<SetLog> activeSets = List.generate(
          setsCount,
          (_) => SetLog(isCompleted: false, weight: load, reps: reps),
        );

        _activeExercises.add(ActiveExercise(
          name: ex['name']?.toString() ?? 'Exercício',
          sets: activeSets,
          restSeconds: restSecs,
          showMedia: true,
        ));
      }

      await _loadHistoryAndPreFill();
      await _saveAsPlannedWorkoutForToday();
      await _saveActiveSessionState();
    }

    _startWorkoutStopwatch();

    if (mounted) {
      setState(() => _isLoading = false);
      if (restored) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('Treino restaurado de onde você parou.'),
            backgroundColor: context.gym.signalSuccess,
            duration: const Duration(seconds: 3),
          ),
        );
      }
    }
  }

  Future<void> _saveActiveSessionState() async {
    if (_isSaving || _activeExercises.isEmpty) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      final WorkoutMap sessionData = {
        'day': _sessionTitle,
        'startTimeIso': _workoutStartTime.toIso8601String(),
        'elapsedSeconds': _elapsedSeconds.value,
        'isPaused': _isWorkoutPaused.value,
        'lastSavedIso': DateTime.now().toIso8601String(),
        'exercises': _activeExercises.map((e) => e.toMap()).toList(),
      };
      await prefs.setString(_activeSessionStorageKey, jsonEncode(sessionData));
    } catch (e) {
      debugPrint('Erro no auto-save do treino em andamento: $e');
    }
  }

  Future<bool> _restoreActiveSessionIfAny() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final String? raw = prefs.getString(_activeSessionStorageKey);
      if (raw == null || raw.isEmpty) return false;

      final WorkoutMap data = WorkoutMap.from(jsonDecode(raw) as Map);
      final List<dynamic> savedExercises = data['exercises'] as List? ?? [];
      if (savedExercises.isEmpty) return false;

      final String savedDay = data['day']?.toString().trim() ?? '';
      final String requestedDay = widget.day.trim();
      final bool isDifferentWorkout = savedDay.isNotEmpty &&
          requestedDay.isNotEmpty &&
          _formatTitle(savedDay).toLowerCase() !=
              _formatTitle(requestedDay).toLowerCase() &&
          widget.exercises.isNotEmpty;

      if (isDifferentWorkout && mounted) {
        final bool resumeSaved = await _askResumeConflictDialog(
          savedTitle: _formatTitle(savedDay),
          newTitle: _formatTitle(requestedDay),
        );
        if (!resumeSaved) {
          await _clearActiveSessionState();
          return false;
        }
      }

      _sessionTitle = savedDay.isNotEmpty ? savedDay : widget.day;
      _workoutStartTime =
          DateTime.tryParse(data['startTimeIso']?.toString() ?? '') ??
              DateTime.now();

      int savedElapsed =
          int.tryParse(data['elapsedSeconds']?.toString() ?? '0') ?? 0;
      final bool wasPaused = data['isPaused'] == true;

      if (!wasPaused && data['lastSavedIso'] != null) {
        final DateTime? lastSaved =
            DateTime.tryParse(data['lastSavedIso'].toString());
        if (lastSaved != null) {
          final int diffSecs = DateTime.now().difference(lastSaved).inSeconds;
          if (diffSecs > 0 && diffSecs < 7200) {
            savedElapsed += diffSecs;
          }
        }
      }

      final List<ActiveExercise> restoredList = [];
      for (final item in savedExercises) {
        if (item is Map) {
          restoredList.add(ActiveExercise.fromMap(WorkoutMap.from(item)));
        }
      }
      if (restoredList.isEmpty) return false;

      _elapsedSeconds.value = savedElapsed;
      _isWorkoutPaused.value = wasPaused;
      _activeExercises = restoredList;

      return true;
    } catch (e) {
      debugPrint('Erro ao restaurar sessão ativa: $e');
      return false;
    }
  }

  Future<bool> _askResumeConflictDialog({
    required String savedTitle,
    required String newTitle,
  }) async {
    final c = context.gym;
    final bool? resume = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: c.surfacePrimary,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: BorderSide(color: c.borderSubtle),
        ),
        title: Text('Treino pausado encontrado', style: GymText.title3(c)),
        content: Text(
          'Você tem "$savedTitle" em andamento. Deseja retomar de onde parou ou iniciar "$newTitle"?',
          style: GymText.subhead(c),
        ),
        actionsPadding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        actions: [
            IconButton(
              tooltip: 'Calculadora de anilhas e RPE/RIR',
              onPressed: () {
                HapticFeedback.selectionClick();
                TrainingToolsSheet.show(context);
              },
              icon: Icon(Icons.calculate_rounded, color: c.accent, size: 22),
            ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ElevatedButton(
                onPressed: () => Navigator.pop(dialogContext, true),
                style: GymButtons.filled(c),
                child: Text('Retomar $savedTitle'),
              ),
              const SizedBox(height: 10),
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                style: GymButtons.gray(c),
                child: Text('Iniciar $newTitle'),
              ),
            ],
          ),
        ],
      ),
    );
    return resume ?? true;
  }

  Future<void> _clearActiveSessionState() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove(_activeSessionStorageKey);
    } catch (_) {}
  }

  Future<void> _saveAsPlannedWorkoutForToday() async {
    if (_activeExercises.isEmpty && widget.exercises.isEmpty) return;

    try {
      final prefs = await SharedPreferences.getInstance();
      final user = FirebaseAuth.instance.currentUser;
      final uid = user?.uid ?? 'default';

      const List<String> daysOfWeek = [
        'Seg',
        'Ter',
        'Qua',
        'Qui',
        'Sex',
        'Sáb',
        'Dom'
      ];
      final String todayDayStr = daysOfWeek[DateTime.now().weekday - 1];

      WorkoutMap plans = {};
      final String? workoutsJson = prefs.getString('gym_workouts_$uid');
      if (workoutsJson != null) {
        try {
          plans = WorkoutMap.from(jsonDecode(workoutsJson) as Map);
        } catch (_) {}
      }

      final List<WorkoutMap> exercisesToSave = [];
      if (_activeExercises.isNotEmpty) {
        for (final ex in _activeExercises) {
          exercisesToSave.add({
            'id': '${DateTime.now().microsecondsSinceEpoch}_${ex.name.hashCode}',
            'name': ex.name,
            'sets': ex.sets.length.toString(),
            'reps': ex.sets.isNotEmpty ? ex.sets.first.reps.toString() : '10',
            'load': ex.sets.isNotEmpty
                ? ex.sets.first.weight.toString().replaceAll('.0', '')
                : '0',
            'rest': ex.restSeconds.toString(),
          });
        }
      } else {
        for (final item in widget.exercises) {
          if (item is Map) {
            exercisesToSave.add(WorkoutMap.from(item));
          }
        }
      }

      plans[todayDayStr] = exercisesToSave;
      await prefs.setString('gym_workouts_$uid', jsonEncode(plans));
      await prefs.setString(
        'workout_title_${uid}_$todayDayStr',
        _formattedHeaderTitle,
      );

      if (user != null) {
        FirebaseFirestore.instance
            .collection('users')
            .doc(uid)
            .set({'workouts': plans}, SetOptions(merge: true))
            .catchError((_) {});
      }
    } catch (e) {
      debugPrint('Erro ao salvar treino no plano de hoje: $e');
    }
  }

  Future<void> _showExitProtectionDialog() async {
    if (_isSaving) return;
    await _saveActiveSessionState();
    if (!mounted) return;

    final c = context.gym;

    await showDialog(
      context: context,
      barrierDismissible: true,
      builder: (dialogContext) {
        return AlertDialog(
          backgroundColor: c.surfacePrimary,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
            side: BorderSide(color: c.borderSubtle),
          ),
          title: Row(
            children: [
              Icon(LucideIcons.shieldAlert, color: c.accent, size: 22),
              const SizedBox(width: 10),
              Expanded(
                child: Text('Treino em andamento', style: GymText.title3(c)),
              ),
            ],
          ),
          content: Text(
            'Suas séries e o cronômetro estão salvos automaticamente. Como deseja prosseguir?',
            style: GymText.subhead(c),
          ),
          actionsPadding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          actions: [
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ElevatedButton.icon(
                  onPressed: () => Navigator.pop(dialogContext),
                  icon: const Icon(LucideIcons.play, size: 18),
                  label: const Text('Continuar treinando'),
                  style: GymButtons.filled(c),
                ),
                const SizedBox(height: 10),
                TextButton.icon(
                  onPressed: () async {
                    Navigator.pop(dialogContext);
                    _isWorkoutPaused.value = true;
                    _workoutTimer?.cancel();
                    _restTimer?.cancel();
                    await _saveActiveSessionState();
                    await _saveAsPlannedWorkoutForToday();
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: const Text(
                            'Treino pausado. Retome na tela inicial quando quiser.',
                          ),
                          backgroundColor: c.accent,
                          duration: const Duration(seconds: 3),
                        ),
                      );
                      Navigator.pop(context);
                    }
                  },
                  icon: Icon(LucideIcons.bookmarkCheck,
                      color: c.textPrimary, size: 18),
                  label: const Text('Pausar e retomar depois'),
                  style: GymButtons.gray(c),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  height: 44,
                  child: TextButton.icon(
                    onPressed: () async {
                      Navigator.pop(dialogContext);
                      _workoutTimer?.cancel();
                      _restTimer?.cancel();
                      await _clearActiveSessionState();
                      await _saveAsPlannedWorkoutForToday();
                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: const Text(
                              'Sessão descartada. O plano continua salvo para hoje.',
                            ),
                            backgroundColor: c.signalEnergy,
                            duration: const Duration(seconds: 2),
                          ),
                        );
                        Navigator.pop(context);
                      }
                    },
                    icon: Icon(LucideIcons.trash2,
                        color: c.signalDestructive, size: 16),
                    label: Text(
                      'Descartar progresso atual',
                      style: TextStyle(
                        color: c.signalDestructive,
                        fontWeight: FontWeight.w600,
                        fontSize: 14,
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
  }

  void _removeExerciseWithUndo(int index) {
    final removed = _activeExercises[index];
    HapticFeedback.lightImpact();
    setState(() => _activeExercises.removeAt(index));
    _saveAsPlannedWorkoutForToday();
    _saveActiveSessionState();

    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('"${removed.name}" removido do treino.'),
        duration: const Duration(seconds: 4),
        action: SnackBarAction(
          label: 'Desfazer',
          onPressed: () {
            if (!mounted) return;
            setState(() {
              _activeExercises.insert(
                index.clamp(0, _activeExercises.length),
                removed,
              );
            });
            _saveAsPlannedWorkoutForToday();
            _saveActiveSessionState();
          },
        ),
      ),
    );
  }

  Future<void> _loadHistoryAndPreFill() async {
    for (final activeEx in _activeExercises) {
      await _loadHistoryForSingleExercise(activeEx);
    }
  }

  Future<bool> _loadHistoryForSingleExercise(ActiveExercise activeEx) async {
    try {
      final pastSets =
          await WorkoutHistoryService.findLastSetsForExercise(activeEx.name);
      if (pastSets == null || pastSets.isEmpty) return false;

      for (int i = 0; i < activeEx.sets.length && i < pastSets.length; i++) {
        activeEx.sets[i].weight = pastSets[i].weight;
        activeEx.sets[i].reps = pastSets[i].reps;
      }
      return true;
    } catch (e) {
      debugPrint('Erro ao extrair histórico do exercício: $e');
      return false;
    }
  }

  String _detectBodyPart(String exerciseName) {
    final pt = exerciseName.toLowerCase();
    if (pt.contains('supino') ||
        pt.contains('voador') ||
        pt.contains('crucifixo') ||
        pt.contains('crossover') ||
        pt.contains('flexão')) {
      return 'Peito';
    }
    if (pt.contains('puxada') ||
        pt.contains('remada') ||
        pt.contains('pulldown') ||
        pt.contains('barra fixa')) {
      return 'Costas';
    }
    if (pt.contains('agachamento') ||
        pt.contains('leg press') ||
        pt.contains('extensora') ||
        pt.contains('flexora') ||
        pt.contains('stiff') ||
        pt.contains('panturrilha') ||
        pt.contains('abdutora') ||
        pt.contains('adutora') ||
        pt.contains('passada') ||
        pt.contains('pélvica')) {
      return 'Pernas';
    }
    if (pt.contains('desenvolvimento') ||
        pt.contains('lateral') ||
        pt.contains('frontal') ||
        pt.contains('face pull') ||
        pt.contains('encolhimento')) {
      return 'Ombros';
    }
    if (pt.contains('rosca') || pt.contains('scott') || pt.contains('martelo')) {
      return 'Bíceps';
    }
    if (pt.contains('tríceps') ||
        pt.contains('triceps') ||
        pt.contains('mergulho')) {
      return 'Tríceps';
    }
    if (pt.contains('abdominal') || pt.contains('prancha')) {
      return 'Abdômen';
    }
    return 'Peito';
  }

  List<String> _getInstantFallbackAlternatives(String currentName) {
    final bodyPart = _detectBodyPart(currentName);
    final list =
        ExerciseCatalog.byBodyPart[bodyPart] ?? ExerciseCatalog.byBodyPart['Peito']!;
    return list
        .where((e) => e.toLowerCase() != currentName.trim().toLowerCase())
        .take(4)
        .toList();
  }

  Future<List<String>> _fetchAiAlternatives(String exerciseName) async {
    final fallback = _getInstantFallbackAlternatives(exerciseName);

    try {
      final aiResults =
          await AiWorkoutService.suggestExerciseAlternatives(exerciseName);
      if (aiResults.isNotEmpty) {
        return aiResults;
      }
    } catch (e) {
      debugPrint('Usando alternativas locais para $exerciseName: $e');
    }

    return fallback;
  }

  Widget _buildSheetGrabber(GymColors c) {
    return Center(
      child: Container(
        width: 38,
        height: 4,
        margin: const EdgeInsets.only(bottom: 16),
        decoration: BoxDecoration(
          color: c.textSecondary.withOpacity(0.35),
          borderRadius: BorderRadius.circular(2),
        ),
      ),
    );
  }

  Widget _buildBodyPartExerciseBrowser({
    required GymColors c,
    required String? selectedBodyPart,
    required ValueChanged<String> onSelectBodyPart,
    required ValueChanged<String> onSelectExercise,
    required String actionLabel,
  }) {
    final bodyParts = ExerciseCatalog.byBodyPart.keys.toList();
    final exercises = selectedBodyPart != null
        ? (ExerciseCatalog.byBodyPart[selectedBodyPart] ?? [])
        : <String>[];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Grupo muscular', style: GymText.footnote(c)),
        const SizedBox(height: 10),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: bodyParts.map((part) {
              final bool isSelected = selectedBodyPart == part;
              return Padding(
                padding: const EdgeInsets.only(right: 8),
                child: ChoiceChip(
                  label: Text(
                    part,
                    style: TextStyle(
                      color: isSelected ? c.onAccent : c.textPrimary,
                      fontWeight:
                          isSelected ? FontWeight.w700 : FontWeight.w600,
                      fontSize: 13,
                    ),
                  ),
                  selected: isSelected,
                  showCheckmark: false,
                  selectedColor: c.accent,
                  backgroundColor: c.surfaceElevated,
                  side:
                      BorderSide(color: isSelected ? c.accent : c.borderSubtle),
                  shape: const StadiumBorder(),
                  onSelected: (_) {
                    HapticFeedback.selectionClick();
                    onSelectBodyPart(part);
                  },
                ),
              );
            }).toList(),
          ),
        ),
        const SizedBox(height: 14),
        if (selectedBodyPart != null)
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 290),
            child: ListView.separated(
              shrinkWrap: true,
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              itemCount: exercises.length,
              separatorBuilder: (_, __) => const SizedBox(height: 10),
              itemBuilder: (context, i) {
                final exName = exercises[i];
                return InkWell(
                  borderRadius: BorderRadius.circular(18),
                  onTap: () => onSelectExercise(exName),
                  child: Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: c.bgCanvas,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: c.borderSubtle),
                    ),
                    child: Row(
                      children: [
                        ExerciseMediaPreview(
                          key: ValueKey('thumb_$exName'),
                          exerciseName: exName,
                          width: 82,
                          height: 68,
                          isThumbnail: true,
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                exName,
                                style: GymText.headline(c)
                                    .copyWith(fontSize: 15),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                selectedBodyPart,
                                style: GymText.caption1(c)
                                    .copyWith(color: c.accent),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 8),
                          decoration: BoxDecoration(
                            color: c.accentSoft,
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(
                            actionLabel,
                            style: TextStyle(
                              color: c.accent,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
      ],
    );
  }

  Future<void> _showSwapExerciseModal(int index) async {
    final c = context.gym;
    final currentEx = _activeExercises[index];
    final TextEditingController customNameCtrl =
        TextEditingController(text: currentEx.name);
    String? selectedBodyPart = _detectBodyPart(currentEx.name);

    await showModalBottomSheet(
      context: context,
      backgroundColor: c.surfacePrimary,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      builder: (modalContext) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            return Padding(
              padding: EdgeInsets.only(
                left: 22,
                right: 22,
                top: 12,
                bottom: MediaQuery.of(modalContext).viewInsets.bottom + 20,
              ),
              child: SingleChildScrollView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _buildSheetGrabber(c),
                    Row(
                      children: [
                        Icon(LucideIcons.arrowLeftRight,
                            color: c.accent, size: 22),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text('Trocar exercício',
                              style: GymText.title3(c)),
                        ),
                        IconButton(
                          tooltip: 'Fechar',
                          icon: Icon(LucideIcons.x, color: c.textSecondary),
                          onPressed: () => Navigator.pop(modalContext),
                        ),
                      ],
                    ),
                    Text(
                      'Substituir "${currentEx.name}":',
                      style: GymText.subhead(c),
                    ),
                    const SizedBox(height: 14),
                    _buildBodyPartExerciseBrowser(
                      c: c,
                      selectedBodyPart: selectedBodyPart,
                      onSelectBodyPart: (part) =>
                          setModalState(() => selectedBodyPart = part),
                      onSelectExercise: (chosen) =>
                          Navigator.pop(modalContext, chosen),
                      actionLabel: 'Trocar',
                    ),
                    const SizedBox(height: 16),
                    Divider(color: c.borderSubtle),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Icon(LucideIcons.sparkles, color: c.accent, size: 16),
                        const SizedBox(width: 8),
                        Text(
                          'Sugestões equivalentes da IA',
                          style: GymText.caption1(c).copyWith(color: c.accent),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    FutureBuilder<List<String>>(
                      future: _fetchAiAlternatives(currentEx.name),
                      builder: (context, snapshot) {
                        if (snapshot.connectionState ==
                            ConnectionState.waiting) {
                          return Padding(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            child: Center(
                              child: CircularProgressIndicator(
                                  color: c.accent, strokeWidth: 2),
                            ),
                          );
                        }
                        final suggestions = snapshot.data ??
                            _getInstantFallbackAlternatives(currentEx.name);

                        return Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: suggestions.map((suggestion) {
                            return ActionChip(
                              backgroundColor: c.accentSoft,
                              side: BorderSide(color: c.accent.withOpacity(0.3)),
                              shape: const StadiumBorder(),
                              label: Text(
                                suggestion,
                                style: TextStyle(
                                  color: c.textPrimary,
                                  fontWeight: FontWeight.w600,
                                  fontSize: 13,
                                ),
                              ),
                              onPressed: () =>
                                  Navigator.pop(modalContext, suggestion),
                            );
                          }).toList(),
                        );
                      },
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      controller: customNameCtrl,
                      style: GymText.callout(c),
                      decoration: InputDecoration(
                        labelText: 'Ou digite outro exercício',
                        labelStyle: GymText.footnote(c),
                        filled: true,
                        fillColor: c.bgCanvas,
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
                        suffixIcon: IconButton(
                          tooltip: 'Confirmar troca',
                          icon: Icon(LucideIcons.check, color: c.accent),
                          onPressed: () {
                            if (customNameCtrl.text.trim().isNotEmpty) {
                              Navigator.pop(
                                modalContext,
                                customNameCtrl.text.trim(),
                              );
                            }
                          },
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    ).then((selectedNewName) async {
      if (selectedNewName != null &&
          selectedNewName is String &&
          selectedNewName.trim().isNotEmpty) {
        final cleanName = selectedNewName.trim();
        if (cleanName.toLowerCase() == currentEx.name.trim().toLowerCase()) {
          return;
        }

        setState(() {
          currentEx.name = cleanName;
          currentEx.swapVersion++;
          for (final s in currentEx.sets) {
            s.isCompleted = false;
            s.weight = 0;
          }
        });

        await _loadHistoryForSingleExercise(currentEx);
        if (mounted) {
          setState(() => currentEx.swapVersion++);
        }
        await _saveAsPlannedWorkoutForToday();
        await _saveActiveSessionState();
      }
    });
  }

  Future<void> _showAddExerciseModal() async {
    final c = context.gym;
    final TextEditingController nameCtrl = TextEditingController();
    final TextEditingController setsCtrl = TextEditingController(text: '4');
    final TextEditingController repsCtrl = TextEditingController(text: '10');
    final TextEditingController restCtrl = TextEditingController(text: '60');

    String? selectedBodyPart = _activeExercises.isNotEmpty
        ? _detectBodyPart(_activeExercises.first.name)
        : 'Peito';

    await showModalBottomSheet(
      context: context,
      backgroundColor: c.surfacePrimary,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      builder: (modalContext) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            return Padding(
              padding: EdgeInsets.only(
                left: 22,
                right: 22,
                top: 12,
                bottom: MediaQuery.of(modalContext).viewInsets.bottom + 20,
              ),
              child: SingleChildScrollView(
                keyboardDismissBehavior:
                    ScrollViewKeyboardDismissBehavior.onDrag,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _buildSheetGrabber(c),
                    Row(
                      children: [
                        Icon(LucideIcons.plusCircle, color: c.accent, size: 22),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text('Adicionar exercício',
                              style: GymText.title3(c)),
                        ),
                        IconButton(
                          tooltip: 'Fechar',
                          icon: Icon(LucideIcons.x, color: c.textSecondary),
                          onPressed: () => Navigator.pop(modalContext),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        _buildSmallParamInput(c, 'Séries', setsCtrl),
                        const SizedBox(width: 10),
                        _buildSmallParamInput(c, 'Reps', repsCtrl),
                        const SizedBox(width: 10),
                        _buildSmallParamInput(c, 'Descanso (s)', restCtrl),
                      ],
                    ),
                    const SizedBox(height: 16),
                    _buildBodyPartExerciseBrowser(
                      c: c,
                      selectedBodyPart: selectedBodyPart,
                      onSelectBodyPart: (part) =>
                          setModalState(() => selectedBodyPart = part),
                      onSelectExercise: (chosenExercise) {
                        final WorkoutMap payload = {
                          'name': chosenExercise,
                          'sets': int.tryParse(setsCtrl.text) ?? 4,
                          'reps': int.tryParse(repsCtrl.text) ?? 10,
                          'rest': int.tryParse(restCtrl.text) ?? 60,
                        };
                        Navigator.pop(modalContext, payload);
                      },
                      actionLabel: 'Adicionar',
                    ),
                    const SizedBox(height: 16),
                    Divider(color: c.borderSubtle),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: nameCtrl,
                            style: GymText.callout(c),
                            decoration: InputDecoration(
                              hintText: 'Ou digite outro exercício...',
                              hintStyle: GymText.subhead(c),
                              filled: true,
                              fillColor: c.bgCanvas,
                              contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 14, vertical: 14),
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
                                borderSide:
                                    BorderSide(color: c.accent, width: 1.5),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        ElevatedButton(
                          onPressed: () {
                            if (nameCtrl.text.trim().isEmpty) return;
                            final WorkoutMap payload = {
                              'name': nameCtrl.text.trim(),
                              'sets': int.tryParse(setsCtrl.text) ?? 4,
                              'reps': int.tryParse(repsCtrl.text) ?? 10,
                              'rest': int.tryParse(restCtrl.text) ?? 60,
                            };
                            Navigator.pop(modalContext, payload);
                          },
                          style: GymButtons.filled(c).copyWith(
                            padding: const WidgetStatePropertyAll(
                              EdgeInsets.symmetric(horizontal: 16),
                            ),
                          ),
                          child: const Icon(LucideIcons.plus, size: 20),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    ).then((result) async {
      if (result is Map) {
        final int setsCount = (result['sets'] as int?) ?? 4;
        final int repsCount = (result['reps'] as int?) ?? 10;
        final int restSecs = (result['rest'] as int?) ?? 60;

        final newEx = ActiveExercise(
          name: result['name'].toString(),
          sets: List.generate(
            setsCount,
            (_) => SetLog(isCompleted: false, weight: 0, reps: repsCount),
          ),
          restSeconds: restSecs,
          showMedia: true,
        );

        await _loadHistoryForSingleExercise(newEx);

        if (mounted) {
          setState(() => _activeExercises.add(newEx));
        }
        await _saveAsPlannedWorkoutForToday();
        await _saveActiveSessionState();
      }
    });
  }

  /// Tira foto de uma máquina/equipamento na academia, identifica com IA e adiciona ao treino
  Future<void> _identifyMachineByPhoto() async {
    HapticFeedback.selectionClick();
    final c = context.gym;

    final ImageSource? source = await showModalBottomSheet<ImageSource>(
      context: context,
      backgroundColor: c.surfacePrimary,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheetCtx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              _buildSheetGrabber(c),
              Text('Identificar máquina por foto', style: GymText.title3(c)),
              const SizedBox(height: 6),
              Text(
                'Aponte para o aparelho e a IA descobre o exercício para adicionar direto ao seu treino.',
                textAlign: TextAlign.center,
                style: GymText.footnote(c),
              ),
              const SizedBox(height: 18),
              Row(
                children: [
                  Expanded(
                    child: ElevatedButton.icon(
                      onPressed: () =>
                          Navigator.pop(sheetCtx, ImageSource.camera),
                      icon: const Icon(LucideIcons.camera, size: 18),
                      label: const Text('Câmera'),
                      style: GymButtons.filled(c),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextButton.icon(
                      onPressed: () =>
                          Navigator.pop(sheetCtx, ImageSource.gallery),
                      icon: const Icon(LucideIcons.image, size: 18),
                      label: const Text('Galeria'),
                      style: GymButtons.gray(c),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );

    if (source == null || !mounted) return;

    final picker = ImagePicker();
    final XFile? photo = await picker.pickImage(
      source: source,
      imageQuality: 75,
      maxWidth: 1280,
    );
    if (photo == null || !mounted) return;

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
              const SizedBox(height: 14),
              Text(
                'Identificando equipamento...',
                style: GymText.headline(c)
                    .copyWith(fontSize: 15, decoration: TextDecoration.none),
              ),
            ],
          ),
        ),
      ),
    );

    try {
      final bytes = await photo.readAsBytes();
      final result = await AiCoachService.identifyMachineExercise(bytes);
      if (!mounted) return;
      Navigator.pop(context); // Fecha loading

      final nameCtrl = TextEditingController(text: result.exerciseName);
      final setsCtrl = TextEditingController(text: result.sets.toString());
      final repsCtrl = TextEditingController(text: result.reps.toString());
      final restCtrl =
          TextEditingController(text: result.restSeconds.toString());

      final bool? confirm = await showModalBottomSheet<bool>(
        context: context,
        backgroundColor: c.surfacePrimary,
        isScrollControlled: true,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
        ),
        builder: (modalCtx) => Padding(
          padding: EdgeInsets.only(
            left: 22,
            right: 22,
            top: 12,
            bottom: MediaQuery.of(modalCtx).viewInsets.bottom + 24,
          ),
          child: SingleChildScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildSheetGrabber(c),
                Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(14),
                      child: Image.memory(
                        bytes,
                        width: 72,
                        height: 72,
                        fit: BoxFit.cover,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 3),
                            decoration: BoxDecoration(
                              color: c.accentSoft,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              result.muscleGroup,
                              style: GymText.caption2(c)
                                  .copyWith(color: c.accent),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(result.machineName, style: GymText.headline(c)),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Text(result.tip, style: GymText.footnote(c)),
                const SizedBox(height: 14),
                TextField(
                  controller: nameCtrl,
                  style: GymText.callout(c),
                  decoration: InputDecoration(
                    labelText: 'Nome do exercício no treino',
                    labelStyle: GymText.footnote(c),
                    filled: true,
                    fillColor: c.bgCanvas,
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
                const SizedBox(height: 12),
                Row(
                  children: [
                    _buildSmallParamInput(c, 'Séries', setsCtrl),
                    const SizedBox(width: 10),
                    _buildSmallParamInput(c, 'Reps', repsCtrl),
                    const SizedBox(width: 10),
                    _buildSmallParamInput(c, 'Descanso (s)', restCtrl),
                  ],
                ),
                const SizedBox(height: 18),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: () => Navigator.pop(modalCtx, true),
                    icon: const Icon(LucideIcons.plus, size: 18),
                    label: const Text('Adicionar ao treino'),
                    style: GymButtons.filled(c),
                  ),
                ),
              ],
            ),
          ),
        ),
      );

      if (confirm == true && nameCtrl.text.trim().isNotEmpty) {
        final newEx = ActiveExercise(
          name: nameCtrl.text.trim(),
          sets: List.generate(
            int.tryParse(setsCtrl.text) ?? 4,
            (_) => SetLog(
              isCompleted: false,
              weight: 0,
              reps: int.tryParse(repsCtrl.text) ?? 12,
            ),
          ),
          restSeconds: int.tryParse(restCtrl.text) ?? 60,
          showMedia: true,
        );

        await _loadHistoryForSingleExercise(newEx);
        if (mounted) {
          setState(() => _activeExercises.add(newEx));
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text('"${newEx.name}" adicionado ao treino.'),
              backgroundColor: c.signalSuccess,
            ),
          );
        }
        await _saveAsPlannedWorkoutForToday();
        await _saveActiveSessionState();
      }
    } catch (e) {
      if (!mounted) return;
      Navigator.pop(context);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e.toString().replaceAll('Exception: ', '')),
          backgroundColor: c.signalDestructive,
        ),
      );
    }
  }

  Widget _buildSmallParamInput(
      GymColors c, String label, TextEditingController controller) {
    return Expanded(
      child: TextField(
        controller: controller,
        keyboardType: TextInputType.number,
        textAlign: TextAlign.center,
        style: GymTheme.tabular(
          TextStyle(
              color: c.textPrimary, fontWeight: FontWeight.w700, fontSize: 15),
        ),
        decoration: InputDecoration(
          labelText: label,
          labelStyle: GymText.caption1(c),
          filled: true,
          fillColor: c.bgCanvas,
          contentPadding:
              const EdgeInsets.symmetric(vertical: 12, horizontal: 8),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide(color: c.borderSubtle),
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide(color: c.borderSubtle),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide(color: c.accent, width: 1.5),
          ),
        ),
      ),
    );
  }


  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        _isResting.value &&
        _restTargetTime != null) {
      final remaining =
          RestNotificationService.remainingSecondsFrom(_restTargetTime);
      if (remaining > 0) {
        _restTime.value = remaining;
      } else {
        _completeRestTimer(fromBackgroundResume: true);
      }
    }
  }

  Future<void> _loadAnalyticsAndNotes() async {
    try {
      final history = await WorkoutHistoryService.loadLocalHistory();
      final notes = await ExerciseNotesService.loadAllNotes();
      if (!mounted) return;
      setState(() {
        _cachedHistory = history;
        _livePrTracker = LivePrTracker.fromHistory(history);
        _exerciseNotes = notes;
      });

      final syncedNotes = await ExerciseNotesService.syncNotesFromCloud();
      if (mounted) {
        setState(() => _exerciseNotes = syncedNotes);
      }
    } catch (e) {
      debugPrint('Aviso ao carregar notas/PRs no treino ativo: $e');
    }
  }

  String _noteFor(String exerciseName) {
    return _exerciseNotes[ExerciseNotesService.normalizeKey(exerciseName)] ?? '';
  }

  bool _hasPrInSession(String exerciseName) {
    return _prExercisesInSession
        .contains(ExerciseNotesService.normalizeKey(exerciseName));
  }

  Future<void> _openExerciseQuickHistory(String exerciseName) async {
    HapticFeedback.selectionClick();
    final key = ExerciseNotesService.normalizeKey(exerciseName);
    await ExerciseQuickHistorySheet.show(
      context,
      exerciseName: exerciseName,
      history: _cachedHistory,
      initialNote: _noteFor(exerciseName),
      onSaveNote: (note) async {
        await ExerciseNotesService.saveNote(exerciseName, note);
        if (!mounted) return;
        setState(() {
          if (note.trim().isEmpty) {
            _exerciseNotes.remove(key);
          } else {
            _exerciseNotes[key] = note.trim();
          }
        });
      },
    );
  }

  void _checkLivePr(String exerciseName, SetLog setItem) {
    final hit = _livePrTracker?.checkAndRecordSet(
      exerciseName: exerciseName,
      weight: setItem.weight,
      reps: setItem.reps,
    );
    if (hit == null || !mounted) return;

    final key = ExerciseNotesService.normalizeKey(exerciseName);
    setState(() => _prExercisesInSession.add(key));
    HapticFeedback.heavyImpact();

    final c = context.gym;
    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 4),
        backgroundColor: c.signalSuccess,
        content: Row(
          children: [
            const Icon(Icons.emoji_events_rounded,
                color: Colors.white, size: 22),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    hit.headline,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                      fontSize: 13,
                    ),
                  ),
                  Text(
                    hit.detail,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _completeRestTimer({bool fromBackgroundResume = false}) {
    _restTimer?.cancel();
    _isResting.value = false;
    _restTargetTime = null;
    _restingExerciseName = null;
    unawaited(RestNotificationService.cancelRestNotification());
    _restTime.value = 0;
    _restTargetTime = null;
    _restingExerciseName = null;
    unawaited(RestNotificationService.cancelRestNotification());

    if (fromBackgroundResume) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('Descanso concluído! Hora da próxima série.'),
            backgroundColor: context.gym.signalSuccess,
            duration: const Duration(seconds: 3),
          ),
        );
      }
      return;
    }

    Vibration.hasVibrator().then((hasVibrator) {
      if (hasVibrator == true) {
        Vibration.vibrate(pattern: [0, 800, 350, 800]);
      }
    });

    FlutterRingtonePlayer().play(
      android: AndroidSounds.notification,
      ios: IosSounds.glass,
      asAlarm: true,
      volume: 1.0,
    );

    if (mounted) {
      final c = context.gym;
      showDialog(
        context: context,
        barrierDismissible: false,
        builder: (_) => AlertDialog(
          backgroundColor: c.surfacePrimary,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
            side: BorderSide(color: c.signalSuccess.withOpacity(0.5)),
          ),
          title: Center(
            child: Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                color: c.signalSuccess.withOpacity(0.16),
                shape: BoxShape.circle,
              ),
              child: Icon(LucideIcons.bellRing,
                  color: c.signalSuccess, size: 28),
            ),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Descanso concluído',
                textAlign: TextAlign.center,
                style: GymText.title2(c),
              ),
              const SizedBox(height: 6),
              Text(
                'Hora de partir para a próxima série.',
                textAlign: TextAlign.center,
                style: GymText.subhead(c),
              ),
            ],
          ),
          actionsPadding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          actions: [
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: () {
                  FlutterRingtonePlayer().stop();
                  Navigator.pop(context);
                },
                style: GymButtons.filled(c),
                child: const Text('Próxima série'),
              ),
            ),
          ],
        ),
      );
    }
  }

  void _startRestTimer(int seconds, {String? exerciseName}) {
    _restTimer?.cancel();

    final int safeSeconds = seconds > 0 ? seconds : 60;
    _isResting.value = true;
    _restTime.value = safeSeconds;
    _restingExerciseName = exerciseName;
    _restTargetTime = DateTime.now().toUtc().add(Duration(seconds: safeSeconds));

    unawaited(
      RestNotificationService.requestPermissionIfNeeded().then((_) {
        if (_isResting.value && _restTargetTime != null) {
          return RestNotificationService.scheduleRestFinished(
            endTimeUtc: _restTargetTime!,
            exerciseName: _restingExerciseName,
          );
        }
        return Future<void>.value();
      }),
    );

    _restTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      final remaining =
          RestNotificationService.remainingSecondsFrom(_restTargetTime);
      if (remaining > 0) {
        _restTime.value = remaining;
      } else {
        _completeRestTimer(fromBackgroundResume: false);
      }
    });
  }

  void _addRestSeconds(int extraSeconds) {
    HapticFeedback.selectionClick();
    if (_restTargetTime != null && _isResting.value) {
      _restTargetTime = _restTargetTime!.add(Duration(seconds: extraSeconds));
      final remaining =
          RestNotificationService.remainingSecondsFrom(_restTargetTime);
      _restTime.value = remaining;
      if (remaining > 0) {
        unawaited(
          RestNotificationService.scheduleRestFinished(
            endTimeUtc: _restTargetTime!,
            exerciseName: _restingExerciseName,
          ),
        );
      } else {
        _completeRestTimer(fromBackgroundResume: false);
      }
    }
  }

  Future<void> _showAiExerciseHelp(String exerciseName) async {
    final c = context.gym;
    showModalBottomSheet(
      context: context,
      backgroundColor: c.surfacePrimary,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(26)),
      ),
      builder: (context) {
        return FutureBuilder<String>(
          future: AiWorkoutService.explainExercise(exerciseName),
          builder: (context, snapshot) {
            final youtubeLink =
                'https://www.youtube.com/results?search_query=como+executar+${exerciseName.replaceAll(' ', '+')}';

            return SingleChildScrollView(
              padding: EdgeInsets.only(
                left: 22,
                right: 22,
                top: 12,
                bottom: MediaQuery.of(context).viewInsets.bottom + 24,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _buildSheetGrabber(c),
                  Row(
                    children: [
                      Icon(LucideIcons.sparkles, color: c.accent, size: 22),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Execução: $exerciseName',
                          style: GymText.title3(c),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Fechar',
                        icon: Icon(LucideIcons.x, color: c.textSecondary),
                        onPressed: () => Navigator.pop(context),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  ExerciseMediaPreview(exerciseName: exerciseName, height: 210),
                  const SizedBox(height: 16),
                  if (snapshot.connectionState == ConnectionState.waiting)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 24),
                      child: Center(
                          child: CircularProgressIndicator(color: c.accent)),
                    )
                  else if (snapshot.hasError)
                    Text(
                      'Não foi possível carregar as instruções agora.',
                      style: GymText.subhead(c)
                          .copyWith(color: c.signalDestructive),
                    )
                  else
                    Text(
                      snapshot.data ?? '',
                      style: GymText.callout(c).copyWith(height: 1.55),
                    ),
                  const SizedBox(height: 20),
                  Divider(color: c.borderSubtle),
                  const SizedBox(height: 12),
                  Text('Vídeo completo no YouTube',
                      style: GymText.headline(c).copyWith(fontSize: 15)),
                  const SizedBox(height: 8),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: c.bgCanvas,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: c.borderSubtle),
                    ),
                    child: SelectableText(
                      youtubeLink,
                      style: TextStyle(
                        color: c.accent,
                        fontSize: 13,
                        decoration: TextDecoration.underline,
                      ),
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _finishWorkout() async {
    if (_isSaving) return;
    HapticFeedback.mediumImpact();

    final user = FirebaseAuth.instance.currentUser;
    final uid = user?.uid ?? 'default';

    final List<ExerciseLog> completedExercises = [];

    for (final ex in _activeExercises) {
      final List<SetLog> clonedSets = ex.sets
          .map(
            (set) => SetLog(
              isCompleted: set.isCompleted,
              weight: set.weight,
              reps: set.reps,
            ),
          )
          .toList();

      if (clonedSets.any((s) => s.isCompleted)) {
        completedExercises.add(
          ExerciseLog(name: ex.name, sets: clonedSets),
        );
      }
    }

    if (completedExercises.isEmpty) {
      await _showExitProtectionDialog();
      return;
    }

    setState(() => _isSaving = true);
    _workoutTimer?.cancel();
    _restTimer?.cancel();

    try {
      await _saveAsPlannedWorkoutForToday();

      final DateTime endTimeUtc = DateTime.now().toUtc();
      int durationMinutes = _elapsedSeconds.value ~/ 60;
      if (durationMinutes < 1) durationMinutes = 1;

      int estimatedCalories = 0;
      try {
        estimatedCalories = await AiWorkoutService.estimateWorkoutCalories(
          completedExercises:
              completedExercises.map((e) => e.toMap()).toList(),
          durationMinutes: durationMinutes,
        ).timeout(const Duration(seconds: 6));
      } catch (e) {
        debugPrint('Estimativa de calorias indisponível offline: $e');
      }

      final session = WorkoutSession(
        id: WorkoutHistoryService.generateUuidV4(),
        name: _formattedHeaderTitle,
        dateUtc: endTimeUtc,
        updatedAtUtc: endTimeUtc,
        userUid: uid,
        calories: estimatedCalories,
        durationMinutes: durationMinutes,
        exercises: completedExercises,
        isSynced: false,
      );

      // Offline-first: grava local imediatamente e envia ao Firestore em background
      await WorkoutHistoryService.saveCompletedWorkout(session);

      bool syncedHealth = false;
      try {
        syncedHealth = await HealthService.saveWorkout(
          title: '$_formattedHeaderTitle - GymTracker',
          startTime: _workoutStartTime,
          endTime: endTimeUtc.toLocal(),
          caloriesBurned: estimatedCalories,
        ).timeout(const Duration(seconds: 4));
      } catch (e) {
        debugPrint('Health Connect ignorado ao concluir: $e');
      }

      await _clearActiveSessionState();

      if (mounted) {
        final String calLabel = estimatedCalories > 0
            ? ' • $estimatedCalories kcal estimadas'
            : '';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              syncedHealth
                  ? 'Treino salvo$calLabel (Health Connect sincronizado)'
                  : 'Treino salvo$calLabel',
            ),
            backgroundColor: context.gym.signalSuccess,
          ),
        );
        Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isSaving = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Não foi possível salvar: $e'),
            backgroundColor: context.gym.signalDestructive,
          ),
        );
      }
    }
  }

  String _formatTime(int seconds) {
    final int m = seconds ~/ 60;
    final int s = seconds % 60;
    return '${m.toString().padLeft(2, '0')}:${s.toString().padLeft(2, '0')}';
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

    final int doneSets = _completedSetsCount;
    final int allSets = _totalSetsCount;
    final double progress =
        allSets > 0 ? (doneSets / allSets).clamp(0.0, 1.0) : 0.0;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) {
          _showExitProtectionDialog();
        }
      },
      child: GestureDetector(
        onTap: () => FocusScope.of(context).unfocus(),
        child: Scaffold(
          backgroundColor: c.bgCanvas,
          body: SafeArea(
            bottom: false,
            child: Column(
              children: [
                // --- HEADER DE TELEMETRIA ---
                Container(
                  padding: const EdgeInsets.fromLTRB(20, 14, 20, 14),
                  decoration: BoxDecoration(
                    color: c.bgCanvas,
                    border: Border(bottom: BorderSide(color: c.borderSubtle)),
                  ),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 760),
                      child: Column(
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      _formattedHeaderTitle,
                                      style: GymText.title2(c),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      '$doneSets de $allSets séries concluídas',
                                      style: GymTheme.tabular(
                                          GymText.footnote(c)),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 12),
                              ValueListenableBuilder<bool>(
                                valueListenable: _isWorkoutPaused,
                                builder: (context, isPaused, _) {
                                  return Row(
                                    children: [
                                      Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.end,
                                        children: [
                                          ValueListenableBuilder<int>(
                                            valueListenable: _elapsedSeconds,
                                            builder: (context, elapsed, _) {
                                              return Text(
                                                _formatTime(elapsed),
                                                style: GymTheme.tabular(
                                                  TextStyle(
                                                    color: isPaused
                                                        ? c.signalEnergy
                                                        : c.textPrimary,
                                                    fontSize: 26,
                                                    fontWeight: FontWeight.w700,
                                                    height: 1.0,
                                                  ),
                                                ),
                                              );
                                            },
                                          ),
                                          const SizedBox(height: 3),
                                          Text(
                                            isPaused ? 'Pausado' : 'Tempo',
                                            style: GymText.caption2(c).copyWith(
                                              color: isPaused
                                                  ? c.signalEnergy
                                                  : c.textSecondary,
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(width: 10),
                                      Semantics(
                                        button: true,
                                        label: isPaused
                                            ? 'Retomar cronômetro'
                                            : 'Pausar cronômetro',
                                        child: InkWell(
                                          onTap: _toggleWorkoutPause,
                                          borderRadius:
                                              BorderRadius.circular(22),
                                          child: Container(
                                            width: 44,
                                            height: 44,
                                            decoration: BoxDecoration(
                                              color: c.surfacePrimary,
                                              shape: BoxShape.circle,
                                              border: Border.all(
                                                  color: c.borderSubtle),
                                            ),
                                            child: Icon(
                                              isPaused
                                                  ? LucideIcons.play
                                                  : LucideIcons.pause,
                                              color: c.textPrimary,
                                              size: 19,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  );
                                },
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(4),
                            child: TweenAnimationBuilder<double>(
                              tween: Tween<double>(begin: 0, end: progress),
                              duration: const Duration(milliseconds: 280),
                              curve: Curves.easeOutCubic,
                              builder: (context, value, _) {
                                return LinearProgressIndicator(
                                  value: value,
                                  minHeight: 5,
                                  backgroundColor: c.surfaceElevated,
                                  valueColor: AlwaysStoppedAnimation<Color>(
                                    c.signalSuccess,
                                  ),
                                );
                              },
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),

                // --- BARRA DE DESCANSO ATIVO ---
                ValueListenableBuilder<bool>(
                  valueListenable: _isResting,
                  builder: (context, isResting, _) {
                    if (!isResting) return const SizedBox.shrink();
                    return Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                          horizontal: 20, vertical: 8),
                      color: c.accentSoft,
                      child: Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 760),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Row(
                                children: [
                                  AnimatedGymIcon(
                                    icon: LucideIcons.timer,
                                    color: c.accent,
                                    size: 18,
                                    type: GymAnimationType.heartbeat,
                                  ),
                                  const SizedBox(width: 8),
                                  Text('Descanso ', style: GymText.footnote(c)),
                                  ValueListenableBuilder<int>(
                                    valueListenable: _restTime,
                                    builder: (context, restSecs, _) {
                                      return Text(
                                        _formatTime(restSecs),
                                        style: GymTheme.tabular(
                                          TextStyle(
                                            color: c.accent,
                                            fontSize: 17,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                                ],
                              ),
                              Row(
                                children: [
                                  SizedBox(
                                    height: 40,
                                    child: TextButton(
                                      onPressed: () => _addRestSeconds(15),
                                      style: TextButton.styleFrom(
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 12),
                                        shape: const StadiumBorder(),
                                      ),
                                      child: Text(
                                        '+15s',
                                        style: TextStyle(
                                          color: c.textPrimary,
                                          fontWeight: FontWeight.w600,
                                          fontSize: 14,
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                  SizedBox(
                                    height: 40,
                                    child: TextButton(
                                      onPressed: () {
                                        HapticFeedback.selectionClick();
                                        _restTimer?.cancel();
                                        _isResting.value = false;
    _restTargetTime = null;
    _restingExerciseName = null;
    unawaited(RestNotificationService.cancelRestNotification());
                                      },
                                      style: TextButton.styleFrom(
                                        backgroundColor:
                                            c.surfacePrimary.withOpacity(0.8),
                                        padding: const EdgeInsets.symmetric(
                                            horizontal: 14),
                                        shape: const StadiumBorder(),
                                      ),
                                      child: Text(
                                        'Pular',
                                        style: TextStyle(
                                          color: c.signalDestructive,
                                          fontWeight: FontWeight.w600,
                                          fontSize: 14,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),

                // --- LISTA DE EXERCÍCIOS ---
                Expanded(
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 760),
                      child: ListView.builder(
                        keyboardDismissBehavior:
                            ScrollViewKeyboardDismissBehavior.onDrag,
                        padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
                        itemCount: _activeExercises.length + 1,
                        itemBuilder: (context, index) {
                          if (index == _activeExercises.length) {
                            return Padding(
                              padding:
                                  const EdgeInsets.only(top: 4, bottom: 16),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: TextButton.icon(
                                      onPressed: _showAddExerciseModal,
                                      icon: const Icon(LucideIcons.plusCircle,
                                          size: 19),
                                      label: const Text('Adicionar'),
                                      style: GymButtons.tinted(c),
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: TextButton.icon(
                                      onPressed: _identifyMachineByPhoto,
                                      icon: const Icon(LucideIcons.camera,
                                          size: 19),
                                      label: const Text('Foto da máquina'),
                                      style: GymButtons.gray(c),
                                    ),
                                  ),
                                ],
                              ),
                            );
                          }

                          final ex = _activeExercises[index];
                          return Container(
                            margin: const EdgeInsets.only(bottom: 18),
                            padding: const EdgeInsets.all(16),
                            decoration: BoxDecoration(
                              color: c.surfacePrimary,
                              borderRadius: BorderRadius.circular(22),
                              border: Border.all(color: c.borderSubtle),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: GestureDetector(
                                        onTap: () =>
                                            _showSwapExerciseModal(index),
                                        child: Text(
                                          '${index + 1}. ${ex.name}',
                                          style: GymText.headline(c),
                                        ),
                                      ),
                                    ),
                                    IconButton(
                                      icon: Icon(LucideIcons.sparkles,
                                          color: c.accent, size: 20),
                                      tooltip: 'Como executar ${ex.name}',
                                      onPressed: () =>
                                          _showAiExerciseHelp(ex.name),
                                    ),
                                    PopupMenuButton<String>(
                                      tooltip: 'Opções do exercício',
                                      color: c.surfaceElevated,
                                      icon: Icon(Icons.more_horiz_rounded,
                                          color: c.textSecondary),
                                      shape: RoundedRectangleBorder(
                                        borderRadius: BorderRadius.circular(14),
                                      ),
                                      onSelected: (value) {
                                        if (value == 'history') {
                                          _openExerciseQuickHistory(ex.name);
                                        } else if (value == 'swap') {
                                          _showSwapExerciseModal(index);
                                        } else if (value == 'media') {
                                          setState(() =>
                                              ex.showMedia = !ex.showMedia);
                                          _saveActiveSessionState();
                                        } else if (value == 'delete') {
                                          _removeExerciseWithUndo(index);
                                        }
                                      },
                                      itemBuilder: (_) => [
                                        PopupMenuItem(
                                          value: 'history',
                                          child: Row(
                                            children: [
                                              Icon(Icons.history_rounded,
                                                  color: c.accent,
                                                  size: 18),
                                              const SizedBox(width: 10),
                                              Text('Histórico e anotação',
                                                  style: TextStyle(
                                                      color: c.textPrimary)),
                                            ],
                                          ),
                                        ),
                                        PopupMenuItem(
                                          value: 'swap',
                                          child: Row(
                                            children: [
                                              Icon(LucideIcons.arrowLeftRight,
                                                  color: c.textPrimary,
                                                  size: 18),
                                              const SizedBox(width: 10),
                                              Text('Trocar exercício',
                                                  style: TextStyle(
                                                      color: c.textPrimary)),
                                            ],
                                          ),
                                        ),
                                        PopupMenuItem(
                                          value: 'media',
                                          child: Row(
                                            children: [
                                              Icon(
                                                ex.showMedia
                                                    ? LucideIcons.eyeOff
                                                    : LucideIcons.video,
                                                color: c.textPrimary,
                                                size: 18,
                                              ),
                                              const SizedBox(width: 10),
                                              Text(
                                                ex.showMedia
                                                    ? 'Ocultar demonstração'
                                                    : 'Mostrar demonstração',
                                                style: TextStyle(
                                                    color: c.textPrimary),
                                              ),
                                            ],
                                          ),
                                        ),
                                        PopupMenuItem(
                                          value: 'delete',
                                          child: Row(
                                            children: [
                                              Icon(LucideIcons.trash2,
                                                  color: c.signalDestructive,
                                                  size: 18),
                                              const SizedBox(width: 10),
                                              Text('Remover exercício',
                                                  style: TextStyle(
                                                      color:
                                                          c.signalDestructive)),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),

                                if (_noteFor(ex.name).isNotEmpty ||
                                    _hasPrInSession(ex.name)) ...[
                                  const SizedBox(height: 8),
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 6,
                                    children: [
                                      if (_hasPrInSession(ex.name))
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 10,
                                            vertical: 5,
                                          ),
                                          decoration: BoxDecoration(
                                            color: c.signalSuccess
                                                .withOpacity(0.16),
                                            borderRadius:
                                                BorderRadius.circular(10),
                                            border: Border.all(
                                              color: c.signalSuccess
                                                  .withOpacity(0.5),
                                            ),
                                          ),
                                          child: Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Icon(
                                                Icons.emoji_events_rounded,
                                                size: 14,
                                                color: c.signalSuccess,
                                              ),
                                              const SizedBox(width: 5),
                                              Text(
                                                'Novo PR hoje',
                                                style: TextStyle(
                                                  color: c.signalSuccess,
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.w800,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      if (_noteFor(ex.name).isNotEmpty)
                                        InkWell(
                                          borderRadius:
                                              BorderRadius.circular(10),
                                          onTap: () =>
                                              _openExerciseQuickHistory(ex.name),
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 10,
                                              vertical: 5,
                                            ),
                                            decoration: BoxDecoration(
                                              color: c.bgCanvas,
                                              borderRadius:
                                                  BorderRadius.circular(10),
                                              border: Border.all(
                                                color: c.borderSubtle,
                                              ),
                                            ),
                                            child: Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Icon(
                                                  Icons.sticky_note_2_outlined,
                                                  size: 14,
                                                  color: c.accent,
                                                ),
                                                const SizedBox(width: 6),
                                                Flexible(
                                                  child: Text(
                                                    _noteFor(ex.name),
                                                    maxLines: 2,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: TextStyle(
                                                      color: c.textSecondary,
                                                      fontSize: 12,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ],

                                if (ex.showMedia) ...[
                                  const SizedBox(height: 10),
                                  ExerciseMediaPreview(
                                    key: ValueKey(
                                        'media_${ex.name}_${ex.swapVersion}'),
                                    exerciseName: ex.name,
                                    height: 175,
                                  ),
                                ],

                                const SizedBox(height: 14),

                                // Cabeçalho das colunas
                                Padding(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 10, vertical: 4),
                                  child: Row(
                                    children: [
                                      const SizedBox(width: 44),
                                      Expanded(
                                        child: Text('Série',
                                            style: GymText.caption1(c)),
                                      ),
                                      SizedBox(
                                        width: 68,
                                        child: Text(
                                          'Kg',
                                          textAlign: TextAlign.center,
                                          style: GymText.caption1(c),
                                        ),
                                      ),
                                      const SizedBox(width: 8),
                                      SizedBox(
                                        width: 68,
                                        child: Text(
                                          'Reps',
                                          textAlign: TextAlign.center,
                                          style: GymText.caption1(c),
                                        ),
                                      ),
                                    ],
                                  ),
                                ),

                                const SizedBox(height: 4),

                                ...ex.sets.asMap().entries.map((entry) {
                                  final setIndex = entry.key;
                                  final setItem = entry.value;

                                  return Container(
                                    margin: const EdgeInsets.only(bottom: 8),
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 6, vertical: 6),
                                    decoration: BoxDecoration(
                                      color: setItem.isCompleted
                                          ? c.signalSuccess.withOpacity(0.14)
                                          : c.bgCanvas,
                                      borderRadius: BorderRadius.circular(14),
                                      border: Border.all(
                                        color: setItem.isCompleted
                                            ? c.signalSuccess.withOpacity(0.5)
                                            : c.borderSubtle,
                                      ),
                                    ),
                                    child: Row(
                                      children: [
                                        Semantics(
                                          button: true,
                                          checked: setItem.isCompleted,
                                          label:
                                              'Concluir série ${setIndex + 1} de ${ex.name}',
                                          child: InkWell(
                                            borderRadius:
                                                BorderRadius.circular(22),
                                            onTap: () {
                                              HapticFeedback.lightImpact();
                                              setState(() => setItem
                                                      .isCompleted =
                                                  !setItem.isCompleted);
                                              _saveActiveSessionState();
                                              if (setItem.isCompleted) {
                                                FocusScope.of(context)
                                                    .unfocus();
                                                _checkLivePr(ex.name, setItem);
                                                _startRestTimer(
                                                  ex.restSeconds,
                                                  exerciseName: ex.name,
                                                );
                                              }
                                            },
                                            child: SizedBox(
                                              width: 44,
                                              height: 44,
                                              child: Center(
                                                child: AnimatedContainer(
                                                  duration: const Duration(
                                                      milliseconds: 160),
                                                  width: 26,
                                                  height: 26,
                                                  decoration: BoxDecoration(
                                                    color: setItem.isCompleted
                                                        ? c.signalSuccess
                                                        : Colors.transparent,
                                                    shape: BoxShape.circle,
                                                    border: Border.all(
                                                      color: setItem.isCompleted
                                                          ? c.signalSuccess
                                                          : c.textSecondary,
                                                      width: 1.6,
                                                    ),
                                                  ),
                                                  child: setItem.isCompleted
                                                      ? const Icon(
                                                          LucideIcons.check,
                                                          color: Colors.white,
                                                          size: 15,
                                                        )
                                                      : null,
                                                ),
                                              ),
                                            ),
                                          ),
                                        ),
                                        Expanded(
                                          child: Text(
                                            'Série ${setIndex + 1}',
                                            style: GymTheme.tabular(
                                              GymText.headline(c)
                                                  .copyWith(fontSize: 15),
                                            ),
                                          ),
                                        ),
                                        Container(
                                          width: 68,
                                          height: 40,
                                          alignment: Alignment.center,
                                          decoration: BoxDecoration(
                                            color: c.surfaceElevated,
                                            borderRadius:
                                                BorderRadius.circular(10),
                                          ),
                                          child: TextFormField(
                                            key: ValueKey(
                                                'w_${index}_${setIndex}_${ex.swapVersion}'),
                                            initialValue: setItem.weight
                                                .toString()
                                                .replaceAll('.0', ''),
                                            keyboardType: const TextInputType
                                                .numberWithOptions(
                                                decimal: true),
                                            textAlign: TextAlign.center,
                                            style: GymTheme.tabular(
                                              TextStyle(
                                                color: c.textPrimary,
                                                fontSize: 15,
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                            decoration: const InputDecoration(
                                              border: InputBorder.none,
                                              isDense: true,
                                              contentPadding:
                                                  EdgeInsets.symmetric(
                                                      vertical: 8),
                                            ),
                                            onChanged: (val) {
                                              setItem.weight = double.tryParse(
                                                      val.replaceAll(
                                                          ',', '.')) ??
                                                  0;
                                              _saveActiveSessionState();
                                            },
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Container(
                                          width: 68,
                                          height: 40,
                                          alignment: Alignment.center,
                                          decoration: BoxDecoration(
                                            color: c.surfaceElevated,
                                            borderRadius:
                                                BorderRadius.circular(10),
                                          ),
                                          child: TextFormField(
                                            key: ValueKey(
                                                'r_${index}_${setIndex}_${ex.swapVersion}'),
                                            initialValue:
                                                setItem.reps.toString(),
                                            keyboardType: TextInputType.number,
                                            textAlign: TextAlign.center,
                                            style: GymTheme.tabular(
                                              TextStyle(
                                                color: c.textPrimary,
                                                fontSize: 15,
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                            decoration: const InputDecoration(
                                              border: InputBorder.none,
                                              isDense: true,
                                              contentPadding:
                                                  EdgeInsets.symmetric(
                                                      vertical: 8),
                                            ),
                                            onChanged: (val) {
                                              setItem.reps =
                                                  int.tryParse(val) ?? 0;
                                              _saveActiveSessionState();
                                            },
                                          ),
                                        ),
                                      ],
                                    ),
                                  );
                                }),

                                const SizedBox(height: 4),
                                SizedBox(
                                  height: 42,
                                  child: TextButton.icon(
                                    onPressed: () {
                                      HapticFeedback.selectionClick();
                                      setState(() {
                                        ex.sets.add(SetLog(
                                          isCompleted: false,
                                          weight: ex.sets.isNotEmpty
                                              ? ex.sets.last.weight
                                              : 0,
                                          reps: ex.sets.isNotEmpty
                                              ? ex.sets.last.reps
                                              : 10,
                                        ));
                                      });
                                      _saveActiveSessionState();
                                    },
                                    icon: Icon(LucideIcons.plusCircle,
                                        color: c.accent, size: 18),
                                    label: Text(
                                      'Adicionar série',
                                      style: TextStyle(
                                        color: c.accent,
                                        fontSize: 14,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                ),

                // --- RODAPÉ LIQUID GLASS COM BOTÕES EM CÁPSULA ---
                GymGlassBar(
                  padding: EdgeInsets.fromLTRB(
                    20,
                    12,
                    20,
                    MediaQuery.of(context).padding.bottom + 14,
                  ),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 760),
                      child: Row(
                        children: [
                          Expanded(
                            flex: 1,
                            child: TextButton(
                              onPressed:
                                  _isSaving ? null : _showExitProtectionDialog,
                              style: GymButtons.gray(c),
                              child: const Text('Pausar'),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            flex: 2,
                            child: ElevatedButton(
                              onPressed: _isSaving ? null : _finishWorkout,
                              style: GymButtons.filled(c),
                              child: _isSaving
                                  ? Row(
                                      mainAxisAlignment:
                                          MainAxisAlignment.center,
                                      children: [
                                        SizedBox(
                                          width: 18,
                                          height: 18,
                                          child: CircularProgressIndicator(
                                            color: c.onAccent,
                                            strokeWidth: 2,
                                          ),
                                        ),
                                        const SizedBox(width: 10),
                                        const Text('Salvando treino...'),
                                      ],
                                    )
                                  : const Text('Concluir treino'),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
