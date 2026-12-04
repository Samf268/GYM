import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../theme/gym_theme.dart';
import '../widgets/exercise_media_preview.dart';

typedef CatalogExerciseMap = Map<String, dynamic>;

class ExerciseCatalogView extends StatefulWidget {
  final String? initialDay;

  const ExerciseCatalogView({
    super.key,
    this.initialDay,
  });

  @override
  State<ExerciseCatalogView> createState() => _ExerciseCatalogViewState();
}

class _ExerciseCatalogViewState extends State<ExerciseCatalogView> {
  static const Map<String, List<String>> _exercisesByBodyPart = {
    'Peito': [
      'Supino Reto com Barra',
      'Supino Reto com Halteres',
      'Supino Reto na Máquina',
      'Supino Inclinado com Halteres',
      'Supino Inclinado na Máquina',
      'Supino Inclinado com Barra',
      'Supino Declinado com Barra',
      'Voador (Peck Deck)',
      'Crucifixo Reto com Halteres',
      'Crossover Polia Alta',
      'Crossover Polia Baixa',
      'Flexão de Braços',
      'Paralelas (Foco Peito)',
    ],
    'Costas': [
      'Puxada Frontal Aberta',
      'Puxada Fechada no Triângulo',
      'Puxada Supinada',
      'Remada Baixa Sentado (Triângulo)',
      'Remada Máquina Articulada',
      'Remada Unilateral com Halter (Serrote)',
      'Remada Curvada com Barra',
      'Remada Cavalinho (Barra T)',
      'Pulldown na Polia com Corda',
      'Barra Fixa',
    ],
    'Pernas': [
      'Agachamento Livre com Barra',
      'Leg Press 45',
      'Agachamento no Hack',
      'Agachamento no Smith',
      'Cadeira Extensora',
      'Mesa Flexora',
      'Cadeira Flexora Sentado',
      'Stiff com Barra',
      'Agachamento Búlgaro',
      'Passada com Halteres',
      'Elevação Pélvica com Barra',
      'Cadeira Abdutora',
      'Cadeira Adutora',
      'Panturrilha em Pé',
      'Panturrilha Sentado',
    ],
    'Ombros': [
      'Desenvolvimento com Halteres',
      'Desenvolvimento na Máquina',
      'Desenvolvimento Militar com Barra',
      'Elevação Lateral com Halteres',
      'Elevação Lateral na Polia',
      'Elevação Frontal com Halteres',
      'Crucifixo Inverso na Máquina',
      'Face Pull na Polia',
      'Remada Alta na Polia',
      'Encolhimento com Halteres',
    ],
    'Bíceps': [
      'Rosca Direta com Barra',
      'Rosca Direta com Barra W',
      'Rosca Alternada com Halteres',
      'Rosca Martelo com Halteres',
      'Rosca Scott na Máquina',
      'Rosca Scott com Barra W',
      'Rosca Direta na Polia Baixa',
      'Rosca Inclinada 45° com Halteres',
      'Rosca Concentrada',
    ],
    'Tríceps': [
      'Tríceps Corda na Polia',
      'Tríceps Barra Reta na Polia',
      'Tríceps Testa com Barra W',
      'Tríceps Francês com Halter',
      'Tríceps Coice com Halter',
      'Mergulho no Banco',
      'Paralelas (Foco Tríceps)',
    ],
    'Abdômen': [
      'Abdominal Supra no Solo',
      'Abdominal na Polia (Cabo)',
      'Elevação de Pernas na Barra',
      'Prancha Abdominal',
    ],
  };

  String _selectedBodyPart = 'Peito';
  String _searchQuery = '';

  final TextEditingController _searchCtrl = TextEditingController();
  final TextEditingController _setsCtrl = TextEditingController(text: '4');
  final TextEditingController _repsCtrl = TextEditingController(text: '10-12');
  final TextEditingController _restCtrl = TextEditingController(text: '60');
  final TextEditingController _loadCtrl = TextEditingController(text: '0');

  final List<String> _selectedExercises = [];

