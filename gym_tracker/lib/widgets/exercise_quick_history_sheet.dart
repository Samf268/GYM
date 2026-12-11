import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/workout.dart';
import '../services/exercise_notes_service.dart';
import '../services/workout_analytics_service.dart';
import '../theme/gym_theme.dart';

class _PastExerciseEntry {
  final DateTime dateLocal;
  final String workoutName;
  final List<SetLog> completedSets;

  const _PastExerciseEntry({
    required this.dateLocal,
    required this.workoutName,
    required this.completedSets,
  });
}

class ExerciseQuickHistorySheet extends StatefulWidget {
  final String exerciseName;
  final List<WorkoutSession> history;
  final String? initialNote;
  final Future<void> Function(String note)? onSaveNote;

  const ExerciseQuickHistorySheet({
    super.key,
    required this.exerciseName,
    required this.history,
    this.initialNote,
    this.onSaveNote,
  });

  static Future<String?> show(
    BuildContext context, {
    required String exerciseName,
    required List<WorkoutSession> history,
    String? initialNote,
    Future<void> Function(String note)? onSaveNote,
  }) {
    final c = context.gym;
    return showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: c.surfacePrimary,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (_) => ExerciseQuickHistorySheet(
        exerciseName: exerciseName,
        history: history,
        initialNote: initialNote,
        onSaveNote: onSaveNote,
      ),
    );
  }

  @override
  State<ExerciseQuickHistorySheet> createState() =>
      _ExerciseQuickHistorySheetState();
}

class _ExerciseQuickHistorySheetState extends State<ExerciseQuickHistorySheet> {
  late final TextEditingController _noteCtrl;
  bool _isSavingNote = false;
  bool _savedFeedback = false;

  late final List<_PastExerciseEntry> _entries;
  ExercisePr? _pr;

  @override
  void initState() {
    super.initState();
    _noteCtrl = TextEditingController(text: widget.initialNote ?? '');
    _entries = _extractEntries();

    final targetKey = ExerciseNotesService.normalizeKey(widget.exerciseName);
    final allPrs = WorkoutAnalyticsService.computeExercisePrs(widget.history);
    for (final pr in allPrs) {
      if (ExerciseNotesService.normalizeKey(pr.exerciseName) == targetKey) {
        _pr = pr;
        break;
      }
    }

    if (widget.initialNote == null) {
      _loadNote();
    }
  }

  Future<void> _loadNote() async {
    final note = await ExerciseNotesService.getNote(widget.exerciseName);
    if (!mounted) return;
    _noteCtrl.text = note;
  }

  List<_PastExerciseEntry> _extractEntries() {
    final targetKey = ExerciseNotesService.normalizeKey(widget.exerciseName);
    final sorted = List<WorkoutSession>.from(widget.history)
      ..sort((a, b) => b.dateUtc.compareTo(a.dateUtc));

    final List<_PastExerciseEntry> out = [];
    for (final session in sorted) {
      final List<SetLog> completed = [];
      for (final ex in session.exercises) {
        if (ExerciseNotesService.normalizeKey(ex.name) != targetKey) continue;
        for (final s in ex.sets) {
          if (s.isCompleted) completed.add(s);
        }
      }
      if (completed.isNotEmpty) {
        out.add(
          _PastExerciseEntry(
            dateLocal: session.localDate,
            workoutName: session.name,
            completedSets: completed,
          ),
        );
      }
      if (out.length >= 5) break;
    }
    return out;
  }

  @override
  void dispose() {
    _noteCtrl.dispose();
    super.dispose();
  }

  Future<void> _saveNote() async {
    if (_isSavingNote) return;
    FocusScope.of(context).unfocus();
    HapticFeedback.selectionClick();
    setState(() {
      _isSavingNote = true;
      _savedFeedback = false;
    });

    final text = _noteCtrl.text.trim();
    try {
      if (widget.onSaveNote != null) {
        await widget.onSaveNote!(text);
      } else {
        await ExerciseNotesService.saveNote(widget.exerciseName, text);
      }
      if (mounted) {
        setState(() => _savedFeedback = true);
      }
    } finally {
      if (mounted) {
        setState(() => _isSavingNote = false);
      }
    }
  }

