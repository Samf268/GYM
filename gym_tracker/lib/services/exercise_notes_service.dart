import 'dart:async';
import 'dart:convert';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

typedef NotesMap = Map<String, String>;

class ExerciseNotesService {
  static String get _uid => FirebaseAuth.instance.currentUser?.uid ?? 'default';
  static String _storageKey(String uid) => 'exercise_notes_$uid';

  static String normalizeKey(String exerciseName) {
    return exerciseName
        .trim()
        .toLowerCase()
        .replaceAll(RegExp(r'\s+'), ' ');
  }

  static Future<NotesMap> loadAllNotes({String? uid}) async {
    final resolvedUid = uid ?? _uid;
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_storageKey(resolvedUid));
    if (raw == null || raw.isEmpty) return {};

    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        final NotesMap out = {};
        decoded.forEach((k, v) {
          final key = normalizeKey(k.toString());
          final val = v?.toString().trim() ?? '';
          if (key.isNotEmpty && val.isNotEmpty) {
            out[key] = val;
          }
        });
        return out;
      }
    } catch (e) {
      debugPrint('Aviso ao ler notas de exercícios: $e');
    }
    return {};
  }

  static Future<String> getNote(String exerciseName) async {
    final key = normalizeKey(exerciseName);
    if (key.isEmpty) return '';
    final all = await loadAllNotes();
    return all[key] ?? '';
  }

  static Future<void> saveNote(String exerciseName, String note) async {
    final key = normalizeKey(exerciseName);
    if (key.isEmpty) return;

    final user = FirebaseAuth.instance.currentUser;
    final resolvedUid = user?.uid ?? 'default';
    final all = await loadAllNotes(uid: resolvedUid);
    final trimmed = note.trim();

    if (trimmed.isEmpty) {
      all.remove(key);
    } else {
      all[key] = trimmed;
    }

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_storageKey(resolvedUid), jsonEncode(all));

    if (user != null) {
      unawaited(
        FirebaseFirestore.instance.collection('users').doc(resolvedUid).set({
          'exerciseNotes': all,
          'updatedAt': DateTime.now().toUtc().toIso8601String(),
        }, SetOptions(merge: true)).catchError((e) {
          debugPrint('Sync de notas adiado (offline): $e');
        }),
      );
    }
  }

  /// Mescla notas da nuvem com as locais sem perder edições feitas offline
  static Future<NotesMap> syncNotesFromCloud() async {
    final user = FirebaseAuth.instance.currentUser;
    final resolvedUid = user?.uid ?? 'default';
    final local = await loadAllNotes(uid: resolvedUid);
    if (user == null) return local;

    try {
      final doc = await FirebaseFirestore.instance
          .collection('users')
          .doc(resolvedUid)
          .get()
          .timeout(const Duration(seconds: 6));

      final cloudRaw = doc.data()?['exerciseNotes'];
      if (cloudRaw is Map) {
        final NotesMap merged = {};
        cloudRaw.forEach((k, v) {
          final key = normalizeKey(k.toString());
          final val = v?.toString().trim() ?? '';
          if (key.isNotEmpty && val.isNotEmpty) {
            merged[key] = val;
          }
        });
        // Notas locais sobrescrevem a nuvem para preservar edições offline
        merged.addAll(local);
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString(_storageKey(resolvedUid), jsonEncode(merged));
        return merged;
      }
    } catch (e) {
      debugPrint('Modo offline ao sincronizar notas: $e');
    }
    return local;
  }
}
