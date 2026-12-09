import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../theme/gym_theme.dart';

class OnboardingView extends StatefulWidget {
  final VoidCallback onFinish;

  const OnboardingView({super.key, required this.onFinish});

  @override
  State<OnboardingView> createState() => _OnboardingViewState();
}

class _OnboardingViewState extends State<OnboardingView> {
  bool _isLoginMode = false;
  bool _isLoading = false;
  bool _obscurePassword = true;

  final TextEditingController _nameCtrl = TextEditingController();
  final TextEditingController _emailCtrl = TextEditingController();
  final TextEditingController _passwordCtrl = TextEditingController();

  @override
  void dispose() {
    _nameCtrl.dispose();
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    super.dispose();
  }

  String _friendlyAuthError(FirebaseAuthException e) {
    switch (e.code) {
      case 'email-already-in-use':
        return 'Este e-mail já está cadastrado. Alterne para "Entrar" para acessar sua conta.';
      case 'invalid-email':
        return 'Digite um endereço de e-mail válido.';
      case 'weak-password':
        return 'A senha precisa ter pelo menos 6 caracteres.';
      case 'user-not-found':
      case 'wrong-password':
      case 'invalid-credential':
        return 'E-mail ou senha incorretos. Confira os dados e tente novamente.';
      case 'too-many-requests':
        return 'Muitas tentativas seguidas. Aguarde alguns instantes e tente novamente.';
      case 'network-request-failed':
        return 'Sem conexão com a internet. Verifique sua rede e tente novamente.';
      default:
        return e.message ?? 'Não foi possível concluir a autenticação.';
    }
  }