  @override
  void dispose() {
    _searchCtrl.dispose();
    _setsCtrl.dispose();
    _repsCtrl.dispose();
    _restCtrl.dispose();
    _loadCtrl.dispose();
    super.dispose();
  }

  CatalogExerciseMap _buildExerciseData(String name) {
    return {
      'id': '${DateTime.now().microsecondsSinceEpoch}_${name.hashCode}',
      'name': name.trim(),
      'sets': _setsCtrl.text.trim().isEmpty ? '4' : _setsCtrl.text.trim(),
      'reps': _repsCtrl.text.trim().isEmpty ? '10-12' : _repsCtrl.text.trim(),
      'rest': _restCtrl.text.trim().isEmpty ? '60' : _restCtrl.text.trim(),
      'load': _loadCtrl.text.trim().isEmpty ? '0' : _loadCtrl.text.trim(),
    };
  }

  void _toggleExerciseSelection(String exerciseName) {
    HapticFeedback.selectionClick();
    setState(() {
      if (_selectedExercises.contains(exerciseName)) {
        _selectedExercises.remove(exerciseName);
      } else {
        _selectedExercises.add(exerciseName);
      }
    });
  }

  void _confirmSingleExercise(String exerciseName) {
    HapticFeedback.lightImpact();
    Navigator.pop(context, <CatalogExerciseMap>[_buildExerciseData(exerciseName)]);
  }

  void _confirmMultipleExercises() {
    HapticFeedback.mediumImpact();
    final List<CatalogExerciseMap> results =
        _selectedExercises.map(_buildExerciseData).toList();
    Navigator.pop(context, results);
  }

