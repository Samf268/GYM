import 'package:share_plus/share_plus.dart';
import 'package:path_provider/path_provider.dart';
import 'package:flutter/foundation.dart';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../services/ai_coach_service.dart';
import '../services/encrypted_photo_service.dart';
import '../services/update_service.dart';
import '../services/health_service.dart';
import '../services/gemini_client.dart';
import '../services/google_auth_service.dart';
import '../services/account_service.dart';
import '../services/workout_history_service.dart';
import '../theme/gym_theme.dart';

typedef ProfileFeature = Map<String, String>;
typedef ChangelogEntry = Map<String, dynamic>;

class ProfileView extends StatefulWidget {
  const ProfileView({super.key});

  @override
  State<ProfileView> createState() => _ProfileViewState();
}

class _ProfileViewState extends State<ProfileView> {
  bool _isLoading = true;
  bool _isSaving = false;
  bool _isGeneratingWeek = false;
  bool _isCheckingUpdate = false;
  bool _obscureApiKey = true;
  bool _usePhotosInAi = false;

  String _userName = 'Atleta';
  String _userEmail = '';
  String _selectedGoal = 'Hipertrofia';
  String _activityLevel = 'Sedentário';
  final Set<String> _trainingDays = {'Seg', 'Qua', 'Sex'};
  List<DecryptedBodyPhoto> _encryptedPhotos = [];

  final TextEditingController _ageCtrl = TextEditingController();
  final TextEditingController _weightCtrl = TextEditingController();
  final TextEditingController _heightCtrl = TextEditingController();
  final TextEditingController _apiKeyCtrl = TextEditingController();

  static const List<String> _goalOptions = [
    'Hipertrofia',
    'Emagrecimento',
    'Força',
    'Resistência',
    'Condicionamento',
  ];

  static const List<ProfileFeature> _appFeatures = [
    {
      'title': 'Planejador Semanal com IA + IMC',
      'desc':
          'Monta toda a sua semana de treinos respeitando seus dias marcados, IMC, nível de sedentarismo e objetivo.',
    },
    {
      'title': 'Avaliação por fotos criptografadas (Opcional)',
      'desc':
          'Fotos armazenadas localmente com criptografia AES-256 e chave no Android Keystore, nunca enviadas para a nuvem.',
    },
    {
      'title': 'Identificação de máquinas por foto',
      'desc':
          'Tire foto de qualquer aparelho no meio do treino para a IA identificar o exercício e adicioná-lo automaticamente.',
    },
    {
      'title': 'Treino ativo com persistência e proteção',
      'desc':
          'Auto-save em tempo real das séries, cargas e cronômetro, trava contra fechamento acidental e retomada imediata.',
    },
    {
      'title': 'Google Health Connect + Progresso',
      'desc':
          'Sincronização de treinos e calorias estimadas por IA, gráfico de volume semanal e histórico seguro com Desfazer.',
    },
    {
      'title': 'Design Liquid Glass e Atualizações OTA',
      'desc':
          'Modo Claro, Escuro e Sistema, cápsula flutuante translúcida, exportação CSV e atualizações OTA via GitHub.',
    },
  ];

  static const List<ChangelogEntry> _changelog = [
    {
      'version': 'v1.4.5',
      'tag': 'Atual',
      'items': [
        'Regras de segurança do Firestore versionadas (firestore.rules) com isolamento estrito por conta.',
        'Exclusão permanente de conta (LGPD) com reautenticação, limpeza no Firestore, fotos cifradas e chaves locais.',
        'Limpeza automática de cache de sessão ao trocar de conta sem apagar históricos offline de outros usuários.',
      ],
    },
    {
      'version': 'v1.4.4',
      'tag': 'Análise & Ferramentas',
      'items': [
        'PRs automáticos, 1RM estimado (Epley), gráfico de progressão por exercício, volume semanal por grupo muscular e streak semanal.',
        'Coach IA enriquecido com seu histórico recente e PRs + validação e retry automático de JSON.',
        'Calculadora de anilhas por lado e guia interativo de RPE/RIR no Progresso e no Treino Ativo.',
        'Exportação real de arquivo .csv pelo compartilhamento nativo do Android.',
      ],
    },
    {
      'version': 'v1.4.3',
      'tag': 'Engenharia & CI',
      'items': [
        'Versão dinâmica via PackageInfo e suíte de testes unitários no CI.',
        'Catálogo de exercícios unificado em fonte única para evitar divergências.',
        'Preferências do Health Connect no Perfil (envio opcional, calorias estimadas e fonte de passos) e restauração de backup do plano semanal.',
      ],
    },
    {
      'version': 'v1.4.0 – v1.4.2',
      'tag': 'Offline-first, Google & Segurança',
      'items': [
        'Login com o Google (Android e Web) e APK release com assinatura fixa + checksum SHA-256.',
        'Histórico offline-first com merge bidirecional por UUID sem perder treinos sem internet.',
        'GeminiClient centralizado com chave protegida no secure storage e modelos atuais.',
        'Fotos corporais com AES-256-GCM em arquivos privados e permissões do Health Connect alinhadas.',
      ],
    },
    {
      'version': 'v1.3.0',
      'tag': 'Coach IA & Visão',
      'items': [
        'Avaliação inicial para novos usuários com cálculo de IMC, nível de atividade e dias da semana.',
        'Planejador semanal completo por IA respeitando exatamente os dias marcados.',
        'Suporte opcional a fotos físicas criptografadas localmente (AES-256) para personalização do treino.',
        'Reconhecimento de máquinas/equipamentos por foto diretamente dentro do treino ativo.',
      ],
    },
    {
      'version': 'v1.2.0',
      'tag': 'Liquid Glass & OTA',
      'items': [
        'Barra flutuante e lateral com efeito Liquid Glass real (edge-to-edge sem bloco preto).',
        'Atualizações OTA conectadas ao GitHub Releases com build automático.',
        'Nova seção "Sobre o aplicativo" com lista completa de funções e histórico de versões.',
      ],
    },
    {
      'version': 'v1.1.0',
      'tag': 'Design & Estabilidade',
      'items': [
        'Novo Design System com suporte a Modo Claro, Escuro e Sistema.',
        'Persistência automática de treino em andamento e resolução de conflito de sessões pausadas.',
        'Catálogo visual por grupo muscular com demonstrações animadas.',
        'Trava de confirmação ao deslizar no histórico + recuperação por Desfazer.',
      ],
    },
  ];

  bool _healthSyncWorkouts = true;
  bool _healthWriteCalories = false;
  String _healthStepsSource = 'auto';
  bool _hasPlanBackup = false;
  bool _isDeletingAccount = false;

