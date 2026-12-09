import 'dart:convert';
import 'dart:typed_data';
import 'package:encrypt/encrypt.dart' as enc;
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

typedef EncMap = Map<String, dynamic>;

class DecryptedBodyPhoto {
  final String id;
  final String label;
  final String createdAtIso;
  final Uint8List bytes;

  const DecryptedBodyPhoto({
    required this.id,
    required this.label,
    required this.createdAtIso,
    required this.bytes,
  });
}

class EncryptedPhotoService {
  static const FlutterSecureStorage _secureStorage = FlutterSecureStorage();
  static const int maxPhotos = 3;

  static String get _uid => FirebaseAuth.instance.currentUser?.uid ?? 'default';
  static String get _keyName => 'gym_aes256_key_$_uid';
  static String get _photosStorageKey => 'gym_enc_body_photos_$_uid';

  static Future<enc.Key> _getOrCreateKey() async {
    String? keyB64;

    if (!kIsWeb) {
      try {
        keyB64 = await _secureStorage.read(key: _keyName);
      } catch (_) {}
    }

    if (keyB64 == null || keyB64.isEmpty) {
      final prefs = await SharedPreferences.getInstance();
      keyB64 = prefs.getString('${_keyName}_fallback');
    }

    if (keyB64 == null || keyB64.isEmpty) {
      final newKey = enc.Key.fromSecureRandom(32);
      keyB64 = newKey.base64;

      bool storedSecurely = false;
      if (!kIsWeb) {
        try {
          await _secureStorage.write(key: _keyName, value: keyB64);
          storedSecurely = true;
        } catch (_) {}
      }
      if (!storedSecurely) {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('${_keyName}_fallback', keyB64);
      }
      return newKey;
    }

    return enc.Key.fromBase64(keyB64);
  }

  static Future<List<EncMap>> _readRawEntries() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_photosStorageKey);
    if (raw == null || raw.isEmpty) return [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return [
          for (final item in decoded)
            if (item is Map) EncMap.from(item),
        ];
      }
    } catch (_) {}
    return [];
  }

  static Future<int> getPhotoCount() async {
    final entries = await _readRawEntries();
    return entries.length;
  }

  static Future<void> addEncryptedPhoto(
    Uint8List imageBytes, {
    String label = 'Avaliação',
  }) async {
    final entries = await _readRawEntries();
    if (entries.length >= maxPhotos) {
      entries.removeAt(0);
    }

    final key = await _getOrCreateKey();
    final iv = enc.IV.fromSecureRandom(16);
    final encrypter = enc.Encrypter(enc.AES(key, mode: enc.AESMode.cbc));
    final encrypted = encrypter.encryptBytes(imageBytes, iv: iv);

    entries.add({
      'id': DateTime.now().microsecondsSinceEpoch.toString(),
      'label': label,
      'createdAtIso': DateTime.now().toIso8601String(),
      'iv': iv.base64,
      'cipher': encrypted.base64,
    });

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_photosStorageKey, jsonEncode(entries));
  }

  static Future<List<DecryptedBodyPhoto>> loadDecryptedPhotos() async {
    final entries = await _readRawEntries();
    if (entries.isEmpty) return [];

    final key = await _getOrCreateKey();
    final encrypter = enc.Encrypter(enc.AES(key, mode: enc.AESMode.cbc));
    final List<DecryptedBodyPhoto> result = [];

    for (final entry in entries) {
      try {
        final iv = enc.IV.fromBase64(entry['iv'].toString());
        final cipher = enc.Encrypted.fromBase64(entry['cipher'].toString());
        final bytes = Uint8List.fromList(encrypter.decryptBytes(cipher, iv: iv));
        result.add(
          DecryptedBodyPhoto(
            id: entry['id']?.toString() ?? '',
            label: entry['label']?.toString() ?? 'Foto',
            createdAtIso: entry['createdAtIso']?.toString() ?? '',
            bytes: bytes,
          ),
        );
      } catch (e) {
        debugPrint('Erro ao descriptografar foto corporal: $e');
      }
    }
    return result;
  }

  static Future<void> removePhotoById(String id) async {
    final entries = await _readRawEntries();
    entries.removeWhere((e) => e['id']?.toString() == id);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_photosStorageKey, jsonEncode(entries));
  }

  static Future<void> clearAllPhotos() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_photosStorageKey);
  }
}
