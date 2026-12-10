import 'dart:convert';
import 'dart:io';
import 'package:encrypt/encrypt.dart' as enc;
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path_provider/path_provider.dart';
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
  static String get _photosIndexKey => 'gym_enc_body_photos_$_uid';

  static Future<Directory> _getPhotoDirectory() async {
    final baseDir = await getApplicationDocumentsDirectory();
    final safeUid = _uid.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    final dir = Directory('${baseDir.path}/encrypted_body_photos/$safeUid');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  /// Lê ou cria a chave exclusivamente no armazenamento seguro (sem fallback em texto claro)
  static Future<enc.Key> _getOrCreateKey() async {
    String? keyB64;
    try {
      keyB64 = await _secureStorage.read(key: _keyName);
    } catch (e) {
      throw Exception(
        'Armazenamento seguro indisponível neste dispositivo ($e).',
      );
    }

    // Migração única de eventual chave legada salva no antigo _fallback
    final prefs = await SharedPreferences.getInstance();
    final legacyKey = prefs.getString('${_keyName}_fallback');
    if ((keyB64 == null || keyB64.isEmpty) &&
        legacyKey != null &&
        legacyKey.isNotEmpty) {
      try {
        await _secureStorage.write(key: _keyName, value: legacyKey);
        await prefs.remove('${_keyName}_fallback');
        keyB64 = legacyKey;
      } catch (e) {
        throw Exception(
          'Não foi possível proteger a chave no armazenamento seguro ($e).',
        );
      }
    } else if (legacyKey != null) {
      await prefs.remove('${_keyName}_fallback');
    }

    if (keyB64 == null || keyB64.isEmpty) {
      final newKey = enc.Key.fromSecureRandom(32);
      try {
        await _secureStorage.write(key: _keyName, value: newKey.base64);
      } catch (e) {
        throw Exception(
          'Não foi possível salvar a chave criptográfica com segurança ($e).',
        );
      }
      return newKey;
    }

    return enc.Key.fromBase64(keyB64);
  }

  static Future<List<EncMap>> _readIndexEntries() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_photosIndexKey);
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

  static Future<void> _writeIndexEntries(List<EncMap> entries) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_photosIndexKey, jsonEncode(entries));
  }

  static Future<int> getPhotoCount() async {
    final entries = await _readIndexEntries();
    return entries.length;
  }

  static Future<EncMap> _encryptAndStoreEntry({
    required enc.Key key,
    required String id,
    required String label,
    required String createdAtIso,
    required Uint8List imageBytes,
  }) async {
    final iv = enc.IV.fromSecureRandom(12); // Nonce padrão de 96 bits para GCM
    final encrypter = enc.Encrypter(
      enc.AES(key, mode: enc.AESMode.gcm, padding: null),
    );
    final encrypted = encrypter.encryptBytes(imageBytes, iv: iv);

    if (!kIsWeb) {
      final dir = await _getPhotoDirectory();
      final fileName = '$id.enc';
      final file = File('${dir.path}/$fileName');
      await file.writeAsBytes(encrypted.bytes, flush: true);

      return {
        'id': id,
        'label': label,
        'createdAtIso': createdAtIso,
        'mode': 'gcm',
        'iv': iv.base64,
        'fileName': fileName,
      };
    }

    // No preview Web (sem sistema de arquivos nativo), mantém cifrado em GCM
    return {
      'id': id,
      'label': label,
      'createdAtIso': createdAtIso,
      'mode': 'gcm',
      'iv': iv.base64,
      'cipher': encrypted.base64,
    };
  }

  static Future<void> addEncryptedPhoto(
    Uint8List imageBytes, {
    String label = 'Avaliação',
  }) async {
    final entries = await _readIndexEntries();
    if (entries.length >= maxPhotos) {
      throw Exception(
        'Limite de $maxPhotos fotos atingido. Remova uma foto existente antes de adicionar outra.',
      );
    }

    final key = await _getOrCreateKey();
    final id = DateTime.now().microsecondsSinceEpoch.toString();
    final createdAtIso = DateTime.now().toUtc().toIso8601String();

    final entry = await _encryptAndStoreEntry(
      key: key,
      id: id,
      label: label,
      createdAtIso: createdAtIso,
      imageBytes: imageBytes,
    );

    entries.add(entry);
    await _writeIndexEntries(entries);
  }

  static Future<List<DecryptedBodyPhoto>> loadDecryptedPhotos() async {
    final entries = await _readIndexEntries();
    if (entries.isEmpty) return [];

    final key = await _getOrCreateKey();
    final gcmEncrypter = enc.Encrypter(
      enc.AES(key, mode: enc.AESMode.gcm, padding: null),
    );
    final legacyCbcEncrypter = enc.Encrypter(
      enc.AES(key, mode: enc.AESMode.cbc),
    );

    final List<DecryptedBodyPhoto> result = [];
    final List<EncMap> updatedEntries = [];
    bool needsMigrationWrite = false;

    for (final entry in entries) {
      try {
        final String id = entry['id']?.toString() ?? '';
        final String label = entry['label']?.toString() ?? 'Foto';
        final String createdAtIso = entry['createdAtIso']?.toString() ?? '';
        final String mode = entry['mode']?.toString() ?? 'cbc';
        final iv = enc.IV.fromBase64(entry['iv'].toString());

        enc.Encrypted? cipher;
        final String fileName = entry['fileName']?.toString() ?? '';

        if (!kIsWeb && fileName.isNotEmpty) {
          final dir = await _getPhotoDirectory();
          final file = File('${dir.path}/$fileName');
          if (await file.exists()) {
            cipher = enc.Encrypted(await file.readAsBytes());
          }
        } else if (entry['cipher'] != null) {
          cipher = enc.Encrypted.fromBase64(entry['cipher'].toString());
        }

        if (cipher == null) {
          needsMigrationWrite = true;
          continue;
        }

        final Uint8List bytes = Uint8List.fromList(
          mode == 'gcm'
              ? gcmEncrypter.decryptBytes(cipher, iv: iv)
              : legacyCbcEncrypter.decryptBytes(cipher, iv: iv),
        );

        result.add(
          DecryptedBodyPhoto(
            id: id,
            label: label,
            createdAtIso: createdAtIso,
            bytes: bytes,
          ),
        );

        // Migra automaticamente registros legados (CBC ou base64 no SharedPreferences) para arquivo GCM
        final bool shouldMigrate =
            mode != 'gcm' || (!kIsWeb && fileName.isEmpty);
        if (shouldMigrate) {
          final migrated = await _encryptAndStoreEntry(
            key: key,
            id: id.isNotEmpty
                ? id
                : DateTime.now().microsecondsSinceEpoch.toString(),
            label: label,
            createdAtIso: createdAtIso.isNotEmpty
                ? createdAtIso
                : DateTime.now().toUtc().toIso8601String(),
            imageBytes: bytes,
          );
          updatedEntries.add(migrated);
          needsMigrationWrite = true;
        } else {
          updatedEntries.add(entry);
        }
      } catch (e) {
        debugPrint('Erro ao descriptografar foto corporal: $e');
        updatedEntries.add(entry);
      }
    }

    if (needsMigrationWrite) {
      await _writeIndexEntries(updatedEntries);
    }

    return result;
  }

  static Future<void> removePhotoById(String id) async {
    final entries = await _readIndexEntries();
    final removed = entries.where((e) => e['id']?.toString() == id).toList();
    entries.removeWhere((e) => e['id']?.toString() == id);
    await _writeIndexEntries(entries);

    if (!kIsWeb) {
      try {
        final dir = await _getPhotoDirectory();
        for (final item in removed) {
          final fileName = item['fileName']?.toString() ?? '';
          if (fileName.isNotEmpty) {
            final file = File('${dir.path}/$fileName');
            if (await file.exists()) {
              await file.delete();
            }
          }
        }
      } catch (e) {
        debugPrint('Aviso ao apagar arquivo cifrado: $e');
      }
    }
  }

  static Future<void> clearAllPhotos() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_photosIndexKey);

    if (!kIsWeb) {
      try {
        final dir = await _getPhotoDirectory();
        if (await dir.exists()) {
          await dir.delete(recursive: true);
        }
      } catch (e) {
        debugPrint('Aviso ao limpar diretório de fotos cifradas: $e');
      }
    }
  }
}
