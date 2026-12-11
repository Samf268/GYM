import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/workout.dart';

typedef SessionList = List<WorkoutSession>;
typedef SetLogList = List<SetLog>;
typedef FirestoreDocMap = Map<String, dynamic>;

class WorkoutMergeResult {
  final SessionList mergedSessions;
  final SessionList pendingUploads;

  const WorkoutMergeResult({
    required this.mergedSessions,
    required this.pendingUploads,
  });
}

class WorkoutHistoryService {
  static final Random _secureRandom = Random.secure();
  static const int _cloudSyncLimit = 200;

  static String get _currentUid =>
      FirebaseAuth.instance.currentUser?.uid ?? 'default';

  static String _historyKey(String uid) => 'workout_history_$uid';
  static String _deletedKey(String uid) => 'workout_history_deleted_$uid';

  /// Gera um UUID v4 RFC 4122 no cliente sem depender de pacotes externos
  static String generateUuidV4() {
    final bytes = List<int>.generate(16, (_) => _secureRandom.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;

    String hex(int n) => n.toRadixString(16).padLeft(2, '0');
    final b = bytes.map(hex).join();
    return '${b.substring(0, 8)}-${b.substring(8, 12)}-'
        '${b.substring(12, 16)}-${b.substring(16, 20)}-${b.substring(20, 32)}';
  }

  /// Lê imediatamente o histórico local como fonte primária
  static Future<SessionList> loadLocalHistory({String? uid}) async {
    final resolvedUid = uid ?? _currentUid;
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_historyKey(resolvedUid));
    if (raw == null || raw.isEmpty) return [];

    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return [];

      final SessionList sessions = [];
      for (final item in decoded) {
        if (item is Map) {
          sessions.add(WorkoutSession.fromMap(item));
        }
      }
      sessions.sort((a, b) => b.dateUtc.compareTo(a.dateUtc));
      return sessions;
    } catch (e) {
      debugPrint('Erro ao ler histórico local: $e');
      return [];
    }
  }

  static Future<void> _saveLocalHistory(
    SessionList sessions, {
    required String uid,
  }) async {
    final sorted = SessionList.from(sessions)
      ..sort((a, b) => b.dateUtc.compareTo(a.dateUtc));
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _historyKey(uid),
      jsonEncode(sorted.map((s) => s.toLocalMap()).toList()),
    );
  }

  static Future<Set<String>> _loadDeletedIds(String uid) async {
    final prefs = await SharedPreferences.getInstance();
    return (prefs.getStringList(_deletedKey(uid)) ?? const []).toSet();
  }

  static Future<void> _saveDeletedIds(String uid, Set<String> ids) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_deletedKey(uid), ids.toList());
  }

  /// Motor puro de merge bidirecional por UUID + updatedAtUtc + tombstones + deduplicação de legado
  static WorkoutMergeResult mergeHistories({
    required SessionList localSessions,
    required SessionList cloudSessions,
    required Set<String> deletedIds,
    String Function()? idGenerator,
  }) {
    final genId = idGenerator ?? generateUuidV4;
    final Map<String, WorkoutSession> mergedById = {};
    final Map<String, String> legacyKeyToId = {};

    // 1. Indexa registros da nuvem (ignorando itens aguardando exclusão offline)
    for (final cloud in cloudSessions) {
      if (deletedIds.contains(cloud.id)) continue;
      mergedById[cloud.id] = cloud;
      legacyKeyToId[cloud.legacyDedupeKey] = cloud.id;
    }

    final SessionList pendingUploads = [];

    // 2. Mescla registros locais sem perder nenhum treino offline
    for (final local in localSessions) {
      if (deletedIds.contains(local.id)) continue;

      String targetId = local.id;
      if (local.isLegacyLocalId &&
          legacyKeyToId.containsKey(local.legacyDedupeKey)) {
        targetId = legacyKeyToId[local.legacyDedupeKey]!;
      }

      final existing = mergedById[targetId];
      if (existing == null) {
        // Existe só localmente (ex.: feito offline): mantém e envia para a nuvem
        final normalized = local.isLegacyLocalId
            ? local.copyWith(id: genId(), isSynced: false)
            : local;
        mergedById[normalized.id] = normalized;
        pendingUploads.add(normalized);
      } else if (!local.isSynced &&
          local.updatedAtUtc.isAfter(existing.updatedAtUtc)) {
        // Edição local não sincronizada e mais recente que o servidor: vence e sobe
        final updated = local.copyWith(id: existing.id, isSynced: false);
        mergedById[existing.id] = updated;
        pendingUploads.add(updated);
      }
    }

    final mergedList = mergedById.values.toList()
      ..sort((a, b) => b.dateUtc.compareTo(a.dateUtc));

    return WorkoutMergeResult(
      mergedSessions: mergedList,
      pendingUploads: pendingUploads,
    );
  }

  /// Salva o treino localmente na hora (nunca trava offline) e dispara sync assíncrono
  static Future<void> saveCompletedWorkout(WorkoutSession session) async {
    final uid = session.userUid;
    final local = await loadLocalHistory(uid: uid);

    final pending = session.copyWith(isSynced: false);
    final idx = local.indexWhere((s) => s.id == pending.id);
    if (idx >= 0) {
      local[idx] = pending;
    } else {
      local.insert(0, pending);
    }

    await _saveLocalHistory(local, uid: uid);

    if (FirebaseAuth.instance.currentUser != null) {
      unawaited(_pushSessionToCloud(pending));
    }
  }

  static Future<void> _pushSessionToCloud(WorkoutSession session) async {
    try {
      final payload = FirestoreDocMap.from(session.toFirestoreMap())
        ..['serverUpdatedAt'] = FieldValue.serverTimestamp();

      await FirebaseFirestore.instance
          .collection('workout_history')
          .doc(session.id)
          .set(payload, SetOptions(merge: true))
          .timeout(const Duration(seconds: 8));

      // Marca como sincronizado localmente após confirmação do servidor
      final local = await loadLocalHistory(uid: session.userUid);
      final idx = local.indexWhere((s) => s.id == session.id);
      if (idx >= 0 && !local[idx].isSynced) {
        local[idx] = local[idx].copyWith(isSynced: true);
        await _saveLocalHistory(local, uid: session.userUid);
      }
    } catch (e) {
      debugPrint(
        'Sync pendente para treino ${session.id} (offline ou timeout): $e',
      );
    }
  }

  static Future<SessionList> _fetchCloudSessions(String resolvedUid) async {
    final col = FirebaseFirestore.instance.collection('workout_history');
    QuerySnapshot<FirestoreDocMap> snapshot;

    try {
      snapshot = await col
          .where('userUid', isEqualTo: resolvedUid)
          .orderBy('dateIso', descending: true)
          .limit(_cloudSyncLimit)
          .get()
          .timeout(const Duration(seconds: 8));
    } on FirebaseException catch (e) {
      if (e.code != 'failed-precondition') rethrow;
      // Fallback caso o índice composto (userUid + dateIso) ainda não tenha sido publicado
      snapshot = await col
          .where('userUid', isEqualTo: resolvedUid)
          .limit(_cloudSyncLimit)
          .get()
          .timeout(const Duration(seconds: 8));
    }

    return snapshot.docs.map((doc) {
      final data = doc.data();
      final parsed = WorkoutSession.fromMap(
        data,
        fallbackId: doc.id,
        defaultSynced: true,
      );
      final serverTs = data['serverUpdatedAt'];
      if (serverTs is Timestamp) {
        return parsed.copyWith(updatedAtUtc: serverTs.toDate().toUtc());
      }
      return parsed;
    }).toList();
  }

  /// Faz merge bidirecional por `id` + timestamp do servidor sem jamais sobrescrever treinos offline
  static Future<SessionList> syncAndLoadHistory({String? uid}) async {
    final resolvedUid = uid ?? _currentUid;
    final localSessions = await loadLocalHistory(uid: resolvedUid);
    final user = FirebaseAuth.instance.currentUser;

    if (user == null || resolvedUid == 'default') {
      return localSessions;
    }

    final deletedIds = await _loadDeletedIds(resolvedUid);

    if (deletedIds.isNotEmpty) {
      for (final id in deletedIds.toList()) {
        unawaited(_deleteFromCloud(id, resolvedUid));
      }
    }

    SessionList cloudSessions;
    try {
      cloudSessions = await _fetchCloudSessions(resolvedUid);
    } catch (e) {
      debugPrint('Usando histórico local (nuvem indisponível): $e');
      return localSessions;
    }

    final result = mergeHistories(
      localSessions: localSessions,
      cloudSessions: cloudSessions,
      deletedIds: deletedIds,
    );

    await _saveLocalHistory(result.mergedSessions, uid: resolvedUid);

    for (final pending in result.pendingUploads) {
      unawaited(_pushSessionToCloud(pending));
    }

    return result.mergedSessions;
  }

  /// Remove imediatamente do local e agenda exclusão na nuvem sem travar a UI
  static Future<void> deleteWorkout(String sessionId, {String? uid}) async {
    final resolvedUid = uid ?? _currentUid;
    final local = await loadLocalHistory(uid: resolvedUid);
    local.removeWhere((s) => s.id == sessionId);
    await _saveLocalHistory(local, uid: resolvedUid);

    final deletedIds = await _loadDeletedIds(resolvedUid);
    deletedIds.add(sessionId);
    await _saveDeletedIds(resolvedUid, deletedIds);

    if (FirebaseAuth.instance.currentUser != null) {
      unawaited(_deleteFromCloud(sessionId, resolvedUid));
    }
  }

  static Future<void> _deleteFromCloud(String sessionId, String uid) async {
    try {
      await FirebaseFirestore.instance
          .collection('workout_history')
          .doc(sessionId)
          .delete()
          .timeout(const Duration(seconds: 8));

      final deletedIds = await _loadDeletedIds(uid);
      if (deletedIds.remove(sessionId)) {
        await _saveDeletedIds(uid, deletedIds);
      }
    } catch (e) {
      debugPrint('Exclusão na nuvem adiada para $sessionId: $e');
    }
  }

  /// Usado pelo botão "Desfazer" ao remover um treino no histórico
  static Future<void> restoreWorkout(WorkoutSession session) async {
    final deletedIds = await _loadDeletedIds(session.userUid);
    if (deletedIds.remove(session.id)) {
      await _saveDeletedIds(session.userUid, deletedIds);
    }

    await saveCompletedWorkout(
      session.copyWith(
        updatedAtUtc: DateTime.now().toUtc(),
        isSynced: false,
      ),
    );
  }

  /// Busca as últimas cargas/reps de um exercício usando o modelo tipado
  static Future<SetLogList?> findLastSetsForExercise(
    String exerciseName, {
    String? uid,
  }) async {
    final target = exerciseName.trim().toLowerCase();
    if (target.isEmpty) return null;

    final history = await loadLocalHistory(uid: uid);
    for (final session in history) {
      for (final ex in session.exercises) {
        if (ex.name.trim().toLowerCase() == target && ex.sets.isNotEmpty) {
          return ex.sets;
        }
      }
    }
    return null;
  }
}