  void _showLargePreviewDialog(String exerciseName) {
    final c = context.gym;
    showDialog(
      context: context,
      builder: (dialogContext) => Dialog(
        backgroundColor: c.surfacePrimary,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: BorderSide(color: c.borderSubtle),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(exerciseName, style: GymText.headline(c)),
                    ),
                    IconButton(
                      tooltip: 'Fechar',
                      icon: Icon(LucideIcons.x, color: c.textSecondary),
                      onPressed: () => Navigator.pop(dialogContext),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                ExerciseMediaPreview(exerciseName: exerciseName, height: 230),
                const SizedBox(height: 18),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: () {
                      Navigator.pop(dialogContext);
                      _confirmSingleExercise(exerciseName);
                    },
                    icon: const Icon(LucideIcons.plus, size: 18),
                    label: const Text('Adicionar exercício'),
                    style: GymButtons.filled(c),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<MapEntry<String, String>> _getFilteredExercises() {
    final query = _searchQuery.trim().toLowerCase();
    if (query.isEmpty) {
      final list = _exercisesByBodyPart[_selectedBodyPart] ?? [];
      return list.map((ex) => MapEntry(_selectedBodyPart, ex)).toList();
    }

    final List<MapEntry<String, String>> matches = [];
    for (final entry in _exercisesByBodyPart.entries) {
      for (final ex in entry.value) {
        if (ex.toLowerCase().contains(query) ||
            entry.key.toLowerCase().contains(query)) {
          matches.add(MapEntry(entry.key, ex));
        }
      }
    }
    return matches;
  }

  @override
  Widget build(BuildContext context) {
    final c = context.gym;
    final bodyParts = _exercisesByBodyPart.keys.toList();
    final filteredExercises = _getFilteredExercises();

    return Scaffold(
      backgroundColor: c.bgCanvas,
      appBar: AppBar(
        backgroundColor: c.bgCanvas,
        leading: IconButton(
          tooltip: 'Voltar',
          icon: Icon(LucideIcons.arrowLeft, color: c.textPrimary),
          onPressed: () => Navigator.pop(context),
        ),
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Catálogo de exercícios', style: GymText.title3(c)),
            if (widget.initialDay != null)
              Text(
                'Adicionando em ${widget.initialDay}',
                style: GymText.caption1(c).copyWith(color: c.accent),
              ),
          ],
        ),
      ),
      body: SafeArea(
        bottom: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 820),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Busca em cápsula
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                  child: TextField(
                    controller: _searchCtrl,
                    onChanged: (val) => setState(() => _searchQuery = val),
                    style: GymText.callout(c),
                    decoration: InputDecoration(
                      hintText: 'Buscar ou criar exercício...',
                      hintStyle: GymText.subhead(c),
                      prefixIcon: Icon(LucideIcons.search,
                          color: c.textSecondary, size: 20),
                      suffixIcon: _searchQuery.isNotEmpty
                          ? IconButton(
                              tooltip: 'Limpar busca',
                              icon: Icon(LucideIcons.x,
                                  color: c.textSecondary, size: 18),
                              onPressed: () {
                                _searchCtrl.clear();
                                setState(() => _searchQuery = '');
                              },
                            )
                          : null,
                      filled: true,
                      fillColor: c.surfacePrimary,
                      contentPadding: const EdgeInsets.symmetric(
                          vertical: 14, horizontal: 18),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(28),
                        borderSide: BorderSide(color: c.borderSubtle),
                      ),
                      enabledBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(28),
                        borderSide: BorderSide(color: c.borderSubtle),
                      ),
                      focusedBorder: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(28),
                        borderSide: BorderSide(color: c.accent, width: 1.5),
                      ),
                    ),
                  ),
                ),

                // Abas em cápsula por grupo muscular
                SizedBox(
                  height: 44,
                  child: ListView.separated(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    scrollDirection: Axis.horizontal,
                    itemCount: bodyParts.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 8),
                    itemBuilder: (context, index) {
                      final part = bodyParts[index];
                      final isSelected =
                          _selectedBodyPart == part && _searchQuery.isEmpty;
                      return ChoiceChip(
                        label: Text(
                          part,
                          style: TextStyle(
                            color: isSelected ? c.onAccent : c.textPrimary,
                            fontWeight:
                                isSelected ? FontWeight.w700 : FontWeight.w600,
                            fontSize: 14,
                          ),
                        ),
                        selected: isSelected,
                        showCheckmark: false,
                        selectedColor: c.accent,
                        backgroundColor: c.surfacePrimary,
                        side: BorderSide(
                          color: isSelected ? c.accent : c.borderSubtle,
                        ),
                        shape: const StadiumBorder(),
                        onSelected: (_) {
                          HapticFeedback.selectionClick();
                          _searchCtrl.clear();
                          setState(() {
                            _searchQuery = '';
                            _selectedBodyPart = part;
                          });
                        },
                      );
                    },
                  ),
                ),

                const SizedBox(height: 14),

                // Padrões rápidos (Séries, Reps, Pausa, Carga)
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 20),
                  child: Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: c.surfacePrimary,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: c.borderSubtle),
                    ),
                    child: Row(
                      children: [
                        _buildParamField(c, 'Séries', _setsCtrl),
                        const SizedBox(width: 8),
                        _buildParamField(c, 'Reps', _repsCtrl),
                        const SizedBox(width: 8),
                        _buildParamField(c, 'Pausa (s)', _restCtrl),
                        const SizedBox(width: 8),
                        _buildParamField(c, 'Carga (kg)', _loadCtrl),
                      ],
                    ),
                  ),
                ),

                const SizedBox(height: 12),

                if (_searchQuery.trim().isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
                    child: InkWell(
                      onTap: () => _confirmSingleExercise(_searchQuery.trim()),
                      borderRadius: BorderRadius.circular(16),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 14),
                        decoration: BoxDecoration(
                          color: c.accentSoft,
                          borderRadius: BorderRadius.circular(16),
                          border:
                              Border.all(color: c.accent.withOpacity(0.35)),
                        ),
                        child: Row(
                          children: [
                            Icon(LucideIcons.plusCircle,
                                color: c.accent, size: 20),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                'Criar "${_searchQuery.trim()}"',
                                style: GymText.headline(c)
                                    .copyWith(fontSize: 15, color: c.accent),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),

                // Lista com mini-vídeo lateral
                Expanded(
                  child: ListView.separated(
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    padding: const EdgeInsets.fromLTRB(20, 4, 20, 100),
                    itemCount: filteredExercises.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 12),
                    itemBuilder: (context, index) {
                      final bodyPart = filteredExercises[index].key;
                      final exName = filteredExercises[index].value;
                      final isChecked = _selectedExercises.contains(exName);

                      return InkWell(
                        borderRadius: BorderRadius.circular(20),
                        onTap: () => _toggleExerciseSelection(exName),
                        child: Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: isChecked ? c.accentSoft : c.surfacePrimary,
                            borderRadius: BorderRadius.circular(20),
                            border: Border.all(
                              color: isChecked ? c.accent : c.borderSubtle,
                              width: isChecked ? 1.5 : 1.0,
                            ),
                          ),
                          child: Row(
                            children: [
                              GestureDetector(
                                onTap: () => _showLargePreviewDialog(exName),
                                child: ExerciseMediaPreview(
                                  key: ValueKey('cat_thumb_$exName'),
                                  exerciseName: exName,
                                  width: 92,
                                  height: 76,
                                  isThumbnail: true,
                                ),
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
                                    const SizedBox(height: 6),
                                    Wrap(
                                      crossAxisAlignment:
                                          WrapCrossAlignment.center,
                                      spacing: 8,
                                      children: [
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 8, vertical: 3),
                                          decoration: BoxDecoration(
                                            color: c.surfaceElevated,
                                            borderRadius:
                                                BorderRadius.circular(8),
                                          ),
                                          child: Text(
                                            bodyPart,
                                            style: GymText.caption2(c)
                                                .copyWith(color: c.textPrimary),
                                          ),
                                        ),
                                        GestureDetector(
                                          onTap: () =>
                                              _showLargePreviewDialog(exName),
                                          child: Text(
                                            'Ampliar',
                                            style: GymText.caption1(c).copyWith(
                                              color: c.accent,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 6),
                              SizedBox(
                                width: 44,
                                height: 44,
                                child: IconButton(
                                  tooltip: isChecked
                                      ? 'Remover seleção'
                                      : 'Selecionar exercício',
                                  icon: Icon(
                                    isChecked
                                        ? LucideIcons.circleCheck
                                        : LucideIcons.circlePlus,
                                    color: c.accent,
                                    size: 24,
                                  ),
                                  onPressed: () =>
                                      _toggleExerciseSelection(exName),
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
            ),
          ),
        ),
      ),
      bottomNavigationBar: _selectedExercises.isEmpty
          ? null
          : GymGlassBar(
              padding: EdgeInsets.fromLTRB(
                20,
                12,
                20,
                MediaQuery.of(context).padding.bottom + 14,
              ),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 820),
                  child: SizedBox(
                    width: double.infinity,
                    child: ElevatedButton.icon(
                      onPressed: _confirmMultipleExercises,
                      icon: const Icon(LucideIcons.check, size: 18),
                      label: Text(
                        'Adicionar ${_selectedExercises.length} ${_selectedExercises.length == 1 ? "exercício" : "exercícios"}',
                      ),
                      style: GymButtons.filled(c),
                    ),
                  ),
                ),
              ),
            ),
    );
  }

  Widget _buildParamField(
      GymColors c, String label, TextEditingController controller) {
    return Expanded(
      child: Column(
        children: [
          Container(
            height: 40,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: c.bgCanvas,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: c.borderSubtle),
            ),
            child: TextField(
              controller: controller,
              textAlign: TextAlign.center,
              style: GymTheme.tabular(
                TextStyle(
                  color: c.textPrimary,
                  fontWeight: FontWeight.w700,
                  fontSize: 14,
                ),
              ),
              decoration: const InputDecoration(
                isDense: true,
                contentPadding: EdgeInsets.symmetric(vertical: 8, horizontal: 4),
                border: InputBorder.none,
              ),
            ),
          ),
          const SizedBox(height: 5),
          Text(
            label,
            style: GymText.caption2(c),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}