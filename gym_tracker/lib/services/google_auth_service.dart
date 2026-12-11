import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'account_service.dart';

class GoogleAuthService {
  static const String _webClientId = '46312439935-fuvkrkhn7adgmeh2prj7uvj3enpgvpir.apps.googleusercontent.com';

  static final GoogleSignIn _googleSignIn = GoogleSignIn(
    scopes: const ['email', 'profile'],
    serverClientId: _webClientId.isNotEmpty ? _webClientId : null,
  );

  /// Faz login com Google no Web (popup Firebase) ou no Android (google_sign_in 6.x).
  static Future<UserCredential?> signInWithGoogle() async {
    UserCredential userCredential;

    if (kIsWeb) {
      final provider = GoogleAuthProvider()
        ..setCustomParameters({'prompt': 'select_account'});
      userCredential = await FirebaseAuth.instance.signInWithPopup(provider);
    } else {
      final GoogleSignInAccount? googleUser = await _googleSignIn.signIn();
      if (googleUser == null) return null;

      final GoogleSignInAuthentication googleAuth =
          await googleUser.authentication;

      if (googleAuth.idToken == null || googleAuth.idToken!.isEmpty) {
        throw Exception(
          'Não foi possível obter o token do Google. Confira o google-services.json e o SHA-1 no Firebase.',
        );
      }

      final OAuthCredential credential = GoogleAuthProvider.credential(
        accessToken: googleAuth.accessToken,
        idToken: googleAuth.idToken,
      );
      userCredential =
          await FirebaseAuth.instance.signInWithCredential(credential);
    }

    final User? user = userCredential.user;
    if (user != null) {
      await _syncUserProfile(user);
    }
    return userCredential;
  }

  /// Reautentica o usuário Google antes de operações sensíveis (como exclusão de conta)
  static Future<bool> reauthenticateWithGoogle(User user) async {
    if (kIsWeb) {
      final provider = GoogleAuthProvider()
        ..setCustomParameters({'prompt': 'select_account'});
      await user.reauthenticateWithPopup(provider);
      return true;
    }

    try {
      await _googleSignIn.signOut();
    } catch (_) {}

    final GoogleSignInAccount? googleUser = await _googleSignIn.signIn();
    if (googleUser == null) return false;

    final GoogleSignInAuthentication googleAuth =
        await googleUser.authentication;

    if (googleAuth.idToken == null || googleAuth.idToken!.isEmpty) {
      throw Exception(
        'Não foi possível validar o token do Google para reautenticação.',
      );
    }

    final OAuthCredential credential = GoogleAuthProvider.credential(
      accessToken: googleAuth.accessToken,
      idToken: googleAuth.idToken,
    );
    await user.reauthenticateWithCredential(credential);
    return true;
  }

  static Future<void> _syncUserProfile(User user) async {
    final prefs = await SharedPreferences.getInstance();
    final String displayName = (user.displayName ?? '').trim().isNotEmpty
        ? user.displayName!.trim()
        : (user.email?.split('@').first ?? 'Atleta');

    await prefs.setString('userName', displayName);
    await prefs.setString('name', displayName);

    final userRef =
        FirebaseFirestore.instance.collection('users').doc(user.uid);
    final doc = await userRef.get();

    if (!doc.exists) {
      await prefs.setBool('assessment_done_${user.uid}', false);
      await userRef.set({
        'name': displayName,
        'email': user.email ?? '',
        'photoUrl': user.photoURL ?? '',
        'authProvider': 'google',
        'assessmentDone': false,
        'createdAt': DateTime.now().toUtc().toIso8601String(),
      }, SetOptions(merge: true));
    } else {
      final bool done = doc.data()?['assessmentDone'] == true;
      await prefs.setBool('assessment_done_${user.uid}', done);
      await userRef.set({
        'name': doc.data()?['name'] ?? displayName,
        'email': user.email ?? '',
        'photoUrl': user.photoURL ?? '',
        'lastLoginAt': DateTime.now().toUtc().toIso8601String(),
      }, SetOptions(merge: true));
    }
  }

  /// Encerra sessão no Firebase, Google e limpa o cache global de perfil
  static Future<void> signOut({bool clearSessionCache = true}) async {
    if (clearSessionCache) {
      await AccountService.clearSessionCacheOnSignOut();
    }
    if (!kIsWeb) {
      try {
        await _googleSignIn.signOut();
      } catch (e) {
        debugPrint('Aviso ao encerrar sessão GoogleSignIn: $e');
      }
    }
    await FirebaseAuth.instance.signOut();
  }
}
