import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../services/ai_coach_service.dart';
import '../services/encrypted_photo_service.dart';
import '../theme/gym_theme.dart';

class InitialAssessmentView extends StatefulWidget {
  final VoidCallback onCompleted;

  const InitialAssessmentView({super.key, required this.onCompleted});

  @override
  State<InitialAssessmentView> createState() => _InitialAssessmentViewState();
}

class _InitialAssessmentViewState extends State<InitialAssessmentView> {
  int _step = 0;
  bool _isSaving = false;
  bool _usePhotosInAi = false;

  final TextEditingController _ageCtrl = TextEditingController();
  final TextEditingController _weightCtrl = TextEditingController();
  final TextEditingController _heightCtrl = TextEditingController();

  String _goal = 'Hipertrofia';
  String _activityLevel = 'Sedentário';
  final Set<String> _selectedDays = {'Seg', 'Qua', 'Sex'};
  List<DecryptedBodyPhoto> _photos = [];

  static const List<String> _goals = [
    'Hipertrofia',
    'Emagrecimento',
    'Força',
    'Resistência',
    'Condicionamento',
  ];

  @override
  void initState() {
    super.initState();
    _loadExistingIfAny();
  }

  @override
  void dispose() {
    _ageCtrl.dispose();
    _weightCtrl.dispose();
    _heightCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadExistingIfAny() async {
    final prefs = await SharedPreferences.getInstance();
    _ageCtrl.text = prefs.getString('userAge') ?? '';
    _weightCtrl.text = prefs.getString('userWeight') ?? '';
    _heightCtrl.text = prefs.getString('userHeight') ?? '';
    final savedActivity = prefs.getString('userActivityLevel');
    if (savedActivity != null &&
        AiCoachService.activityLevels.contains(savedActivity)) {
      _activityLevel = savedActivity;
    }
    final savedDays = prefs.getStringList('userTrainingDays');
    if (savedDays != null && savedDays.isNotEmpty) {
      _selectedDays
        ..clear()
        ..addAll(savedDays);
    }
    final photos = await EncryptedPhotoService.loadDecryptedPhotos();
    if (mounted) {
      setState(() {
        _photos = photos;
        _usePhotosInAi = photos.isNotEmpty;
      });
    }
  }

  Future<void> _pickEncryptedPhoto(ImageSource source) async {
    final picker = ImagePicker();
    final XFile? file = await picker.pickImage(
      source: source,
      imageQuality: 65,
      maxWidth: 1024,
    );
    if (file == null) return;

    final bytes = await file.readAsBytes();
    final label = 'Foto ${_photos.length + 1}';
    await EncryptedPhotoService.addEncryptedPhoto(bytes, label: label);
    final updated = await EncryptedPhotoService.loadDecryptedPhotos();

    if (mounted) {
      setState(() {
        _photos = updated;
        _usePhotosInAi = true;
      });
    }
  }

  Future<void> _finish({required bool generateWeekWithAi}) async {
    if (_isSaving) return;
    HapticFeedback.mediumImpact();
    setState(() => _isSaving = true);

    try {
      final user = FirebaseAuth.instance.currentUser;
      final uid = user?.uid ?? 'default';
      final prefs = await SharedPreferences.getInstance();

      final age = _ageCtrl.text.trim();
      final weight = _weightCtrl.text.trim().replaceAll(',', '.');
      final height = _heightCtrl.text.trim().replaceAll(',', '.');
      final orderedDays = AiCoachService.weekDays
          .where((d) => _selectedDays.contains(d))
          .toList();

      final bmi = AiCoachService.calculateBmi(
        weightKg: double.tryParse(weight),
        heightCm: double.tryParse(height),
      );

      await prefs.setString('userAge', age);
      await prefs.setString('age', age);
      await prefs.setString('userWeight', weight);
      await prefs.setString('weight', weight);
      await prefs.setString('userHeight', height);
      await prefs.setString('userActivityLevel', _activityLevel);
      await prefs.setString('userGoal', _goal);
      await prefs.setStringList('userTrainingDays', orderedDays);
      await prefs.setBool('assessment_done_$uid', true);

      if (user != null) {
        await FirebaseFirestore.instance.collection('users').doc(uid).set({
          'age': age,
          'weight': weight,
          'height': height,
          'bmi': bmi != null ? double.parse(bmi.value.toStringAsFixed(1)) : null,
          'activityLevel': _activityLevel,
          'goal': _goal,
          'trainingDays': orderedDays,
          'assessmentDone': true,
          'updatedAt': DateTime.now().toIso8601String(),
        }, SetOptions(merge: true));
      }

      if (generateWeekWithAi) {
        final plan = await AiCoachService.generateWeeklyWorkoutPlan(
          age: age,
          weightKg: weight,
          heightCm: height,
          activityLevel: _activityLevel,
          goal: _goal,
          trainingDays: orderedDays,
          includeEncryptedPhotos: _usePhotosInAi && _photos.isNotEmpty,
        );

        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(plan.coachSummary),
              backgroundColor: context.gym.signalSuccess,
              duration: const Duration(seconds: 5),
            ),
          );
        }
      }

