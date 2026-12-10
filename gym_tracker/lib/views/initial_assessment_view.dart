import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../services/ai_coach_service.dart';
import '../services/encrypted_photo_service.dart';
import '../services/gemini_client.dart';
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
  bool _hasSavedApiKey = false;
  bool _obscureApiKey = true;

  final TextEditingController _ageCtrl = TextEditingController();
  final TextEditingController _weightCtrl = TextEditingController();
  final TextEditingController _heightCtrl = TextEditingController();
  final TextEditingController _apiKeyCtrl = TextEditingController();

  String _gender = 'Masculino';
  String _goal = 'Hipertrofia';
  String _activityLevel = 'Moderadamente ativo';
  final Set<String> _selectedDays = {'Seg', 'Qua', 'Sex'};
  List<DecryptedBodyPhoto> _photos = [];

  static const List<String> _genders = [
    'Masculino',
    'Feminino',
    'Outro',
  ];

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
    _apiKeyCtrl.dispose();
    super.dispose();
  }

  Future<void> _loadExistingIfAny() async {
    final prefs = await SharedPreferences.getInstance();
    _ageCtrl.text = prefs.getString('userAge') ?? prefs.getString('age') ?? '';
    _weightCtrl.text =
        prefs.getString('userWeight') ?? prefs.getString('weight') ?? '';
    _heightCtrl.text = prefs.getString('userHeight') ?? '';

    final savedGender = prefs.getString('userGender') ?? prefs.getString('gender');
    if (savedGender != null && _genders.contains(savedGender)) {
      _gender = savedGender;
    }

    final savedGoal = prefs.getString('userGoal');
    if (savedGoal != null && _goals.contains(savedGoal)) {
      _goal = savedGoal;
    }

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

    final existingKey = await GeminiClient.getApiKey();
    _apiKeyCtrl.text = existingKey;
    _hasSavedApiKey = existingKey.isNotEmpty;

    final photos = await EncryptedPhotoService.loadDecryptedPhotos();
    if (mounted) {
      setState(() {
        _photos = photos;
        _usePhotosInAi = photos.isNotEmpty;
      });
    }
  }

  Future<void> _pickEncryptedPhoto(ImageSource source) async {
    HapticFeedback.selectionClick();
    final picker = ImagePicker();
    final XFile? file = await picker.pickImage(
      source: source,
      imageQuality: 65,
      maxWidth: 1024,
    );
    if (file == null) return;

    final bytes = await file.readAsBytes();
    final label = 'Foto ${_photos.length + 1}';
    try {
      await EncryptedPhotoService.addEncryptedPhoto(bytes, label: label);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(e.toString().replaceAll('Exception: ', '')),
            backgroundColor: context.gym.signalEnergy,
          ),
        );
      }
      return;
    }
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
    FocusScope.of(context).unfocus();
    HapticFeedback.mediumImpact();
    setState(() => _isSaving = true);

    try {
      final user = FirebaseAuth.instance.currentUser;
      final uid = user?.uid ?? 'default';
      final prefs = await SharedPreferences.getInstance();

      final age = _ageCtrl.text.trim();
      final weight = _weightCtrl.text.trim().replaceAll(',', '.');
      final height = _heightCtrl.text.trim().replaceAll(',', '.');
      final apiKey = _apiKeyCtrl.text.trim();
      final orderedDays = AiCoachService.weekDays
          .where((d) => _selectedDays.contains(d))
          .toList();

      final bmi = AiCoachService.calculateBmi(
        weightKg: double.tryParse(weight),
        heightCm: double.tryParse(height),
      );

      await prefs.setString('userAge', age);
      await prefs.setString('age', age);
      await prefs.setString('userGender', _gender);
      await prefs.setString('gender', _gender);
      await prefs.setString('userWeight', weight);
      await prefs.setString('weight', weight);
      await prefs.setString('userHeight', height);
      await prefs.setString('userActivityLevel', _activityLevel);
      await prefs.setString('userGoal', _goal);
      await prefs.setStringList('userTrainingDays', orderedDays);
      if (apiKey.isNotEmpty) {
        await GeminiClient.saveApiKey(apiKey);
      }
      await prefs.setBool('assessment_done_$uid', true);

      if (user != null) {
        await FirebaseFirestore.instance.collection('users').doc(uid).set({
          'age': age,
          'gender': _gender,
          'weight': weight,
          'height': height,
          'bmi':
              bmi != null ? double.parse(bmi.value.toStringAsFixed(1)) : null,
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

    return GestureDetector(
      onTap: () => FocusScope.of(context).unfocus(),
      child: Scaffold(
        backgroundColor: c.bgCanvas,
        body: SafeArea(
          bottom: false,
          child: Column(
            children: [
              // Barra de progresso superior centralizada
              Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 640),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 14, 20, 8),
                    child: Row(
                      children: [
                        if (_step > 0)
                          GymGlassIconButton(
                            tooltip: 'Voltar etapa',
                            icon: LucideIcons.arrowLeft,
                            iconColor: c.textPrimary,
                            onPressed: () {
                              HapticFeedback.selectionClick();
                              setState(() => _step--);
                            },
                          )
                        else
                          const SizedBox(width: 44),
                        const SizedBox(width: 12),
                        Expanded(
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(4),
                            child: LinearProgressIndicator(
                              value: (_step + 1) / 3,
                              minHeight: 5,
                              backgroundColor: c.surfaceElevated,
                              valueColor:
                                  AlwaysStoppedAnimation<Color>(c.accent),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        TextButton(
                          onPressed: _isSaving
                              ? null
                              : () => _finish(generateWeekWithAi: false),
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
                ),
              ),

              // Conteúdo da etapa atual
              Expanded(
                child: SingleChildScrollView(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: const EdgeInsets.fromLTRB(24, 12, 24, 28),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 640),
                      child: _step == 0
                          ? _buildMetricsStep(c, bmi)
                          : _step == 1
                              ? _buildRoutineStep(c)
                              : _buildEncryptedPhotosStep(c),
                    ),
                  ),
                ),
              ),

              // Rodapé Liquid Glass em largura total (sem cortes laterais em desktop/tablet)
              GymGlassBar(
                padding: EdgeInsets.fromLTRB(
                  24,
                  12,
                  24,
                  MediaQuery.of(context).padding.bottom + 16,
                ),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 640),
                    child: _step < 2
                        ? SizedBox(
                            width: double.infinity,
                            child: GymGlassButton(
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
                              icon: LucideIcons.arrowRight,
                              label: 'Continuar',
                            ),
                          )
                        : Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              GymGlassButton(
                                onPressed: _isSaving
                                    ? null
                                    : () => _finish(generateWeekWithAi: true),
                                isLoading: _isSaving,
                                icon: LucideIcons.sparkles,
                                label: _isSaving
                                    ? 'Montando sua semana...'
                                    : 'Gerar semana com IA',
                              ),
                              const SizedBox(height: 10),
                              TextButton(
                                onPressed: _isSaving
                                    ? null
                                    : () => _finish(generateWeekWithAi: false),
                                style: GymButtons.gray(c),
                                child: const Text('Salvar perfil e entrar'),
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
        const SizedBox(height: 20),
        GymSurfaceCard(
          padding: const EdgeInsets.all(18),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildNumberField(
                c,
                _ageCtrl,
                'Idade (anos)',
                LucideIcons.calendar,
              ),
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
              Text('Gênero', style: GymText.footnote(c)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: _genders.map((g) {
                  final selected = _gender == g;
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
                    onSelected: (_) {
                      HapticFeedback.selectionClick();
                      setState(() => _gender = g);
                    },
                  );
                }).toList(),
              ),
              const SizedBox(height: 16),
              Text('Objetivo principal', style: GymText.footnote(c)),
              const SizedBox(height: 8),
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
                    onSelected: (_) {
                      HapticFeedback.selectionClick();
                      setState(() => _goal = g);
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
        const SizedBox(height: 20),
        GymSurfaceCard(
          padding: const EdgeInsets.all(18),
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
                    onTap: () {
                      HapticFeedback.selectionClick();
                      setState(() => _activityLevel = level);
                    },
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
        GymSurfaceCard(
          padding: const EdgeInsets.all(18),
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
                      'Salvas criptografadas localmente (nunca na galeria). Se você ativar o envio abaixo, as fotos são encaminhadas à API do Google Gemini para análise.',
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
                      label: const Text('Câmera'),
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
                                await EncryptedPhotoService.removePhotoById(
                                    p.id);
                                final updated = await EncryptedPhotoService
                                    .loadDecryptedPhotos();
                                if (mounted) {
                                  setState(() {
                                    _photos = updated;
                                    if (updated.isEmpty) _usePhotosInAi = false;
                                  });
                                }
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

        // Exibe o campo da chave Gemini só para contas novas sem chave salva
        if (!_hasSavedApiKey) ...[
          const SizedBox(height: 14),
          GymSurfaceCard(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Chave da API Gemini (Opcional)',
                  style: GymText.headline(c).copyWith(fontSize: 15),
                ),
                const SizedBox(height: 4),
                Text(
                  'Cole agora para gerar sua semana imediatamente, ou configure depois na aba Perfil.',
                  style: GymText.footnote(c),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _apiKeyCtrl,
                  obscureText: _obscureApiKey,
                  style: GymText.callout(c),
                  decoration: InputDecoration(
                    labelText: 'Chave da API Gemini',
                    labelStyle: GymText.footnote(c),
                    prefixIcon: Icon(LucideIcons.key,
                        color: c.textSecondary, size: 20),
                    suffixIcon: IconButton(
                      tooltip:
                          _obscureApiKey ? 'Mostrar chave' : 'Ocultar chave',
                      icon: Icon(
                        _obscureApiKey ? LucideIcons.eye : LucideIcons.eyeOff,
                        color: c.textSecondary,
                        size: 20,
                      ),
                      onPressed: () =>
                          setState(() => _obscureApiKey = !_obscureApiKey),
                    ),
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
              ],
            ),
          ),
        ],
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
