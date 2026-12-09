import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:url_launcher/url_launcher.dart';
import '../theme/gym_theme.dart';

typedef UpdateMap = Map<String, dynamic>;

class AppUpdateInfo {
  final bool hasUpdate;
  final String currentVersion;
  final String latestVersion;
  final String releaseNotes;
  final String downloadUrl;
  final String releaseUrl;

  const AppUpdateInfo({
    required this.hasUpdate,
    required this.currentVersion,
    required this.latestVersion,
    required this.releaseNotes,
    required this.downloadUrl,
    required this.releaseUrl,
  });
}

class AppUpdateService {
  static const String currentVersion = '1.3.0';
  static const String githubOwner = 'Samf268';
  static const String githubRepo = 'GYM';

  static Future<AppUpdateInfo?> checkForUpdate() async {
    final latestUri = Uri.https(
      'api.github.com',
      '/repos/$githubOwner/$githubRepo/releases/latest',
    );

    try {
      var response = await http.get(
        latestUri,
        headers: {'Accept': 'application/vnd.github+json'},
      ).timeout(const Duration(seconds: 10));

      UpdateMap? data;

      if (response.statusCode == 200) {
        data = UpdateMap.from(jsonDecode(response.body) as Map);
      } else if (response.statusCode == 404) {
        // Fallback caso ainda nao haja release marcado como "latest"
        final listUri = Uri.https(
          'api.github.com',
          '/repos/$githubOwner/$githubRepo/releases',
          {'per_page': '1'},
        );
        final listResp = await http.get(
          listUri,
          headers: {'Accept': 'application/vnd.github+json'},
        ).timeout(const Duration(seconds: 10));

        if (listResp.statusCode == 200) {
          final decoded = jsonDecode(listResp.body);
          if (decoded is List && decoded.isNotEmpty && decoded.first is Map) {
            data = UpdateMap.from(decoded.first as Map);
          } else {
            return const AppUpdateInfo(
              hasUpdate: false,
              currentVersion: currentVersion,
              latestVersion: currentVersion,
              releaseNotes: '',
              downloadUrl: '',
              releaseUrl: '',
            );
          }
        }
      }

      if (data == null) return null;

      final String rawTag = (data['tag_name'] ?? '').toString().trim();
      final String latest = rawTag.replaceFirst(RegExp(r'^[vV]'), '');
      if (latest.isEmpty) return null;

      String apkUrl = '';
      if (data['assets'] is List) {
        for (final asset in (data['assets'] as List)) {
          if (asset is Map) {
            final String name = (asset['name'] ?? '').toString().toLowerCase();
            if (name.endsWith('.apk')) {
              apkUrl = (asset['browser_download_url'] ?? '').toString();
              break;
            }
          }
        }
      }

      final String htmlUrl = (data['html_url'] ?? '').toString();
      final String notes = (data['body'] ?? '').toString().trim();

      return AppUpdateInfo(
        hasUpdate: _isNewerVersion(latest, currentVersion),
        currentVersion: currentVersion,
        latestVersion: latest,
        releaseNotes: notes.isNotEmpty
            ? notes
            : 'Melhorias de desempenho, visual e estabilidade.',
        downloadUrl: apkUrl.isNotEmpty ? apkUrl : htmlUrl,
        releaseUrl: htmlUrl,
      );
    } catch (e) {
      debugPrint('Erro ao verificar atualizacao OTA: $e');
      return null;
    }
  }

  static bool _isNewerVersion(String latest, String current) {
    final List<int> lParts = latest
        .split('.')
        .map((p) => int.tryParse(p.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0)
        .toList();
    final List<int> cParts = current
        .split('.')
        .map((p) => int.tryParse(p.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0)
        .toList();

    final int maxLen =
        lParts.length > cParts.length ? lParts.length : cParts.length;
    for (int i = 0; i < maxLen; i++) {
      final int l = i < lParts.length ? lParts[i] : 0;
      final int c = i < cParts.length ? cParts[i] : 0;
      if (l > c) return true;
      if (l < c) return false;
    }
    return false;
  }

  static Future<void> openDownload(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null) return;
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  static Future<void> showUpdateDialog(
    BuildContext context,
    AppUpdateInfo info,
  ) async {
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
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: c.accentSoft,
                shape: BoxShape.circle,
              ),
              child: Icon(LucideIcons.downloadCloud, color: c.accent, size: 20),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('Nova versão disponível', style: GymText.headline(c)),
                  Text(
                    'v${info.currentVersion} → v${info.latestVersion}',
                    style: GymTheme.tabular(
                      GymText.caption1(c).copyWith(color: c.accent),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 240, maxWidth: 420),
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text('Novidades desta atualização:', style: GymText.caption1(c)),
                const SizedBox(height: 8),
                Text(
                  info.releaseNotes,
                  style: GymText.subhead(c).copyWith(color: c.textPrimary),
                ),
              ],
            ),
          ),
        ),
        actionsPadding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        actions: [
          Row(
            children: [
              Expanded(
                child: TextButton(
                  onPressed: () => Navigator.pop(dialogContext),
                  style: GymButtons.gray(c),
                  child: const Text('Depois'),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: () {
                    Navigator.pop(dialogContext);
                    openDownload(info.downloadUrl);
                  },
                  icon: const Icon(LucideIcons.download, size: 17),
                  label: const Text('Baixar APK'),
                  style: GymButtons.filled(c),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
