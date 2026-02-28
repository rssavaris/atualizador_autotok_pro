import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';

import '../models/app_config.dart';

class ConfigStore {
  static const _key = 'app_config';

  Future<AppConfig> load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (raw == null || raw.isEmpty) {
      return AppConfig.empty();
    }

    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      return _migrateLegacyFtpConfig(AppConfig.fromMap(map));
    } catch (_) {
      return AppConfig.empty();
    }
  }

  Future<void> save(AppConfig config) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = jsonEncode(config.toMap());
    await prefs.setString(_key, raw);
  }

  AppConfig _migrateLegacyFtpConfig(AppConfig config) {
    var host = config.ftpHost.trim();
    host = host
        .replaceFirst(RegExp(r'^\w+://'), '')
        .replaceAll(RegExp(r'/+$'), '');

    final normalized = config.ftpRemoteDirectory.trim().replaceAll('\\', '/');
    final parts = normalized
        .split('/')
        .map((p) => p.trim())
        .where((p) => p.isNotEmpty)
        .toList();
    final remoteDir = parts.isEmpty ? 'downloads' : parts.last;

    var publicUrl = config.back4appDefaultInstallerUrl.trim();
    if (publicUrl.isEmpty) {
      publicUrl =
          'https://autotokpro.com.br/public_html/downloads/AutoTokProSetup.exe';
    }

    var versionNotesDirectory = config.versionNotesDirectory.trim();
    if (versionNotesDirectory.isEmpty &&
        config.projectDirectory.trim().isNotEmpty) {
      final detected = p.join(
        config.projectDirectory.trim(),
        'docs',
        'version_notes',
      );
      if (Directory(detected).existsSync()) {
        versionNotesDirectory = detected;
      }
    }

    final webRemoteDirectory = _normalizeWebRemoteDir(
      config.webRemoteDirectory,
    );

    return config.copyWith(
      ftpHost: host,
      ftpRemoteDirectory: remoteDir,
      back4appDefaultInstallerUrl: publicUrl,
      versionNotesDirectory: versionNotesDirectory,
      webRemoteDirectory: webRemoteDirectory,
    );
  }

  String _normalizeWebRemoteDir(String raw) {
    final parts = raw
        .trim()
        .replaceAll('\\', '/')
        .replaceAll(RegExp(r'^/+'), '')
        .replaceAll(RegExp(r'/+$'), '')
        .split('/')
        .map((p) => p.trim())
        .where((p) => p.isNotEmpty)
        .toList();
    if (parts.isEmpty) {
      return '';
    }

    final allPublicHtml = parts.every(
      (part) => part.toLowerCase() == 'public_html',
    );
    if (allPublicHtml) {
      // Em contas Hostinger, o FTP geralmente ja abre dentro de public_html.
      return '';
    }

    return parts.join('/');
  }
}
