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
  final String? errorMessage;

  const AppUpdateInfo({
    required this.hasUpdate,
    required this.currentVersion,
    required this.latestVersion,
    required this.releaseNotes,
    required this.downloadUrl,
    required this.releaseUrl,
    this.errorMessage,
  });

  factory AppUpdateInfo.error(String message) => AppUpdateInfo(
        hasUpdate: false,
        currentVersion: AppUpdateService.currentVersion,
        latestVersion: AppUpdateService.currentVersion,
        releaseNotes: '',
        downloadUrl: '',
        releaseUrl: '',
        errorMessage: message,
      );
}

class AppUpdateService {
  static const String currentVersion = '1.4.2';
  static const String githubOwner = 'Samf268';
  static const String githubRepo = 'GYM';

  static Map<String, String> get _apiHeaders => {
        'Accept': 'application/vnd.github+json',
        'User-Agent': 'GymTracker-App/$currentVersion',
        'X-GitHub-Api-Version': '2022-11-28',
      };

  static Future<AppUpdateInfo?> checkForUpdate() async {
    final latestUri = Uri.https(
      'api.github.com',
      '/repos/$githubOwner/$githubRepo/releases/latest',
    );

    try {
      final response = await http
          .get(latestUri, headers: _apiHeaders)
          .timeout(const Duration(seconds: 10));

      if (response.statusCode == 200) {
        final data = UpdateMap.from(jsonDecode(response.body) as Map);
        return _parseReleaseJson(data);
      }

      // 403 (rate limit no 5G) ou 404 (privado ou sem release "latest"): tenta via redirect HTML
      final fallback = await _checkViaWebRedirect();
      if (fallback != null) return fallback;

      if (response.statusCode == 403) {
        return AppUpdateInfo.error(
          'Limite temporário da API do GitHub atingido (HTTP 403). Tente novamente em alguns minutos.',
        );
      }
      if (response.statusCode == 404) {
        return AppUpdateInfo.error(
          'Release não encontrado (HTTP 404). Verifique se o repositório $githubOwner/$githubRepo é público.',
        );
      }
      return AppUpdateInfo.error(
        'GitHub retornou erro HTTP ${response.statusCode}.',
      );
    } catch (e) {
      debugPrint('Erro ao verificar atualização OTA via API: $e');
      // Mesmo se a API falhar, tenta o redirect direto do github.com
      final fallback = await _checkViaWebRedirect();
      if (fallback != null) return fallback;

      return AppUpdateInfo.error(
        'Não foi possível conectar ao GitHub. Verifique sua conexão com a internet.',
      );
    }
  }

  /// Fallback sem rate limit da API: lê o redirect 302 de github.com/<owner>/<repo>/releases/latest
  static Future<AppUpdateInfo?> _checkViaWebRedirect() async {
    final client = http.Client();
    try {
      final req = http.Request(
        'GET',
        Uri.https('github.com', '/$githubOwner/$githubRepo/releases/latest'),
      )
        ..followRedirects = false
        ..headers['User-Agent'] = 'GymTracker-App/$currentVersion';

      final streamed =
          await client.send(req).timeout(const Duration(seconds: 10));
      final String location = streamed.headers['location'] ?? '';

      // Repositório privado redireciona para /login ou retorna 404
      if (location.contains('/login') || streamed.statusCode == 404) {
        return AppUpdateInfo.error(
          'O repositório $githubOwner/$githubRepo está privado no GitHub. Torne-o público para baixar atualizações OTA.',
        );
      }

      if (location.contains('/releases/tag/')) {
        final String rawTag = location.split('/releases/tag/').last.trim();
        final String latest = rawTag.replaceFirst(RegExp(r'^[vV]'), '');
        if (latest.isEmpty) return null;

        final String directApk = Uri.https(
          'github.com',
          '/$githubOwner/$githubRepo/releases/download/$rawTag/GymTracker-$rawTag.apk',
        ).toString();

        return AppUpdateInfo(
          hasUpdate: _isNewerVersion(latest, currentVersion),
          currentVersion: currentVersion,
          latestVersion: latest,
          releaseNotes:
              'Nova versão $rawTag publicada nos Releases do GitHub.',
          downloadUrl: directApk,
          releaseUrl: location,
        );
      }

      // Redirecionou para /releases sem tag: repositório público, mas sem release publicado ainda
      if (location.endsWith('/releases')) {
        return const AppUpdateInfo(
          hasUpdate: false,
          currentVersion: currentVersion,
          latestVersion: currentVersion,
          releaseNotes: '',
          downloadUrl: '',
          releaseUrl: '',
        );
      }
      return null;
    } catch (e) {
      debugPrint('Erro no fallback web OTA: $e');
      return null;
    } finally {
      client.close();
    }
  }

  static AppUpdateInfo? _parseReleaseJson(UpdateMap data) {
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
                child: GymGlassButton(
                  onPressed: () {
                    Navigator.pop(dialogContext);
                    openDownload(info.downloadUrl);
                  },
                  icon: LucideIcons.download,
                  label: 'Baixar APK',
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
