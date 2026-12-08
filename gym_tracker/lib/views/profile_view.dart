import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../services/update_service.dart';
import '../theme/gym_theme.dart';

class ProfileView extends StatefulWidget {
  const ProfileView({super.key});

  @override
  State<ProfileView> createState() => _ProfileViewState();
}

class _ProfileViewState extends State<ProfileView> {
  bool _isLoading = true;
  bool _isSaving = false;
  bool _isCheckingUpdate = false;
  bool _obscureApiKey = true;

  String _userName = 'Atleta';
  String _userEmail = '';
  String _selectedGoal = 'Hipertrofia';

  final TextEditingController _ageCtrl = TextEditingController();
  final TextEditingController _weightCtrl = TextEditingController();
  final TextEditingController _apiKeyCtrl = TextEditingController();

  static const List<String> _goalOptions = [
    'Hipertrofia',
    'Emagrecimento',
    'Força',
    'Resistência',
    'Condicionamento',
  ];

  static const List<Map<String, String>> _appFeatures = [
    {
      'title': 'Treino ativo com persistência e proteção',
      'desc':
          'Auto-save em tempo real das séries, cargas e cronômetro, trava contra deslize acidental e retomada de onde você parou.',
    },
    {
      'title': 'Troca rápida de aparelhos + Catálogo visual',
      'desc':
          'Substitua máquinas ocupadas com sugestões da IA ou navegue por grupo muscular com demonstrações animadas.',
    },
    {
      'title': 'Inteligência Artificial (Gemini)',
      'desc':
          'Geração de treinos personalizados, leitura de fichas por foto/print, dicas de execução e estimativa de gasto calórico.',
    },
    {
      'title': 'Google Health Connect',
      'desc':
          'Sincronização de sessões de musculação com calorias ativas e leitura de passos com filtro inteligente de fonte.',
    },
    {
      'title': 'Progresso e Histórico seguro',
      'desc':
          'Gráfico de volume dos últimos 7 dias, histórico detalhado na nuvem, trava de confirmação ao apagar e botão Desfazer.',
    },
    {
      'title': 'Design adaptativo Liquid Glass e OTA',
      'desc':
          'Modo Claro, Escuro e Sistema, layout responsivo para celular/tablet, exportação em CSV e atualizações OTA pelo GitHub.',
    },
  ];

  static const List<Map<String, dynamic>> _changelog = [
    {
      'version': 'v1.2.0',
      'tag': 'Atual',
      'items': [
        'Barra flutuante e lateral com efeito Liquid Glass real (edge-to-edge sem bloco preto).',
        'Atualizações OTA conectadas diretamente ao GitHub Releases com build automático.',
        'Nova seção "Sobre o aplicativo" com lista completa de funções e histórico de versões.',
      ],
    },
    {
      'version': 'v1.1.0',
      'tag': 'Design & Estabilidade',
      'items': [
        'Novo Design System com suporte a Modo Claro, Escuro e Sistema.',
        'Persistência automática de treino em andamento e resolução de conflito de sessões pausadas.',
        'Catálogo visual por grupo muscular com mini-vídeos animados.',
        'Trava de confirmação ao deslizar no histórico + recuperação por Desfazer.',
        'Filtro por aplicativo no Health Connect para evitar soma duplicada de passos.',
      ],
    },
    {
      'version': 'v1.0.0',
      'tag': 'Base',
      'items': [
        'Planejamento semanal de treinos, cronômetro de treino e temporizador de descanso.',
        'Integração com Firebase Auth, Firestore e Gemini IA.',
      ],
    },
  ];

  @override
  void initState() {
    super.initState();
    _loadProfile();
  }