  @override
  void initState() {
    super.initState();
    _loadHealthAndBackupPrefs();
    _loadProfile();
  }

  @override
  void dispose() {
    _ageCtrl.dispose();
    _weightCtrl.dispose();
    _heightCtrl.dispose();
    _apiKeyCtrl.dispose();
    super.dispose();
  }

  String _normalizeGoal(String? raw) {
    if (raw == null || raw.trim().isEmpty) return 'Hipertrofia';
    final lower = raw.trim().toLowerCase();
    for (final option in _goalOptions) {
      if (option.toLowerCase() == lower) return option;
    }
    return 'Hipertrofia';
  }

  String _normalizeActivity(String? raw) {
    if (raw == null || raw.trim().isEmpty) return 'Sedentário';
    for (final level in AiCoachService.activityLevels) {
      if (level.toLowerCase() == raw.trim().toLowerCase()) return level;
    }
    return 'Sedentário';
  }

  Future<void> _loadProfile() async {
    final user = FirebaseAuth.instance.currentUser;
    final uid = user?.uid ?? 'default';
    final prefs = await SharedPreferences.getInstance();

    _userEmail = user?.email ?? '';
    String? name = prefs.getString('userName') ??
        prefs.getString('name') ??
        user?.displayName;

    String? age = prefs.getString('userAge') ?? prefs.getString('age');
    String? weight = prefs.getString('userWeight') ?? prefs.getString('weight');
    String? height = prefs.getString('userHeight');
    String? goal = prefs.getString('userGoal');
    String? activity = prefs.getString('userActivityLevel');
    List<String>? savedDays = prefs.getStringList('userTrainingDays');
    final String apiKey = await GeminiClient.getApiKey();

    if (user != null) {
      try {
        final doc =
            await FirebaseFirestore.instance.collection('users').doc(uid).get();
        if (doc.exists) {
          final data = doc.data()!;
          name ??= data['name']?.toString();
          age ??= data['age']?.toString();
          weight ??= data['weight']?.toString();
          height ??= data['height']?.toString();
          goal ??= data['goal']?.toString();
          activity ??= data['activityLevel']?.toString();
          if ((savedDays == null || savedDays.isEmpty) &&
              data['trainingDays'] is List) {
            savedDays = (data['trainingDays'] as List)
                .map((e) => e.toString())
                .toList();
          }
        }
      } catch (e) {
        debugPrint('Erro ao carregar perfil do Firestore: $e');
      }
    }

    _userName = (name != null && name.trim().isNotEmpty)
        ? name.trim()
        : (_userEmail.isNotEmpty ? _userEmail.split('@').first : 'Atleta');

    _ageCtrl.text = age ?? '';
    _weightCtrl.text = weight ?? '';
    _heightCtrl.text = height ?? '';
    _selectedGoal = _normalizeGoal(goal);
    _activityLevel = _normalizeActivity(activity);
    _apiKeyCtrl.text = apiKey;

    if (savedDays != null && savedDays.isNotEmpty) {
      _trainingDays
        ..clear()
        ..addAll(savedDays.where((d) => AiCoachService.weekDays.contains(d)));
    }

    final photos = await EncryptedPhotoService.loadDecryptedPhotos();

    if (mounted) {
      setState(() {
        _encryptedPhotos = photos;
        _usePhotosInAi = photos.isNotEmpty;
        _isLoading = false;
      });
    }
  }

