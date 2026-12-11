import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'encrypted_photo_service.dart';
import 'gemini_client.dart';
import 'google_auth_service.dart';

class AccountService {
  static const FlutterSecureStorage _secureStorage = FlutterSecureStorage();

  /// Chaves globais (não isoladas por UID) que não podem vazar entre contas no mesmo aparelho
  static const Set<String> sharedProfileKeys = {
    'userName',
    'name',
    'userAge',
    'userWeight',
    'userHeight',
    'userGoal',
    'userExperience',
    'activityLevel',
    'trainingDays',
    'usePhotosInAi',
    'active_workout_state',
    'active_workout_draft',
  };

  /// Determina quais chaves limpar no logout simples (preserva históricos offline isolados por UID)
  @visibleForTesting
  static Set<String> keysToClearOnSignOut(Set<String> allKeys) {
    final Set<String> toRemove = {};
    for (final key in allKeys) {
      if (sharedProfileKeys.contains(key) ||
          key.startsWith('active_workout_') ||
          key.startsWith('paused_workout_')) {
        toRemove.add(key);
      }
    }
    return toRemove;
  }

  /// Determina todas as chaves locais vinculadas a um UID para remoção total (LGPD)
  @visibleForTesting
  static Set<String> keysToClearOnAccountDelete(
    Set<String> allKeys,
    String uid,
  ) {
    final Set<String> toRemove = keysToClearOnSignOut(allKeys);
    final String safeUid = uid.trim();
    if (safeUid.isEmpty) return toRemove;

    for (final key in allKeys) {
      if (key.endsWith('_$safeUid') ||
          key.startsWith('workout_title_${safeUid}_') ||
          key.startsWith('gym_aes256_key_$safeUid')) {
        toRemove.add(key);
      }
    }
    return toRemove;
  }

  /// Verifica se o usuário atual usa provedor de senha (precisa confirmar senha para excluir)
  static bool currentUserUsesPassword() {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return false;
    return user.providerData.any((p) => p.providerId == 'password');
  }

  /// Verifica se o usuário atual usa login com Google
  static bool currentUserUsesGoogle() {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return false;
    return user.providerData.any((p) => p.providerId == 'google.com');
  }

  /// Limpa cache global de sessão ao encerrar sessão (evita vazar dados para outra conta)
  static Future<void> clearSessionCacheOnSignOut() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final keys = keysToClearOnSignOut(prefs.getKeys());
      for (final key in keys) {
        await prefs.remove(key);
      }
    } catch (e) {
      debugPrint('Aviso ao limpar cache de sessão no logout: $e');
    }
  }

  /// Reautentica e exclui permanentemente conta, Firestore, fotos cifradas e chaves locais
  static Future<bool> deleteAccount({
    String? password,
    bool clearGeminiApiKey = false,
  }) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) {
      throw Exception('Nenhuma conta autenticada no momento.');
    }

    final String uid = user.uid;

    // 1. Reautenticação obrigatória antes de apagar qualquer dado
    if (currentUserUsesPassword()) {
      final email = user.email ?? '';
      if (email.isEmpty || password == null || password.isEmpty) {
        throw Exception('Informe sua senha atual para confirmar a exclusão.');
      }
      final credential = EmailAuthProvider.credential(
        email: email,
        password: password,
      );
      await user.reauthenticateWithCredential(credential);
    } else if (currentUserUsesGoogle()) {
      final ok = await GoogleAuthService.reauthenticateWithGoogle(user);
      if (!ok) return false; // Usuário cancelou o seletor do Google
    }

    // 2. Apaga documentos de treino no Firestore em lotes de até 400 operações
    await _deleteUserFirestoreData(uid);

    // 3. Apaga fotos corporais cifradas (.enc) enquanto o UID ainda está ativo
    await EncryptedPhotoService.clearAllPhotos();

    // 4. Exclui a conta no Firebase Authentication
    await user.delete();

    // 5. Remove chave AES-256 no secure storage, cache local e (opcional) chave Gemini
    try {
      await _secureStorage.delete(key: 'gym_aes256_key_$uid');
    } catch (e) {
      debugPrint('Aviso ao remover chave AES da conta: $e');
    }

    if (clearGeminiApiKey) {
      try {
        await GeminiClient.saveApiKey('');
      } catch (e) {
        debugPrint('Aviso ao limpar chave Gemini: $e');
      }
    }

    final prefs = await SharedPreferences.getInstance();
    final keysToRemove = keysToClearOnAccountDelete(prefs.getKeys(), uid);
    for (final key in keysToRemove) {
      await prefs.remove(key);
    }

    try {
      await GoogleAuthService.signOut(clearSessionCache: false);
    } catch (_) {}

    try {
      await FirebaseFirestore.instance.terminate();
      await FirebaseFirestore.instance.clearPersistence();
    } catch (e) {
      debugPrint('Aviso ao limpar cache persistente do Firestore: $e');
    }

    return true;
  }

  static Future<void> _deleteUserFirestoreData(String uid) async {
    final db = FirebaseFirestore.instance;

    final historySnap = await db
        .collection('workout_history')
        .where('userUid', isEqualTo: uid)
        .get()
        .timeout(const Duration(seconds: 15));

    const int chunkSize = 400;
    final docs = historySnap.docs;
    for (int i = 0; i < docs.length; i += chunkSize) {
      final batch = db.batch();
      final end = (i + chunkSize < docs.length) ? i + chunkSize : docs.length;
      for (int j = i; j < end; j++) {
        batch.delete(docs[j].reference);
      }
      await batch.commit().timeout(const Duration(seconds: 15));
    }

    await db
        .collection('users')
        .doc(uid)
        .delete()
        .timeout(const Duration(seconds: 10));
  }
}