      if (mounted) widget.onCompleted();
    } catch (e) {
      if (mounted) {
        setState(() => _isSaving = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(e.toString().replaceAll('Exception: ', '')),
            backgroundColor: context.gym.signalDestructive,
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.gym;
    final bmi = AiCoachService.calculateBmi(
      weightKg: double.tryParse(_weightCtrl.text.replaceAll(',', '.')),
      heightCm: double.tryParse(_heightCtrl.text.replaceAll(',', '.')),
    );

    return Scaffold(
      backgroundColor: c.bgCanvas,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 640),
            child: Column(
              children: [
                // Progresso do wizard
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
                  child: Row(
                    children: [
                      if (_step > 0)
                        IconButton(
                          tooltip: 'Voltar etapa',
                          icon: Icon(LucideIcons.arrowLeft, color: c.textPrimary),
                          onPressed: () => setState(() => _step--),
                        )
                      else
                        const SizedBox(width: 48),
                      Expanded(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(4),
                          child: LinearProgressIndicator(
                            value: (_step + 1) / 3,
                            minHeight: 5,
                            backgroundColor: c.surfaceElevated,
                            valueColor: AlwaysStoppedAnimation<Color>(c.accent),
                          ),
                        ),
                      ),
                      TextButton(
                        onPressed:
                            _isSaving ? null : () => _finish(generateWeekWithAi: false),
                        child: Text(
                          'Pular',
                          style: TextStyle(
                            color: c.textSecondary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

                Expanded(
                  child: SingleChildScrollView(
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    padding: const EdgeInsets.fromLTRB(24, 12, 24, 28),
                    child: _step == 0
                        ? _buildMetricsStep(c, bmi)
                        : _step == 1
                            ? _buildRoutineStep(c)
                            : _buildEncryptedPhotosStep(c),
                  ),
                ),

                GymGlassBar(
                  padding: const EdgeInsets.fromLTRB(24, 12, 24, 20),
                  child: _step < 2
                      ? SizedBox(
                          width: double.infinity,
                          child: ElevatedButton.icon(
                            onPressed: () {
                              if (_step == 1 && _selectedDays.isEmpty) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(
                                    content: Text(
                                      'Marque pelo menos 1 dia em que vai treinar.',
                                    ),
                                  ),
                                );
                                return;
                              }
                              HapticFeedback.selectionClick();
                              setState(() => _step++);
                            },
                            icon: const Icon(LucideIcons.arrowRight, size: 18),
                            label: const Text('Continuar'),
                            style: GymButtons.filled(c),
                          ),
                        )
                      : Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            ElevatedButton.icon(
                              onPressed: _isSaving
                                  ? null
                                  : () => _finish(generateWeekWithAi: true),
                              icon: _isSaving
                                  ? SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(
                                        color: c.onAccent,
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : const Icon(LucideIcons.sparkles, size: 18),
                              label: Text(
                                _isSaving
                                    ? 'Montando sua semana...'
                                    : 'Gerar semana completa com IA',
                              ),
                              style: GymButtons.filled(c),
                            ),
                            const SizedBox(height: 10),
                            TextButton(
                              onPressed: _isSaving
                                  ? null
                                  : () => _finish(generateWeekWithAi: false),
                              style: GymButtons.gray(c),
                              child: const Text('Apenas salvar perfil e entrar'),
                            ),
                          ],
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildMetricsStep(GymColors c, BmiResult? bmi) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Suas medidas e IMC', style: GymText.title1(c)),
        const SizedBox(height: 6),
        Text(
          'Usamos peso, altura e objetivo para calcular seu IMC e ajustar o volume de treino.',
          style: GymText.subhead(c),
        ),
        const SizedBox(height: 22),
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: c.surfacePrimary,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: c.borderSubtle),
          ),
          child: Column(
            children: [
              _buildNumberField(c, _ageCtrl, 'Idade (anos)', LucideIcons.calendar),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: _buildNumberField(
                      c,
                      _weightCtrl,
                      'Peso (kg)',
                      LucideIcons.scale,
                      decimal: true,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: _buildNumberField(
                      c,
                      _heightCtrl,
                      'Altura (cm)',
                      Icons.straighten_rounded,
                    ),
                  ),
                ],
              ),
              if (bmi != null) ...[
                const SizedBox(height: 14),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: c.accentSoft,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text('Seu IMC estimado', style: GymText.footnote(c)),
                      Text(
                        '${bmi.value.toStringAsFixed(1)} • ${bmi.category}',
                        style: GymTheme.tabular(
                          GymText.headline(c)
                              .copyWith(fontSize: 14, color: c.accent),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 16),
              Align(
                alignment: Alignment.centerLeft,
                child: Text('Objetivo principal', style: GymText.footnote(c)),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: _goals.map((g) {
                  final selected = _goal == g;
                  return ChoiceChip(
                    label: Text(
                      g,
                      style: TextStyle(
                        color: selected ? c.onAccent : c.textPrimary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    selected: selected,
                    showCheckmark: false,
                    selectedColor: c.accent,
                    backgroundColor: c.bgCanvas,
                    side: BorderSide(color: selected ? c.accent : c.borderSubtle),
                    shape: const StadiumBorder(),
                    onSelected: (_) => setState(() => _goal = g),
                  );
                }).toList(),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildRoutineStep(GymColors c) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Rotina e dias de treino', style: GymText.title1(c)),
        const SizedBox(height: 6),
        Text(
          'A IA monta a divisão semanal exata para os dias em que você vai à academia.',
          style: GymText.subhead(c),
        ),
        const SizedBox(height: 22),
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: c.surfacePrimary,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: c.borderSubtle),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Nível atual de atividade', style: GymText.headline(c)),
              const SizedBox(height: 10),
              ...AiCoachService.activityLevels.map((level) {
                final selected = _activityLevel == level;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: () => setState(() => _activityLevel = level),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 12),
                      decoration: BoxDecoration(
                        color: selected ? c.accentSoft : c.bgCanvas,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: selected ? c.accent : c.borderSubtle,
                        ),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            selected
                                ? LucideIcons.circleCheck
                                : Icons.circle_outlined,
                            color: selected ? c.accent : c.textSecondary,
                            size: 20,
                          ),
                          const SizedBox(width: 12),
                          Text(
                            level,
                            style: GymText.callout(c).copyWith(
                              fontWeight:
                                  selected ? FontWeight.w700 : FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              }),
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text('Dias que você treina', style: GymText.headline(c)),
                  Text(
                    '${_selectedDays.length}x / semana',
                    style: GymTheme.tabular(
                      GymText.caption1(c).copyWith(color: c.accent),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: AiCoachService.weekDays.map((day) {
                  final selected = _selectedDays.contains(day);
                  return FilterChip(
                    label: Text(
                      day,
                      style: TextStyle(
                        color: selected ? c.onAccent : c.textPrimary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    selected: selected,
                    showCheckmark: false,
                    selectedColor: c.accent,
                    backgroundColor: c.bgCanvas,
                    side: BorderSide(color: selected ? c.accent : c.borderSubtle),
                    shape: const StadiumBorder(),
                    onSelected: (val) {
                      HapticFeedback.selectionClick();
                      setState(() {
                        if (val) {
                          _selectedDays.add(day);
                        } else {
                          _selectedDays.remove(day);
                        }
                      });
                    },
                  );
                }).toList(),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildEncryptedPhotosStep(GymColors c) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Avaliação por fotos (Opcional)', style: GymText.title1(c)),
        const SizedBox(height: 6),
        Text(
          'Se quiser, adicione até 3 fotos para a IA adaptar o foco do treino ao seu físico atual.',
          style: GymText.subhead(c),
        ),
        const SizedBox(height: 18),
        Container(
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
                  Icon(LucideIcons.shieldCheck,
                      color: c.signalSuccess, size: 22),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Criptografia AES-256 local no aparelho. Nunca salvas na nuvem ou galeria.',
                      style: GymText.footnote(c).copyWith(color: c.textPrimary),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: TextButton.icon(
                      onPressed: () => _pickEncryptedPhoto(ImageSource.camera),
                      icon: const Icon(LucideIcons.camera, size: 18),
                      label: const Text('Tirar foto'),
                      style: GymButtons.tinted(c),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: TextButton.icon(
                      onPressed: () => _pickEncryptedPhoto(ImageSource.gallery),
                      icon: const Icon(LucideIcons.image, size: 18),
                      label: const Text('Galeria'),
                      style: GymButtons.gray(c),
                    ),
                  ),
                ],
              ),
              if (_photos.isNotEmpty) ...[
                const SizedBox(height: 16),
                SizedBox(
                  height: 112,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: _photos.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 10),
                    itemBuilder: (_, i) {
                      final p = _photos[i];
                      return Stack(
                        children: [
                          ClipRRect(
                            borderRadius: BorderRadius.circular(14),
                            child: Image.memory(
                              p.bytes,
                              width: 96,
                              height: 112,
                              fit: BoxFit.cover,
                            ),
                          ),
                          Positioned(
                            top: 4,
                            right: 4,
                            child: GestureDetector(
                              onTap: () async {
                                await EncryptedPhotoService.removePhotoById(p.id);
                                final updated = await EncryptedPhotoService
                                    .loadDecryptedPhotos();
                                if (mounted) setState(() => _photos = updated);
                              },
                              child: Container(
                                width: 26,
                                height: 26,
                                decoration: BoxDecoration(
                                  color: Colors.black.withOpacity(0.65),
                                  shape: BoxShape.circle,
                                ),
                                child: const Icon(
                                  LucideIcons.x,
                                  color: Colors.white,
                                  size: 14,
                                ),
                              ),
                            ),
                          ),
                        ],
                      );
                    },
                  ),
                ),
                const SizedBox(height: 12),
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  activeColor: c.accent,
                  title: Text(
                    'Enviar fotos criptografadas para análise da IA',
                    style: GymText.footnote(c).copyWith(color: c.textPrimary),
                  ),
                  value: _usePhotosInAi,
                  onChanged: (val) => setState(() => _usePhotosInAi = val),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildNumberField(
    GymColors c,
    TextEditingController ctrl,
    String label,
    IconData icon, {
    bool decimal = false,
  }) {
    return TextField(
      controller: ctrl,
      keyboardType: decimal
          ? const TextInputType.numberWithOptions(decimal: true)
          : TextInputType.number,
      onChanged: (_) => setState(() {}),
      style: GymTheme.tabular(GymText.callout(c)),
      decoration: InputDecoration(
        labelText: label,
        labelStyle: GymText.footnote(c),
        prefixIcon: Icon(icon, color: c.textSecondary, size: 20),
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
    );
  }
}