  Future<bool> _saveProfile({bool silent = false}) async {
    if (_isSaving) return false;
    if (!silent) {
      HapticFeedback.mediumImpact();
      FocusScope.of(context).unfocus();
    }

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
          .where((d) => _trainingDays.contains(d))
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
      await prefs.setString('userGoal', _selectedGoal);
      await prefs.setStringList('userTrainingDays', orderedDays);
      await GeminiClient.saveApiKey(apiKey);
      await prefs.setBool('assessment_done_$uid', true);

      if (user != null) {
        await FirebaseFirestore.instance.collection('users').doc(uid).set({
          'age': age,
          'weight': weight,
          'height': height,
          'bmi':
              bmi != null ? double.parse(bmi.value.toStringAsFixed(1)) : null,
          'activityLevel': _activityLevel,
          'goal': _selectedGoal,
          'trainingDays': orderedDays,
          'assessmentDone': true,
          'updatedAt': DateTime.now().toIso8601String(),
        }, SetOptions(merge: true));
      }

      if (!silent && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('Alterações salvas.'),
            backgroundColor: context.gym.signalSuccess,
          ),
        );
      }
      return true;
    } catch (e) {
      if (!silent && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Não foi possível salvar: $e'),
            backgroundColor: context.gym.signalDestructive,
          ),
        );
      }
      return false;
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
      }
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
    final label = 'Foto ${_encryptedPhotos.length + 1}';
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
        _encryptedPhotos = updated;
        _usePhotosInAi = true;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('Foto criptografada (AES-256) salva localmente.'),
          backgroundColor: context.gym.signalSuccess,
        ),
      );
    }
  }

  Future<void> _generateWeeklyPlanWithAi() async {
    if (_isGeneratingWeek) return;

    if (_trainingDays.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text('Marque pelo menos 1 dia de treino na semana.'),
          backgroundColor: context.gym.signalEnergy,
        ),
      );
      return;
    }

    final bool hasExistingPlan = await AiCoachService.hasExistingWorkoutPlan();
    if (hasExistingPlan && mounted) {
      final cDialog = context.gym;
      final bool? confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          backgroundColor: cDialog.surfacePrimary,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
            side: BorderSide(color: cDialog.borderSubtle),
          ),
          title: Text('Substituir semana atual?', style: GymText.headline(cDialog)),
          content: Text(
            'Você já tem treinos cadastrados. Gerar uma nova semana com IA vai substituir sua grade atual (um backup automático será salvo caso queira restaurar depois).',
            style: GymText.subhead(cDialog).copyWith(color: cDialog.textPrimary),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text('Cancelar', style: TextStyle(color: cDialog.textSecondary)),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              style: GymButtons.filled(cDialog),
              child: const Text('Substituir'),
            ),
          ],
        ),
      );
      if (confirmed != true) return;
    }
    if (!mounted) return;

    HapticFeedback.mediumImpact();
    FocusScope.of(context).unfocus();

    await _saveProfile(silent: true);
    if (!mounted) return;

    setState(() => _isGeneratingWeek = true);

    try {
      final orderedDays = AiCoachService.weekDays
          .where((d) => _trainingDays.contains(d))
          .toList();

      final plan = await AiCoachService.generateWeeklyWorkoutPlan(
        age: _ageCtrl.text.trim(),
        weightKg: _weightCtrl.text.trim().replaceAll(',', '.'),
        heightCm: _heightCtrl.text.trim().replaceAll(',', '.'),
        activityLevel: _activityLevel,
        goal: _selectedGoal,
        trainingDays: orderedDays,
        includeEncryptedPhotos: _usePhotosInAi && _encryptedPhotos.isNotEmpty,
      );

      if (!mounted) return;
      if (plan.hadPreviousBackup) {
        setState(() => _hasPlanBackup = true);
      }
      final c = context.gym;

      await showDialog(
        context: context,
        builder: (dialogContext) => AlertDialog(
          backgroundColor: c.surfacePrimary,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
            side: BorderSide(color: c.borderSubtle),
          ),
          title: Row(
            children: [
              Icon(LucideIcons.sparkles, color: c.accent, size: 22),
              const SizedBox(width: 10),
              Expanded(
                child: Text('Semana gerada com IA', style: GymText.title3(c)),
              ),
            ],
          ),
          content: ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 320, maxWidth: 420),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    plan.coachSummary,
                    style: GymText.subhead(c).copyWith(color: c.textPrimary),
                  ),
                  const SizedBox(height: 14),
                  ...orderedDays.map((day) {
                    final title = plan.dayTitles[day] ?? 'Treino de $day';
                    final count = plan.workoutsByDay[day]?.length ?? 0;
                    return Container(
                      margin: const EdgeInsets.only(bottom: 8),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 10),
                      decoration: BoxDecoration(
                        color: c.bgCanvas,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: c.borderSubtle),
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 40,
                            alignment: Alignment.center,
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            decoration: BoxDecoration(
                              color: c.accentSoft,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              day,
                              style: GymText.caption1(c)
                                  .copyWith(color: c.accent),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              title,
                              style:
                                  GymText.headline(c).copyWith(fontSize: 14),
                            ),
                          ),
                          Text(
                            '$count ex.',
                            style: GymTheme.tabular(GymText.caption1(c)),
                          ),
                        ],
                      ),
                    );
                  }),
                ],
              ),
            ),
          ),
          actions: [
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: () => Navigator.pop(dialogContext),
                style: GymButtons.filled(c),
                child: const Text('Ver na aba Treinos'),
              ),
            ),
          ],
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(e.toString().replaceAll('Exception: ', '')),
            backgroundColor: context.gym.signalDestructive,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isGeneratingWeek = false);
      }
    }
  }

  Future<void> _checkManualUpdate() async {
    if (_isCheckingUpdate) return;
    HapticFeedback.selectionClick();
    setState(() => _isCheckingUpdate = true);

    final info = await AppUpdateService.checkForUpdate();

    if (!mounted) return;
    setState(() => _isCheckingUpdate = false);

    if (info == null || info.errorMessage != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            info?.errorMessage ??
                'Não foi possível consultar o GitHub agora. Verifique sua conexão.',
          ),
          backgroundColor: context.gym.signalEnergy,
          duration: const Duration(seconds: 5),
        ),
      );
      return;
    }

    if (info.hasUpdate) {
      await AppUpdateService.showUpdateDialog(context, info);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'GymTracker já está na versão mais recente (v${info.currentVersion}).',
          ),
          backgroundColor: context.gym.signalSuccess,
        ),
      );
    }
  }

  void _showAboutAppSheet() {
    HapticFeedback.selectionClick();
    final c = context.gym;

    showModalBottomSheet(
      context: context,
      backgroundColor: c.surfacePrimary,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (sheetContext) {
        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.78,
          minChildSize: 0.5,
          maxChildSize: 0.94,
          builder: (_, scrollController) {
            return Column(
              children: [
                const SizedBox(height: 12),
                Container(
                  width: 38,
                  height: 4,
                  decoration: BoxDecoration(
                    color: c.textSecondary.withOpacity(0.35),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(22, 16, 14, 12),
                  child: Row(
                    children: [
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: c.accentSoft,
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Icon(LucideIcons.dumbbell,
                            color: c.accent, size: 22),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text('GymTracker', style: GymText.title3(c)),
                            Text(
                              'Versão ${AppUpdateService.currentVersion} • OTA GitHub ativo',
                              style: GymTheme.tabular(GymText.caption1(c)),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'Fechar',
                        icon: Icon(LucideIcons.x, color: c.textSecondary),
                        onPressed: () => Navigator.pop(sheetContext),
                      ),
                    ],
                  ),
                ),
                Divider(color: c.borderSubtle, height: 1),
                Expanded(
                  child: ListView(
                    controller: scrollController,
                    padding: const EdgeInsets.fromLTRB(22, 18, 22, 32),
                    children: [
                      Text('Funções presentes', style: GymText.headline(c)),
                      const SizedBox(height: 12),
                      ..._appFeatures.map((feat) {
                        return Container(
                          margin: const EdgeInsets.only(bottom: 10),
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: c.bgCanvas,
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: c.borderSubtle),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                feat['title']!,
                                style:
                                    GymText.headline(c).copyWith(fontSize: 15),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                feat['desc']!,
                                style:
                                    GymText.footnote(c).copyWith(height: 1.4),
                              ),
                            ],
                          ),
                        );
                      }),
                      const SizedBox(height: 18),
                      Text('Histórico de alterações',
                          style: GymText.headline(c)),
                      const SizedBox(height: 12),
                      ..._changelog.map((release) {
                        final List<dynamic> items =
                            release['items'] as List<dynamic>;
                        return Container(
                          margin: const EdgeInsets.only(bottom: 12),
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: c.bgCanvas,
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(color: c.borderSubtle),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Text(
                                    release['version'].toString(),
                                    style: GymTheme.tabular(
                                      GymText.headline(c)
                                          .copyWith(color: c.accent),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 3,
                                    ),
                                    decoration: BoxDecoration(
                                      color: c.accentSoft,
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Text(
                                      release['tag'].toString(),
                                      style: GymText.caption2(c)
                                          .copyWith(color: c.accent),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 10),
                              ...items.map((line) => Padding(
                                    padding: const EdgeInsets.only(bottom: 6),
                                    child: Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text('•  ',
                                            style: TextStyle(color: c.accent)),
                                        Expanded(
                                          child: Text(
                                            line.toString(),
                                            style: GymText.footnote(c).copyWith(
                                              color: c.textPrimary,
                                              height: 1.35,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  )),
                            ],
                          ),
                        );
                      }),
                    ],
                  ),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Future<void> _exportCsvData() async {
    HapticFeedback.selectionClick();
    final history = await WorkoutHistoryService.loadLocalHistory();

    if (history.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Ainda não há treinos no histórico para exportar.'),
          ),
        );
      }
      return;
    }

    try {
      final buffer = StringBuffer();
      buffer.writeln('Data,Treino,Calorias(kcal),Exercicio,Serie,Carga(kg),Reps');

      for (final workout in history) {
        final date = workout.dateIso;
        final name = workout.name.replaceAll(',', ' ');
        final calories = workout.calories.toString();

        for (final ex in workout.exercises) {
          final exName = ex.name.replaceAll(',', ' ');
          for (int i = 0; i < ex.sets.length; i++) {
            final s = ex.sets[i];
            if (s.isCompleted) {
              buffer.writeln(
                '$date,$name,$calories,$exName,${i + 1},${s.weight},${s.reps}',
              );
            }
          }
        }
      }

      final csv = buffer.toString();

      if (!kIsWeb) {
        final dir = await getTemporaryDirectory();
        final now = DateTime.now();
        final stamp =
            '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}';
        final file = File('${dir.path}/gymtracker_historico_$stamp.csv');
        await file.writeAsString(csv, flush: true);

        await Share.shareXFiles(
          [XFile(file.path, mimeType: 'text/csv')],
          subject: 'Histórico de treinos - GymTracker',
          text: 'Exportação CSV do meu histórico no GymTracker.',
        );
        return;
      }

      await Clipboard.setData(ClipboardData(text: csv));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text(
            'CSV copiado para a área de transferência (modo Web).',
          ),
          backgroundColor: context.gym.signalSuccess,
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Erro ao exportar CSV: $e'),
            backgroundColor: context.gym.signalDestructive,
          ),
        );
      }
    }
  }

  Future<void> _confirmSignOut() async {
    HapticFeedback.selectionClick();
    final c = context.gym;

    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: c.surfacePrimary,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: BorderSide(color: c.borderSubtle),
        ),
        title: Text('Sair da conta?', style: GymText.title3(c)),
        content: Text(
          'Seus treinos salvos na nuvem continuarão disponíveis quando você entrar novamente.',
          style: GymText.subhead(c),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(
              'Cancelar',
              style: TextStyle(
                  color: c.textSecondary, fontWeight: FontWeight.w700),
            ),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            style: GymButtons.destructive(c),
            child: const Text('Sair'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      await GoogleAuthService.signOut();
    }
  }

  Future<void> _confirmDeleteAccount() async {
    if (_isDeletingAccount) return;
    HapticFeedback.mediumImpact();
    final c = context.gym;

    bool removeGeminiKey = false;

    // Etapa 1: Aviso de exclusão irreversível (LGPD)
    final bool? step1Ok = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => StatefulBuilder(
        builder: (ctx, setModalState) => AlertDialog(
          backgroundColor: c.surfacePrimary,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(24),
            side: BorderSide(color: c.signalDestructive.withOpacity(0.45)),
          ),
          title: Row(
            children: [
              Icon(Icons.warning_amber_rounded,
                  color: c.signalDestructive, size: 24),
              const SizedBox(width: 10),
              Expanded(
                child: Text('Excluir conta?', style: GymText.title3(c)),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Esta ação é permanente e irreversível. Serão apagados seu perfil, plano semanal, todo o histórico no Firestore, fotos corporais criptografadas e a chave AES-256 deste aparelho.',
                style: GymText.subhead(c).copyWith(color: c.textPrimary),
              ),
              const SizedBox(height: 12),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                activeColor: c.signalDestructive,
                value: removeGeminiKey,
                onChanged: (v) =>
                    setModalState(() => removeGeminiKey = v ?? false),
                title: Text(
                  'Também remover minha chave da API Gemini deste aparelho',
                  style: GymText.caption1(c).copyWith(color: c.textPrimary),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text(
                'Cancelar',
                style: TextStyle(
                  color: c.textSecondary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              style: GymButtons.destructive(c),
              child: const Text('Continuar'),
            ),
          ],
        ),
      ),
    );

    if (step1Ok != true || !mounted) return;

    // Etapa 2: Confirmação final + senha (se conta por e-mail/senha)
    final bool usesPassword = AccountService.currentUserUsesPassword();
    String confirmWord = '';
    String password = '';
    bool obscurePass = true;

    final bool? step2Ok = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => StatefulBuilder(
        builder: (ctx, setModalState) {
          final bool wordValid = confirmWord.trim().toUpperCase() == 'EXCLUIR';
          final bool passValid = !usesPassword || password.length >= 6;
          final bool canSubmit = wordValid && passValid;

          return AlertDialog(
            backgroundColor: c.surfacePrimary,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(24),
              side: BorderSide(color: c.signalDestructive.withOpacity(0.55)),
            ),
            title: Text('Confirmar exclusão', style: GymText.title3(c)),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    usesPassword
                        ? 'Digite EXCLUIR e informe sua senha atual para reautenticar e apagar a conta.'
                        : 'Digite EXCLUIR abaixo. Em seguida, o login do Google será solicitado para confirmar sua identidade.',
                    style: GymText.subhead(c),
                  ),
                  const SizedBox(height: 14),
                  TextField(
                    textCapitalization: TextCapitalization.characters,
                    onChanged: (v) => setModalState(() => confirmWord = v),
                    style: GymText.callout(c),
                    decoration: InputDecoration(
                      labelText: 'Digite EXCLUIR',
                      labelStyle: GymText.footnote(c),
                      filled: true,
                      fillColor: c.bgCanvas,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                        borderSide: BorderSide(color: c.borderSubtle),
                      ),
                    ),
                  ),
                  if (usesPassword) ...[
                    const SizedBox(height: 12),
                    TextField(
                      obscureText: obscurePass,
                      onChanged: (v) => setModalState(() => password = v),
                      style: GymText.callout(c),
                      decoration: InputDecoration(
                        labelText: 'Senha atual',
                        labelStyle: GymText.footnote(c),
                        filled: true,
                        fillColor: c.bgCanvas,
                        suffixIcon: IconButton(
                          icon: Icon(
                            obscurePass ? LucideIcons.eye : LucideIcons.eyeOff,
                            color: c.textSecondary,
                            size: 18,
                          ),
                          onPressed: () =>
                              setModalState(() => obscurePass = !obscurePass),
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: BorderSide(color: c.borderSubtle),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext, false),
                child: Text(
                  'Voltar',
                  style: TextStyle(
                    color: c.textSecondary,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              ElevatedButton(
                onPressed:
                    canSubmit ? () => Navigator.pop(dialogContext, true) : null,
                style: GymButtons.destructive(c),
                child: const Text('Excluir definitivamente'),
              ),
            ],
          );
        },
      ),
    );

    if (step2Ok != true || !mounted) return;

    setState(() => _isDeletingAccount = true);
    try {
      final deleted = await AccountService.deleteAccount(
        password: usesPassword ? password : null,
        clearGeminiApiKey: removeGeminiKey,
      );

      if (!mounted) return;
      if (deleted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('Conta e dados excluídos com sucesso.'),
            backgroundColor: c.signalSuccess,
          ),
        );
      }
    } on FirebaseAuthException catch (e) {
      if (!mounted) return;
      String msg = 'Não foi possível excluir a conta.';
      if (e.code == 'wrong-password' || e.code == 'invalid-credential') {
        msg = 'Senha incorreta. Nenhum dado foi apagado.';
      } else if (e.code == 'requires-recent-login') {
        msg = 'Faça login novamente e tente excluir a conta em seguida.';
      } else if (e.code == 'network-request-failed') {
        msg = 'Sem conexão com a internet para concluir a exclusão.';
      } else if ((e.message ?? '').isNotEmpty) {
        msg = e.message!;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(msg), backgroundColor: c.signalDestructive),
      );
    } on PlatformException catch (e) {
      if (!mounted) return;
      if (e.code != 'sign_in_canceled' && e.code != 'canceled') {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              e.message ?? 'Erro ao validar identidade com o Google.',
            ),
            backgroundColor: c.signalDestructive,
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e.toString().replaceAll('Exception: ', '')),
          backgroundColor: c.signalDestructive,
        ),
      );
    } finally {
      if (mounted) setState(() => _isDeletingAccount = false);
    }
  }


  Future<void> _loadHealthAndBackupPrefs() async {
    final syncEnabled = await HealthService.isWorkoutSyncEnabled();
    final caloriesEnabled = await HealthService.isEstimatedCaloriesEnabled();
    final stepsSource = await HealthService.getPreferredStepsSource();
    final hasBackup = await AiCoachService.hasBackupPlan();
    if (!mounted) return;
    setState(() {
      _healthSyncWorkouts = syncEnabled;
      _healthWriteCalories = caloriesEnabled;
      _healthStepsSource = stepsSource;
      _hasPlanBackup = hasBackup;
    });
  }

  Future<void> _restorePreviousPlan() async {
    final c = context.gym;
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: c.surfacePrimary,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(24),
          side: BorderSide(color: c.borderSubtle),
        ),
        title: Text('Restaurar semana anterior?', style: GymText.headline(c)),
        content: Text(
          'Sua grade atual será substituída pelo plano salvo automaticamente antes da última geração por IA.',
          style: GymText.subhead(c).copyWith(color: c.textPrimary),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text('Cancelar', style: TextStyle(color: c.textSecondary)),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            style: GymButtons.filled(c),
            child: const Text('Restaurar'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;

    final restored = await AiCoachService.restorePreviousWeeklyPlan();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          restored
              ? 'Plano semanal anterior restaurado com sucesso.'
              : 'Nenhum backup disponível para restaurar.',
        ),
        backgroundColor: restored ? c.signalSuccess : c.signalEnergy,
      ),
    );
  }

  Widget _buildHealthConnectCard(GymColors c) {
    return GymSurfaceCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            activeColor: c.accent,
            title: Text(
              'Enviar treinos ao Health Connect',
              style: GymText.callout(c).copyWith(fontWeight: FontWeight.w600),
            ),
            subtitle: Text(
              'Grava a sessão de musculação ao concluir um treino.',
              style: GymText.caption1(c),
            ),
            value: _healthSyncWorkouts,
            onChanged: (val) async {
              HapticFeedback.selectionClick();
              await HealthService.setWorkoutSyncEnabled(val);
              if (mounted) setState(() => _healthSyncWorkouts = val);
            },
          ),
          Divider(color: c.borderSubtle, height: 16),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            activeColor: c.accent,
            title: Text(
              'Incluir calorias estimadas por IA',
              style: GymText.callout(c).copyWith(fontWeight: FontWeight.w600),
            ),
            subtitle: Text(
              'Opcional: mantém desativado para não misturar estimativas com medições reais.',
              style: GymText.caption1(c),
            ),
            value: _healthWriteCalories,
            onChanged: _healthSyncWorkouts
                ? (val) async {
                    HapticFeedback.selectionClick();
                    await HealthService.setEstimatedCaloriesEnabled(val);
                    if (mounted) setState(() => _healthWriteCalories = val);
                  }
                : null,
          ),
          Divider(color: c.borderSubtle, height: 16),
          const SizedBox(height: 4),
          Text(
            'Fonte preferida de passos',
            style: GymText.caption1(c).copyWith(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            value: _healthStepsSource,
            dropdownColor: c.surfaceElevated,
            style: GymText.callout(c),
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
            items: HealthService.stepsSourceLabels.entries
                .map(
                  (e) => DropdownMenuItem<String>(
                    value: e.key,
                    child: Text(e.value),
                  ),
                )
                .toList(),
            onChanged: (val) async {
              if (val == null) return;
              HapticFeedback.selectionClick();
              await HealthService.setPreferredStepsSource(val);
              if (mounted) setState(() => _healthStepsSource = val);
            },
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: () async {
                HapticFeedback.selectionClick();
                final ok = await HealthService.requestPermissions();
                if (!mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text(
                      ok
                          ? 'Permissões do Health Connect verificadas.'
                          : 'Health Connect não autorizado neste dispositivo.',
                    ),
                    backgroundColor: ok ? c.signalSuccess : c.signalEnergy,
                  ),
                );
              },
              icon: Icon(LucideIcons.heartPulse, size: 18, color: c.accent),
              label: Text(
                'Verificar permissões do Health Connect',
                style: TextStyle(color: c.accent, fontWeight: FontWeight.w600),
              ),
              style: OutlinedButton.styleFrom(
                side: BorderSide(color: c.borderSubtle),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                padding: const EdgeInsets.symmetric(vertical: 12),
              ),
            ),
          ),
        ],
      ),
    );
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

    final bmi = AiCoachService.calculateBmi(
      weightKg: double.tryParse(_weightCtrl.text.replaceAll(',', '.')),
      heightCm: double.tryParse(_heightCtrl.text.replaceAll(',', '.')),
    );

    return Scaffold(
      backgroundColor: c.bgCanvas,
      body: SafeArea(
        bottom: false,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final bool isWide = constraints.maxWidth >= 720;
            final double horizontalPad = isWide ? 32 : 20;

            return SingleChildScrollView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: EdgeInsets.fromLTRB(
                horizontalPad,
                20,
                horizontalPad,
                isWide ? 36 : 120,
              ),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 760),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Perfil', style: GymText.title1(c)),
                      const SizedBox(height: 16),

                      // Card de Identidade
                      GymSurfaceCard(
                        padding: const EdgeInsets.all(18),
                        child: Row(
                          children: [
                            Container(
                              width: 52,
                              height: 52,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: c.accentSoft,
                                shape: BoxShape.circle,
                              ),
                              child: Text(
                                _userName.isNotEmpty
                                    ? _userName[0].toUpperCase()
                                    : 'A',
                                style: TextStyle(
                                  color: c.accent,
                                  fontSize: 22,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(_userName, style: GymText.headline(c)),
                                  if (_userEmail.isNotEmpty) ...[
                                    const SizedBox(height: 2),
                                    Text(
                                      _userEmail,
                                      style: GymText.footnote(c),
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),

                      const SizedBox(height: 24),

                      // --- APARÊNCIA ---
                      _buildSectionTitle(c, 'Aparência'),
                      const SizedBox(height: 10),
                      GymSurfaceCard(
                        width: double.infinity,
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Tema do aplicativo',
                              style: GymText.headline(c).copyWith(fontSize: 15),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Segue o aparelho por padrão ou fixa o modo Claro/Escuro.',
                              style: GymText.footnote(c),
                            ),
                            const SizedBox(height: 14),
                            ValueListenableBuilder<ThemeMode>(
                              valueListenable: GymThemeController.themeMode,
                              builder: (context, activeMode, _) {
                                return Container(
                                  padding: const EdgeInsets.all(4),
                                  decoration: BoxDecoration(
                                    color: c.bgCanvas,
                                    borderRadius: BorderRadius.circular(24),
                                    border: Border.all(color: c.borderSubtle),
                                  ),
                                  child: Row(
                                    children: [
                                      _buildThemeSegment(
                                        c,
                                        label: 'Sistema',
                                        icon: Icons.brightness_auto_rounded,
                                        selected: activeMode == ThemeMode.system,
                                        onTap: () {
                                          HapticFeedback.selectionClick();
                                          GymThemeController.setThemeMode(
                                              ThemeMode.system);
                                        },
                                      ),
                                      _buildThemeSegment(
                                        c,
                                        label: 'Claro',
                                        icon: Icons.light_mode_rounded,
                                        selected: activeMode == ThemeMode.light,
                                        onTap: () {
                                          HapticFeedback.selectionClick();
                                          GymThemeController.setThemeMode(
                                              ThemeMode.light);
                                        },
                                      ),
                                      _buildThemeSegment(
                                        c,
                                        label: 'Escuro',
                                        icon: Icons.dark_mode_rounded,
                                        selected: activeMode == ThemeMode.dark,
                                        onTap: () {
                                          HapticFeedback.selectionClick();
                                          GymThemeController.setThemeMode(
                                              ThemeMode.dark);
                                        },
                                      ),
                                    ],
                                  ),
                                );
                              },
                            ),
                          ],
                        ),
                      ),

                      const SizedBox(height: 24),

                      // --- MÉTRICAS FÍSICAS E IMC ---
                      _buildSectionTitle(c, 'Métricas físicas e IMC'),
                      const SizedBox(height: 10),
                      GymSurfaceCard(
                        padding: const EdgeInsets.all(18),
                        child: Column(
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: _buildTextField(
                                    c,
                                    controller: _ageCtrl,
                                    label: 'Idade',
                                    icon: LucideIcons.calendar,
                                    keyboardType: TextInputType.number,
                                    tabular: true,
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: _buildTextField(
                                    c,
                                    controller: _weightCtrl,
                                    label: 'Peso (kg)',
                                    icon: LucideIcons.scale,
                                    keyboardType:
                                        const TextInputType.numberWithOptions(
                                            decimal: true),
                                    tabular: true,
                                    onChanged: (_) => setState(() {}),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            _buildTextField(
                              c,
                              controller: _heightCtrl,
                              label: 'Altura (cm) — ex: 175',
                              icon: Icons.straighten_rounded,
                              keyboardType: TextInputType.number,
                              tabular: true,
                              onChanged: (_) => setState(() {}),
                            ),
                            if (bmi != null) ...[
                              const SizedBox(height: 12),
                              Container(
                                width: double.infinity,
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 14, vertical: 12),
                                decoration: BoxDecoration(
                                  color: c.accentSoft,
                                  borderRadius: BorderRadius.circular(14),
                                ),
                                child: Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Text('IMC calculado',
                                        style: GymText.footnote(c)),
                                    Text(
                                      '${bmi.value.toStringAsFixed(1)} • ${bmi.category}',
                                      style: GymTheme.tabular(
                                        GymText.headline(c).copyWith(
                                          fontSize: 14,
                                          color: c.accent,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                            const SizedBox(height: 14),
                            DropdownButtonFormField<String>(
                              value: _selectedGoal,
                              dropdownColor: c.surfacePrimary,
                              icon: Icon(Icons.keyboard_arrow_down_rounded,
                                  color: c.textSecondary),
                              style: GymText.callout(c),
                              decoration: InputDecoration(
                                labelText: 'Objetivo principal',
                                labelStyle: GymText.footnote(c),
                                prefixIcon: Icon(LucideIcons.target,
                                    color: c.accent, size: 20),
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
                              items: _goalOptions
                                  .map((g) => DropdownMenuItem(
                                        value: g,
                                        child: Text(g),
                                      ))
                                  .toList(),
                              onChanged: (val) {
                                if (val != null) {
                                  setState(() => _selectedGoal = val);
                                }
                              },
                            ),
                          ],
                        ),
                      ),

                      const SizedBox(height: 24),

                      // --- ROTINA SEMANAL, FOTOS CRIPTOGRAFADAS E IA ---
                      _buildSectionTitle(c, 'Rotina semanal e avaliação IA'),
                      const SizedBox(height: 10),
                      GymSurfaceCard(
                        padding: const EdgeInsets.all(18),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            DropdownButtonFormField<String>(
                              value: _activityLevel,
                              dropdownColor: c.surfacePrimary,
                              icon: Icon(Icons.keyboard_arrow_down_rounded,
                                  color: c.textSecondary),
                              style: GymText.callout(c),
                              decoration: InputDecoration(
                                labelText: 'Nível de atividade física',
                                labelStyle: GymText.footnote(c),
                                prefixIcon: Icon(LucideIcons.activity,
                                    color: c.accent, size: 20),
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
                              items: AiCoachService.activityLevels
                                  .map((lvl) => DropdownMenuItem(
                                        value: lvl,
                                        child: Text(lvl),
                                      ))
                                  .toList(),
                              onChanged: (val) {
                                if (val != null) {
                                  setState(() => _activityLevel = val);
                                }
                              },
                            ),
                            const SizedBox(height: 18),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  'Dias que você vai à academia',
                                  style: GymText.headline(c)
                                      .copyWith(fontSize: 15),
                                ),
                                Text(
                                  '${_trainingDays.length}x / sem',
                                  style: GymTheme.tabular(
                                    GymText.caption1(c)
                                        .copyWith(color: c.accent),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: AiCoachService.weekDays.map((day) {
                                final selected = _trainingDays.contains(day);
                                return FilterChip(
                                  label: Text(
                                    day,
                                    style: TextStyle(
                                      color:
                                          selected ? c.onAccent : c.textPrimary,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  selected: selected,
                                  showCheckmark: false,
                                  selectedColor: c.accent,
                                  backgroundColor: c.bgCanvas,
                                  side: BorderSide(
                                    color: selected ? c.accent : c.borderSubtle,
                                  ),
                                  shape: const StadiumBorder(),
                                  onSelected: (val) {
                                    HapticFeedback.selectionClick();
                                    setState(() {
                                      if (val) {
                                        _trainingDays.add(day);
                                      } else {
                                        _trainingDays.remove(day);
                                      }
                                    });
                                  },
                                );
                              }).toList(),
                            ),
                            const SizedBox(height: 18),
                            Divider(color: c.borderSubtle, height: 1),
                            const SizedBox(height: 16),

                            // Fotos físicas criptografadas (opcional)
                            Row(
                              children: [
                                Icon(LucideIcons.shieldCheck,
                                    color: c.signalSuccess, size: 19),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    'Fotos físicas criptografadas (Opcional)',
                                    style: GymText.headline(c)
                                        .copyWith(fontSize: 14),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Criptografadas localmente no aparelho. Só são enviadas à API do Google Gemini quando você ativa o uso na geração da semana (sujeito aos termos da sua chave Gemini).',
                              style: GymText.footnote(c).copyWith(height: 1.35),
                            ),
                            const SizedBox(height: 12),
                            Row(
                              children: [
                                Expanded(
                                  child: TextButton.icon(
                                    onPressed: () =>
                                        _pickEncryptedPhoto(ImageSource.camera),
                                    icon:
                                        const Icon(LucideIcons.camera, size: 17),
                                    label: const Text('Câmera'),
                                    style: GymButtons.gray(c),
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: TextButton.icon(
                                    onPressed: () => _pickEncryptedPhoto(
                                        ImageSource.gallery),
                                    icon:
                                        const Icon(LucideIcons.image, size: 17),
                                    label: const Text('Galeria'),
                                    style: GymButtons.gray(c),
                                  ),
                                ),
                              ],
                            ),

                            if (_encryptedPhotos.isNotEmpty) ...[
                              const SizedBox(height: 14),
                              SizedBox(
                                height: 96,
                                child: ListView.separated(
                                  scrollDirection: Axis.horizontal,
                                  itemCount: _encryptedPhotos.length,
                                  separatorBuilder: (_, __) =>
                                      const SizedBox(width: 10),
                                  itemBuilder: (_, i) {
                                    final p = _encryptedPhotos[i];
                                    return Stack(
                                      children: [
                                        ClipRRect(
                                          borderRadius:
                                              BorderRadius.circular(14),
                                          child: Image.memory(
                                            p.bytes,
                                            width: 82,
                                            height: 96,
                                            fit: BoxFit.cover,
                                          ),
                                        ),
                                        Positioned(
                                          top: 4,
                                          right: 4,
                                          child: GestureDetector(
                                            onTap: () async {
                                              await EncryptedPhotoService
                                                  .removePhotoById(p.id);
                                              final updated =
                                                  await EncryptedPhotoService
                                                      .loadDecryptedPhotos();
                                              if (mounted) {
                                                setState(() {
                                                  _encryptedPhotos = updated;
                                                  if (updated.isEmpty) {
                                                    _usePhotosInAi = false;
                                                  }
                                                });
                                              }
                                            },
                                            child: Container(
                                              width: 24,
                                              height: 24,
                                              decoration: BoxDecoration(
                                                color: Colors.black
                                                    .withOpacity(0.68),
                                                shape: BoxShape.circle,
                                              ),
                                              child: const Icon(
                                                LucideIcons.x,
                                                color: Colors.white,
                                                size: 13,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ],
                                    );
                                  },
                                ),
                              ),
                              const SizedBox(height: 8),
                              SwitchListTile.adaptive(
                                contentPadding: EdgeInsets.zero,
                                title: Text(
                                  'Usar fotos criptografadas na análise da IA',
                                  style: GymText.footnote(c)
                                      .copyWith(color: c.textPrimary),
                                ),
                                value: _usePhotosInAi,
                                onChanged: (val) =>
                                    setState(() => _usePhotosInAi = val),
                              ),
                            ],

                            const SizedBox(height: 14),
                            SizedBox(
                              width: double.infinity,
                              child: ElevatedButton.icon(
                                onPressed: _isGeneratingWeek
                                    ? null
                                    : _generateWeeklyPlanWithAi,
                                icon: _isGeneratingWeek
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
                                  _isGeneratingWeek
                                      ? 'Planejando sua semana...'
                                      : 'Gerar semana com IA',
                                ),
                                style: GymButtons.filled(c),
                              ),
                            ),
                            if (_hasPlanBackup) ...[
                              const SizedBox(height: 10),
                              SizedBox(
                                width: double.infinity,
                                child: TextButton.icon(
                                  onPressed: _isGeneratingWeek
                                      ? null
                                      : _restorePreviousPlan,
                                  icon: Icon(LucideIcons.rotateCcw,
                                      size: 16, color: c.textSecondary),
                                  label: Text(
                                    'Restaurar semana anterior (backup)',
                                    style: TextStyle(
                                      color: c.textSecondary,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),

                      const SizedBox(height: 24),

                      // --- INTELIGÊNCIA ARTIFICIAL ---
                      _buildSectionTitle(c, 'Inteligência Artificial'),
                      const SizedBox(height: 10),
                      GymSurfaceCard(
                        padding: const EdgeInsets.all(18),
                        child: TextField(
                          controller: _apiKeyCtrl,
                          obscureText: _obscureApiKey,
                          style: GymText.callout(c),
                          decoration: InputDecoration(
                            labelText: 'Chave da API Gemini',
                            labelStyle: GymText.footnote(c),
                            prefixIcon: Icon(LucideIcons.key,
                                color: c.textSecondary, size: 20),
                            suffixIcon: IconButton(
                              tooltip: _obscureApiKey
                                  ? 'Mostrar chave'
                                  : 'Ocultar chave',
                              icon: Icon(
                                _obscureApiKey
                                    ? LucideIcons.eye
                                    : LucideIcons.eyeOff,
                                color: c.textSecondary,
                                size: 20,
                              ),
                              onPressed: () {
                                setState(
                                    () => _obscureApiKey = !_obscureApiKey);
                              },
                            ),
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

                      const SizedBox(height: 24),

                      // --- HEALTH CONNECT ---
                      _buildSectionTitle(c, 'Health Connect'),
                      const SizedBox(height: 10),
                      _buildHealthConnectCard(c),

                      const SizedBox(height: 24),

                      // --- SOBRE O APLICATIVO E OTA ---
                      _buildSectionTitle(c, 'Sobre o aplicativo'),
                      const SizedBox(height: 10),
                      GymSurfaceCard(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          children: [
                            ListTile(
                              contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 4, vertical: 2),
                              leading: Container(
                                width: 42,
                                height: 42,
                                decoration: BoxDecoration(
                                  color: c.accentSoft,
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: Icon(LucideIcons.info,
                                    color: c.accent, size: 20),
                              ),
                              title: Text(
                                'Sobre o GymTracker',
                                style:
                                    GymText.headline(c).copyWith(fontSize: 15),
                              ),
                              subtitle: Text(
                                'Versão ${AppUpdateService.currentVersion} • Funções e novidades',
                                style: GymTheme.tabular(GymText.footnote(c)),
                              ),
                              trailing: Icon(
                                LucideIcons.chevronRight,
                                color: c.textSecondary,
                                size: 20,
                              ),
                              onTap: _showAboutAppSheet,
                            ),
                            Divider(color: c.borderSubtle, height: 16),
                            SizedBox(
                              width: double.infinity,
                              child: TextButton.icon(
                                onPressed: _isCheckingUpdate
                                    ? null
                                    : _checkManualUpdate,
                                icon: _isCheckingUpdate
                                    ? SizedBox(
                                        width: 16,
                                        height: 16,
                                        child: CircularProgressIndicator(
                                          color: c.accent,
                                          strokeWidth: 2,
                                        ),
                                      )
                                    : const Icon(LucideIcons.refreshCw,
                                        size: 17),
                                label: Text(
                                  _isCheckingUpdate
                                      ? 'Verificando no GitHub...'
                                      : 'Verificar atualizações',
                                ),
                                style: GymButtons.tinted(c),
                              ),
                            ),
                          ],
                        ),
                      ),

                      const SizedBox(height: 24),

                      // --- AÇÕES PRINCIPAIS ---
                      SizedBox(
                        width: double.infinity,
                        child: ElevatedButton(
                          onPressed: _isSaving ? null : () => _saveProfile(),
                          style: GymButtons.filled(c),
                          child: _isSaving
                              ? SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(
                                    color: c.onAccent,
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Text('Salvar alterações'),
                        ),
                      ),

                      const SizedBox(height: 12),

                      Row(
                        children: [
                          Expanded(
                            child: TextButton.icon(
                              onPressed: _exportCsvData,
                              icon: const Icon(LucideIcons.download, size: 17),
                              label: const Text('Exportar CSV'),
                              style: GymButtons.gray(c),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: _confirmSignOut,
                              icon: Icon(LucideIcons.logOut,
                                  color: c.signalDestructive, size: 17),
                              label: Text(
                                'Sair da conta',
                                style: TextStyle(
                                  color: c.signalDestructive,
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              style: OutlinedButton.styleFrom(
                                minimumSize: const Size(44, 48),
                                backgroundColor: c.surfacePrimary,
                                side: BorderSide(
                                  color: c.signalDestructive.withOpacity(0.45),
                                ),
                                shape: const StadiumBorder(),
                              ),
                            ),
                          ),
                        ],
                      ),

                      const SizedBox(height: 10),
                      Center(
                        child: TextButton.icon(
                          onPressed:
                              _isDeletingAccount ? null : _confirmDeleteAccount,
                          icon: _isDeletingAccount
                              ? SizedBox(
                                  width: 14,
                                  height: 14,
                                  child: CircularProgressIndicator(
                                    color: c.signalDestructive,
                                    strokeWidth: 2,
                                  ),
                                )
                              : Icon(
                                  LucideIcons.trash2,
                                  size: 15,
                                  color: c.signalDestructive.withOpacity(0.85),
                                ),
                          label: Text(
                            _isDeletingAccount
                                ? 'Excluindo conta...'
                                : 'Excluir conta permanentemente',
                            style: TextStyle(
                              color: c.signalDestructive.withOpacity(0.85),
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildSectionTitle(GymColors c, String title) {
    return Padding(
      padding: const EdgeInsets.only(left: 4),
      child: Text(title, style: GymText.footnote(c)),
    );
  }

  Widget _buildThemeSegment(
    GymColors c, {
    required String label,
    required IconData icon,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return Expanded(
      child: Semantics(
        button: true,
        selected: selected,
        label: 'Tema $label',
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            height: 42,
            decoration: BoxDecoration(
              color: selected ? c.surfacePrimary : Colors.transparent,
              borderRadius: BorderRadius.circular(20),
              border: selected ? Border.all(color: c.borderSubtle) : null,
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  icon,
                  size: 16,
                  color: selected ? c.accent : c.textSecondary,
                ),
                const SizedBox(width: 6),
                Text(
                  label,
                  style: TextStyle(
                    color: selected ? c.textPrimary : c.textSecondary,
                    fontSize: 13,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTextField(
    GymColors c, {
    required TextEditingController controller,
    required String label,
    required IconData icon,
    TextInputType? keyboardType,
    bool tabular = false,
    ValueChanged<String>? onChanged,
  }) {
    final textStyle = GymText.callout(c);

    return TextField(
      controller: controller,
      keyboardType: keyboardType,
      onChanged: onChanged,
      style: tabular ? GymTheme.tabular(textStyle) : textStyle,
      decoration: InputDecoration(
        labelText: label,
        labelStyle: GymText.footnote(c),
        prefixIcon: Icon(icon, color: c.textSecondary, size: 20),
        filled: true,
        fillColor: c.bgCanvas,
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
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