  String _fmtWeight(double v) {
    if (v == v.roundToDouble()) return v.toInt().toString();
    return v
        .toStringAsFixed(2)
        .replaceFirst(RegExp(r'0+$'), '')
        .replaceFirst(RegExp(r'\.$'), '');
  }

  String _fmtDate(DateTime d) {
    final local = d.toLocal();
    return '${local.day.toString().padLeft(2, '0')}/${local.month.toString().padLeft(2, '0')}/${local.year}';
  }

  @override
  Widget build(BuildContext context) {
    final c = context.gym;
    final bottomInset = MediaQuery.of(context).viewInsets.bottom +
        MediaQuery.of(context).padding.bottom;

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 12, 20, bottomInset + 20),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.82,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: c.borderSubtle,
                    borderRadius: BorderRadius.circular(99),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Icon(Icons.history_rounded, color: c.accent, size: 22),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      widget.exerciseName,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: GymText.headline(c),
                    ),
                  ),
                  IconButton(
                    onPressed: () =>
                        Navigator.pop(context, _noteCtrl.text.trim()),
                    icon: Icon(Icons.close_rounded, color: c.textSecondary),
                  ),
                ],
              ),
              const SizedBox(height: 14),

              // --- ANOTAÇÃO PERSISTENTE DO EXERCÍCIO ---
              Text(
                'Anotação fixa (banco, pegada, ajuste)',
                style: GymText.caption1(c).copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _noteCtrl,
                maxLines: 2,
                textCapitalization: TextCapitalization.sentences,
                style: GymText.callout(c),
                onChanged: (_) {
                  if (_savedFeedback) setState(() => _savedFeedback = false);
                },
                decoration: InputDecoration(
                  hintText: 'Ex.: Banco no furo 4, pegada neutra, pausar 1s embaixo',
                  hintStyle: GymText.footnote(c),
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
              ),
              const SizedBox(height: 8),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  if (_savedFeedback)
                    Text(
                      'Nota salva para os próximos treinos.',
                      style: GymText.caption1(c).copyWith(
                        color: c.signalSuccess,
                        fontWeight: FontWeight.w700,
                      ),
                    )
                  else
                    const SizedBox.shrink(),
                  TextButton.icon(
                    onPressed: _isSavingNote ? null : _saveNote,
                    icon: Icon(
                      _savedFeedback ? Icons.check_rounded : Icons.save_rounded,
                      size: 16,
                      color: c.accent,
                    ),
                    label: Text(
                      _isSavingNote ? 'Salvando...' : 'Salvar nota',
                      style: TextStyle(
                        color: c.accent,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),

              if (_pr != null) ...[
                const SizedBox(height: 10),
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
                            Text('Recorde de carga', style: GymText.caption1(c)),
                            const SizedBox(height: 4),
                            Text(
                              '${_fmtWeight(_pr!.maxWeight)} kg × ${_pr!.maxWeightReps}',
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
                            Text('1RM estimado', style: GymText.caption1(c)),
                            const SizedBox(height: 4),
                            Text(
                              '${_fmtWeight(_pr!.bestEstimated1Rm)} kg',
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
              ],

              const SizedBox(height: 18),
              Text(
                'Últimas execuções',
                style: GymText.caption1(c).copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),

              if (_entries.isEmpty)
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: c.bgCanvas,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: c.borderSubtle),
                  ),
                  child: Text(
                    'Nenhuma sessão anterior registrada para este exercício.',
                    style: GymText.subhead(c),
                  ),
                )
              else
                ..._entries.map((entry) {
                  return Container(
                    width: double.infinity,
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: c.bgCanvas,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: c.borderSubtle),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Expanded(
                              child: Text(
                                entry.workoutName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: c.textPrimary,
                                  fontSize: 13,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            Text(
                              _fmtDate(entry.dateLocal),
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
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: entry.completedSets.map((s) {
                            return Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 9,
                                vertical: 4,
                              ),
                              decoration: BoxDecoration(
                                color: c.surfaceElevated,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                '${_fmtWeight(s.weight)} kg × ${s.reps}',
                                style: GymTheme.tabular(
                                  TextStyle(
                                    color: c.textPrimary,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            );
                          }).toList(),
                        ),
                      ],
                    ),
                  );
                }),
            ],
          ),
        ),
      ),
    );
  }
}
