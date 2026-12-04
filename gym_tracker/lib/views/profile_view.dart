import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../theme/gym_theme.dart';

class ProfileView extends StatefulWidget {
  const ProfileView({super.key});

  @override
  State<ProfileView> createState() => _ProfileViewState();
}

class _ProfileViewState extends State<ProfileView> {
  bool _isLoading = true;
  bool _isSaving = false;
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
            backgroundColor: context.gym.accent,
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
        final name = (workout['name']?.toString() ?? 'Treino').replaceAll(',', ' ');
        final calories = workout['calories']?.toString() ?? '0';
        final exercises = workout['exercises'] is List ? workout['exercises'] as List : [];

        for (final ex in exercises) {
          if (ex is! Map) continue;
          final exName = (ex['name']?.toString() ?? '').replaceAll(',', ' ');
          final sets = ex['sets'] is List ? ex['sets'] as List : [];
          for (int i = 0; i < sets.length; i++) {
            final s = sets[i];
            if (s is Map && (s['isCompleted'] == true || s['isCompleted'] == 'true')) {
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
                child: Text(
                  'Dados exportados (CSV)',
                  style: TextStyle(
                    color: c.textPrimary,
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                  ),
                ),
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
                  style: TextStyle(color: c.textSecondary, fontSize: 13, height: 1.4),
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
                        TextStyle(color: c.textPrimary, fontSize: 12, height: 1.4),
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
        title: Text(
          'Sair da conta?',
          style: TextStyle(
            color: c.textPrimary,
            fontSize: 18,
            fontWeight: FontWeight.w800,
          ),
        ),
        content: Text(
          'Seus treinos salvos na nuvem continuarão disponíveis quando você entrar novamente.',
          style: TextStyle(color: c.textSecondary, fontSize: 14, height: 1.4),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(
              'Cancelar',
              style: TextStyle(color: c.textSecondary, fontWeight: FontWeight.w700),
            ),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            style: ElevatedButton.styleFrom(
              backgroundColor: c.signalDestructive,
              foregroundColor: Colors.white,
              elevation: 0,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            ),
            child: const Text('Sair', style: TextStyle(fontWeight: FontWeight.w700)),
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
        child: LayoutBuilder(
          builder: (context, constraints) {
            final bool isWide = constraints.maxWidth >= 720;
            final double horizontalPad = isWide ? 32 : 20;

            return SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(horizontalPad, 20, horizontalPad, 36),
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 760),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // --- CABEÇALHO DO PERFIL ---
                      Text(
                        'Perfil',
                        style: TextStyle(
                          color: c.textPrimary,
                          fontSize: 28,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.7,
                        ),
                      ),
                      const SizedBox(height: 16),

                      // Card de Identidade do Usuário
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
                                  Text(
                                    _userName,
                                    style: TextStyle(
                                      color: c.textPrimary,
                                      fontSize: 18,
                                      fontWeight: FontWeight.w800,
                                    ),
                                  ),
                                  if (_userEmail.isNotEmpty) ...[
                                    const SizedBox(height: 2),
                                    Text(
                                      _userEmail,
                                      style: TextStyle(
                                        color: c.textSecondary,
                                        fontSize: 14,
                                      ),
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

                      // --- APARÊNCIA (SELETOR DE TEMA) ---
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
                              style: TextStyle(
                                color: c.textPrimary,
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              'Por padrão segue a configuração do aparelho, mas você pode fixar o modo claro ou escuro.',
                              style: TextStyle(
                                color: c.textSecondary,
                                fontSize: 13,
                                height: 1.35,
                              ),
                            ),
                            const SizedBox(height: 14),
                            ValueListenableBuilder<ThemeMode>(
                              valueListenable: GymThemeController.themeMode,
                              builder: (context, activeMode, _) {
                                return Container(
                                  padding: const EdgeInsets.all(4),
                                  decoration: BoxDecoration(
                                    color: c.bgCanvas,
                                    borderRadius: BorderRadius.circular(14),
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
                              style: TextStyle(
                                color: c.textPrimary,
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                              ),
                              decoration: InputDecoration(
                                labelText: 'Objetivo principal',
                                labelStyle: TextStyle(
                                    color: c.textSecondary, fontSize: 13),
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
                                  .map(
                                    (g) => DropdownMenuItem(
                                      value: g,
                                      child: Text(g),
                                    ),
                                  )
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
                          style: TextStyle(
                            color: c.textPrimary,
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                          decoration: InputDecoration(
                            labelText: 'Chave da API Gemini',
                            labelStyle:
                                TextStyle(color: c.textSecondary, fontSize: 13),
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

                      // --- AÇÕES PRINCIPAIS ---
                      SizedBox(
                        width: double.infinity,
                        height: 50,
                        child: ElevatedButton(
                          onPressed: _isSaving ? null : _saveProfile,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: c.accent,
                            foregroundColor: c.onAccent,
                            elevation: 0,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          child: _isSaving
                              ? SizedBox(
                                  width: 20,
                                  height: 20,
                                  child: CircularProgressIndicator(
                                    color: c.onAccent,
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Text(
                                  'Salvar alterações',
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                        ),
                      ),

                      const SizedBox(height: 12),

                      Row(
                        children: [
                          Expanded(
                            child: SizedBox(
                              height: 48,
                              child: OutlinedButton.icon(
                                onPressed: _exportCsvData,
                                icon: Icon(LucideIcons.download,
                                    color: c.textPrimary, size: 18),
                                label: Text(
                                  'Exportar CSV',
                                  style: TextStyle(
                                    color: c.textPrimary,
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                style: OutlinedButton.styleFrom(
                                  backgroundColor: c.surfacePrimary,
                                  side: BorderSide(color: c.borderSubtle),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: SizedBox(
                              height: 48,
                              child: OutlinedButton.icon(
                                onPressed: _confirmSignOut,
                                icon: Icon(LucideIcons.logOut,
                                    color: c.signalDestructive, size: 18),
                                label: Text(
                                  'Sair da conta',
                                  style: TextStyle(
                                    color: c.signalDestructive,
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                style: OutlinedButton.styleFrom(
                                  backgroundColor: c.surfacePrimary,
                                  side: BorderSide(
                                    color: c.signalDestructive.withOpacity(0.4),
                                  ),
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(14),
                                  ),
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
      ),
    );
  }

  Widget _buildSectionTitle(GymColors c, String title) {
    return Padding(
      padding: const EdgeInsets.only(left: 4),
      child: Text(
        title,
        style: TextStyle(
          color: c.textSecondary,
          fontSize: 13,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.2,
        ),
      ),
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
          borderRadius: BorderRadius.circular(10),
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            height: 42,
            decoration: BoxDecoration(
              color: selected ? c.surfacePrimary : Colors.transparent,
              borderRadius: BorderRadius.circular(10),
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
    final textStyle = TextStyle(
      color: c.textPrimary,
      fontSize: 15,
      fontWeight: FontWeight.w600,
    );

    return TextField(
      controller: controller,
      keyboardType: keyboardType,
      style: tabular ? GymTheme.tabular(textStyle) : textStyle,
      decoration: InputDecoration(
        labelText: label,
        labelStyle: TextStyle(color: c.textSecondary, fontSize: 13),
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