  void _showMessage(String message, {bool isError = true}) {
    if (!mounted) return;
    final c = context.gym;
    ScaffoldMessenger.of(context).clearSnackBars();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        backgroundColor: isError ? c.signalDestructive : c.signalSuccess,
      ),
    );
  }

  Future<void> _submit() async {
    if (_isLoading) return;
    FocusScope.of(context).unfocus();

    final name = _nameCtrl.text.trim();
    final email = _emailCtrl.text.trim();
    final password = _passwordCtrl.text;

    if (!_isLoginMode && name.isEmpty) {
      _showMessage('Informe como você prefere ser chamado.');
      return;
    }
    if (email.isEmpty || !email.contains('@')) {
      _showMessage('Digite um endereço de e-mail válido.');
      return;
    }
    if (password.length < 6) {
      _showMessage('A senha deve ter no mínimo 6 caracteres.');
      return;
    }

    HapticFeedback.mediumImpact();
    setState(() => _isLoading = true);

    try {
      final prefs = await SharedPreferences.getInstance();

      if (_isLoginMode) {
        final cred = await FirebaseAuth.instance.signInWithEmailAndPassword(
          email: email,
          password: password,
        );
        final user = cred.user;
        if (user != null) {
          final String displayName = (user.displayName ?? '').trim();
          if (displayName.isNotEmpty) {
            await prefs.setString('userName', displayName);
            await prefs.setString('name', displayName);
          }
        }
      } else {
        final cred = await FirebaseAuth.instance.createUserWithEmailAndPassword(
          email: email,
          password: password,
        );
        final user = cred.user;
        if (user != null) {
          await user.updateDisplayName(name);
          await prefs.setString('userName', name);
          await prefs.setString('name', name);
          await prefs.setBool('assessment_done_${user.uid}', false);

          await FirebaseFirestore.instance
              .collection('users')
              .doc(user.uid)
              .set({
            'name': name,
            'email': email,
            'assessmentDone': false,
            'createdAt': DateTime.now().toIso8601String(),
          }, SetOptions(merge: true));
        }
      }

      if (mounted) {
        widget.onFinish();
      }
    } on FirebaseAuthException catch (e) {
      _showMessage(_friendlyAuthError(e));
    } catch (_) {
      _showMessage('Erro inesperado ao conectar. Tente novamente.');
    } finally {
      if (mounted) {
        setState(() => _isLoading = false);
      }
    }
  }

  Future<void> _sendPasswordReset() async {
    final email = _emailCtrl.text.trim();
    if (email.isEmpty || !email.contains('@')) {
      _showMessage('Digite seu e-mail acima para receber o link de redefinição.');
      return;
    }

    HapticFeedback.selectionClick();
    try {
      await FirebaseAuth.instance.sendPasswordResetEmail(email: email);
      _showMessage(
        'Link de recuperação enviado para $email.',
        isError: false,
      );
    } on FirebaseAuthException catch (e) {
      _showMessage(_friendlyAuthError(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.gym;

    return GestureDetector(
      onTap: () => FocusScope.of(context).unfocus(),
      child: Scaffold(
        backgroundColor: c.bgCanvas,
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 28),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Identidade do aplicativo
                    Center(
                      child: Container(
                        width: 64,
                        height: 64,
                        decoration: BoxDecoration(
                          color: c.accentSoft,
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(
                            color: c.accent.withOpacity(0.28),
                          ),
                        ),
                        child: Icon(
                          LucideIcons.dumbbell,
                          color: c.accent,
                          size: 30,
                        ),
                      ),
                    ),
                    const SizedBox(height: 18),
                    Text(
                      'GymTracker',
                      textAlign: TextAlign.center,
                      style: GymText.title1(c),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      _isLoginMode
                          ? 'Entre para sincronizar seus treinos e histórico.'
                          : 'Crie sua conta para montar seu plano semanal com IA.',
                      textAlign: TextAlign.center,
                      style: GymText.subhead(c),
                    ),
                    const SizedBox(height: 24),

                    // Controle segmentado: Criar conta | Entrar
                    Container(
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        color: c.surfacePrimary,
                        borderRadius: BorderRadius.circular(26),
                        border: Border.all(color: c.borderSubtle),
                      ),
                      child: Row(
                        children: [
                          _buildModeSegment(
                            c,
                            label: 'Criar conta',
                            selected: !_isLoginMode,
                            onTap: () {
                              if (_isLoginMode) {
                                HapticFeedback.selectionClick();
                                setState(() => _isLoginMode = false);
                              }
                            },
                          ),
                          _buildModeSegment(
                            c,
                            label: 'Entrar',
                            selected: _isLoginMode,
                            onTap: () {
                              if (!_isLoginMode) {
                                HapticFeedback.selectionClick();
                                setState(() => _isLoginMode = true);
                              }
                            },
                          ),
                        ],
                      ),
                    ),

                    const SizedBox(height: 18),

                    // Card principal de credenciais
                    GymSurfaceCard(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (!_isLoginMode) ...[
                            _buildField(
                              c,
                              controller: _nameCtrl,
                              label: 'Como você se chama?',
                              icon: LucideIcons.user,
                              textInputAction: TextInputAction.next,
                              textCapitalization: TextCapitalization.words,
                              autofillHints: const [AutofillHints.name],
                            ),
                            const SizedBox(height: 14),
                          ],
                          _buildField(
                            c,
                            controller: _emailCtrl,
                            label: 'E-mail',
                            icon: LucideIcons.mail,
                            keyboardType: TextInputType.emailAddress,
                            textInputAction: TextInputAction.next,
                            autofillHints: const [AutofillHints.email],
                          ),
                          const SizedBox(height: 14),
                          _buildField(
                            c,
                            controller: _passwordCtrl,
                            label: _isLoginMode
                                ? 'Senha'
                                : 'Senha (mínimo 6 caracteres)',
                            icon: LucideIcons.lock,
                            obscureText: _obscurePassword,
                            textInputAction: TextInputAction.done,
                            autofillHints: _isLoginMode
                                ? const [AutofillHints.password]
                                : const [AutofillHints.newPassword],
                            onSubmitted: (_) => _submit(),
                            suffixIcon: IconButton(
                              tooltip: _obscurePassword
                                  ? 'Mostrar senha'
                                  : 'Ocultar senha',
                              icon: Icon(
                                _obscurePassword
                                    ? LucideIcons.eye
                                    : LucideIcons.eyeOff,
                                color: c.textSecondary,
                                size: 20,
                              ),
                              onPressed: () {
                                setState(() =>
                                    _obscurePassword = !_obscurePassword);
                              },
                            ),
                          ),
                          if (_isLoginMode) ...[
                            const SizedBox(height: 6),
                            Align(
                              alignment: Alignment.centerRight,
                              child: TextButton(
                                onPressed:
                                    _isLoading ? null : _sendPasswordReset,
                                child: Text(
                                  'Esqueci minha senha',
                                  style: TextStyle(
                                    color: c.accent,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ),
                          ] else
                            const SizedBox(height: 20),
                          GymGlassButton(
                            onPressed: _isLoading ? null : _submit,
                            isLoading: _isLoading,
                            icon: _isLoginMode
                                ? LucideIcons.arrowRight
                                : LucideIcons.sparkles,
                            label: _isLoginMode
                                ? 'Entrar na conta'
                                : 'Criar conta',
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildModeSegment(
    GymColors c, {
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) {
    return Expanded(
      child: Semantics(
        button: true,
        selected: selected,
        label: label,
        child: InkWell(
          borderRadius: BorderRadius.circular(22),
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            height: 44,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: selected ? c.accent : Colors.transparent,
              borderRadius: BorderRadius.circular(22),
            ),
            child: Text(
              label,
              style: TextStyle(
                color: selected ? c.onAccent : c.textSecondary,
                fontSize: 14,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildField(
    GymColors c, {
    required TextEditingController controller,
    required String label,
    required IconData icon,
    TextInputType? keyboardType,
    TextInputAction? textInputAction,
    TextCapitalization textCapitalization = TextCapitalization.none,
    Iterable<String>? autofillHints,
    bool obscureText = false,
    Widget? suffixIcon,
    ValueChanged<String>? onSubmitted,
  }) {
    return TextField(
      controller: controller,
      keyboardType: keyboardType,
      textInputAction: textInputAction,
      textCapitalization: textCapitalization,
      autofillHints: autofillHints,
      obscureText: obscureText,
      onSubmitted: onSubmitted,
      style: GymText.callout(c),
      decoration: InputDecoration(
        labelText: label,
        labelStyle: GymText.footnote(c),
        prefixIcon: Icon(icon, color: c.textSecondary, size: 20),
        suffixIcon: suffixIcon,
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