  @override
  void dispose() {
    _ageCtrl.dispose();
    _weightCtrl.dispose();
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
    String? goal = prefs.getString('userGoal');
    final String apiKey = prefs.getString('apiKey') ?? '';

    if (user != null) {
      try {
        final doc =
            await FirebaseFirestore.instance.collection('users').doc(uid).get();
        if (doc.exists) {
          final data = doc.data()!;
          name ??= data['name']?.toString();
          age ??= data['age']?.toString();
          weight ??= data['weight']?.toString();
          goal ??= data['goal']?.toString();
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
    _selectedGoal = _normalizeGoal(goal);
    _apiKeyCtrl.text = apiKey;

    if (mounted) {
      setState(() => _isLoading = false);
    }
  }

  Future<void> _saveProfile() async {
    if (_isSaving) return;
    HapticFeedback.mediumImpact();
    FocusScope.of(context).unfocus();

    setState(() => _isSaving = true);

    try {
      final user = FirebaseAuth.instance.currentUser;
      final uid = user?.uid ?? 'default';
      final prefs = await SharedPreferences.getInstance();

      final age = _ageCtrl.text.trim();
      final weight = _weightCtrl.text.trim().replaceAll(',', '.');
      final apiKey = _apiKeyCtrl.text.trim();

      await prefs.setString('userAge', age);
      await prefs.setString('age', age);
      await prefs.setString('userWeight', weight);
      await prefs.setString('weight', weight);
      await prefs.setString('userGoal', _selectedGoal);
      await prefs.setString('apiKey', apiKey);

      if (user != null) {
        await FirebaseFirestore.instance.collection('users').doc(uid).set({
          'age': age,
          'weight': weight,
          'goal': _selectedGoal,
          'updatedAt': DateTime.now().toIso8601String(),
        }, SetOptions(merge: true));
      }

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: const Text('Alterações salvas.'),
            backgroundColor: context.gym.signalSuccess,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Não foi possível salvar: $e'),
            backgroundColor: context.gym.signalDestructive,
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _isSaving = false);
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

    if (info == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: const Text(
            'Não foi possível consultar o GitHub agora. Verifique sua conexão.',
          ),
          backgroundColor: context.gym.signalEnergy,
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
                                style: GymText.headline(c)
                                    .copyWith(fontSize: 15),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                feat['desc']!,
                                style: GymText.footnote(c)
                                    .copyWith(height: 1.4),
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
    final user = FirebaseAuth.instance.currentUser;
    final uid = user?.uid ?? 'default';
    final prefs = await SharedPreferences.getInstance();
    final String? historyJson = prefs.getString('workout_history_$uid');

    if (historyJson == null || historyJson.isEmpty) {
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
      final List<dynamic> history = jsonDecode(historyJson);
      final buffer = StringBuffer();
      buffer.writeln('Data,Treino,Calorias(kcal),Exercicio,Serie,Carga(kg),Reps');

      for (final workout in history) {
        if (workout is! Map) continue;
        final date = workout['dateIso']?.toString() ?? '';
        final name =
            (workout['name']?.toString() ?? 'Treino').replaceAll(',', ' ');
        final calories = workout['calories']?.toString() ?? '0';
        final exercises =
            workout['exercises'] is List ? workout['exercises'] as List : [];

        for (final ex in exercises) {
          if (ex is! Map) continue;
          final exName = (ex['name']?.toString() ?? '').replaceAll(',', ' ');
          final sets = ex['sets'] is List ? ex['sets'] as List : [];
          for (int i = 0; i < sets.length; i++) {
            final s = sets[i];
            if (s is Map &&
                (s['isCompleted'] == true || s['isCompleted'] == 'true')) {
              final w = s['weight']?.toString() ?? '0';
              final r = s['reps']?.toString() ?? '0';
              buffer.writeln('$date,$name,$calories,$exName,${i + 1},$w,$r');
            }
          }
        }
      }

      final csv = buffer.toString();
      await Clipboard.setData(ClipboardData(text: csv));

      if (!mounted) return;
      final c = context.gym;

      showDialog(
        context: context,
        builder: (dialogContext) => AlertDialog(
          backgroundColor: c.surfacePrimary,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(22),
            side: BorderSide(color: c.borderSubtle),
          ),
          title: Row(
            children: [
              Icon(LucideIcons.download, color: c.accent, size: 22),
              const SizedBox(width: 10),
              Expanded(
                child:
                    Text('Dados exportados (CSV)', style: GymText.headline(c)),
              ),
            ],
          ),
          content: SizedBox(
            width: 520,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'O CSV já foi copiado para a área de transferência. Cole no Excel, Google Sheets ou em um arquivo .csv:',
                  style: GymText.footnote(c).copyWith(height: 1.4),
                ),
                const SizedBox(height: 12),
                Container(
                  constraints: const BoxConstraints(maxHeight: 200),
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: c.bgCanvas,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: c.borderSubtle),
                  ),
                  child: SingleChildScrollView(
                    child: SelectableText(
                      csv,
                      style: GymTheme.tabular(
                        TextStyle(
                            color: c.textPrimary, fontSize: 12, height: 1.4),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: Text(
                'Fechar',
                style: TextStyle(color: c.accent, fontWeight: FontWeight.w700),
              ),
            ),
          ],
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Erro ao gerar CSV: $e'),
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
      await FirebaseAuth.instance.signOut();
    }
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
                      Container(
                        padding: const EdgeInsets.all(18),
                        decoration: BoxDecoration(
                          color: c.surfacePrimary,
                          borderRadius: BorderRadius.circular(22),
                          border: Border.all(color: c.borderSubtle),
                        ),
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
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: c.surfacePrimary,
                          borderRadius: BorderRadius.circular(22),
                          border: Border.all(color: c.borderSubtle),
                        ),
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

                      // --- MÉTRICAS FÍSICAS ---
                      _buildSectionTitle(c, 'Métricas físicas'),
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.all(18),
                        decoration: BoxDecoration(
                          color: c.surfacePrimary,
                          borderRadius: BorderRadius.circular(22),
                          border: Border.all(color: c.borderSubtle),
                        ),
                        child: Column(
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: _buildTextField(
                                    c,
                                    controller: _ageCtrl,
                                    label: 'Idade (anos)',
                                    icon: LucideIcons.calendar,
                                    keyboardType: TextInputType.number,
                                    tabular: true,
                                  ),
                                ),
                                const SizedBox(width: 12),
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
                                  ),
                                ),
                              ],
                            ),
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

                      // --- INTELIGÊNCIA ARTIFICIAL ---
                      _buildSectionTitle(c, 'Inteligência Artificial'),
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.all(18),
                        decoration: BoxDecoration(
                          color: c.surfacePrimary,
                          borderRadius: BorderRadius.circular(22),
                          border: Border.all(color: c.borderSubtle),
                        ),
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

                      // --- SOBRE O APLICATIVO E ATUALIZAÇÕES OTA ---
                      _buildSectionTitle(c, 'Sobre o aplicativo'),
                      const SizedBox(height: 10),
                      Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: c.surfacePrimary,
                          borderRadius: BorderRadius.circular(22),
                          border: Border.all(color: c.borderSubtle),
                        ),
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
                                      : 'Verificar atualizações (OTA)',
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
                          onPressed: _isSaving ? null : _saveProfile,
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
  }) {
    final textStyle = GymText.callout(c);

    return TextField(
      controller: controller,
      keyboardType: keyboardType,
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