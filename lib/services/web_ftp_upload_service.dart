import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../models/app_config.dart';

class WebFtpUploadService {
  Future<void> uploadBuild({
    required AppConfig config,
    required void Function(String message) onLog,
  }) async {
    _validate(config);

    final projectDirectory = config.webProjectDirectory.trim();
    final buildDirectory = Directory(p.join(projectDirectory, 'build', 'web'));
    if (!await buildDirectory.exists()) {
      throw Exception('Build web nao encontrado. Rode a compilacao antes.');
    }

    final host = _normalizeHost(config.ftpHost);
    final target = _parseRemoteTarget(config.webRemoteDirectory);

    onLog('Iniciando upload Web FTP...');
    onLog('Host FTP: $host:${config.ftpPort}');
    onLog('Diretorio remoto Web: ${target.displayPath}');

    await _ensureRemoteDirectory(
      host: host,
      port: config.ftpPort,
      username: config.ftpUsername,
      password: config.ftpPassword,
      target: target,
      onLog: onLog,
    );

    final files = <File>[];
    await for (final entity in buildDirectory.list(
      recursive: true,
      followLinks: false,
    )) {
      if (entity is File) {
        files.add(entity);
      }
    }

    if (files.isEmpty) {
      throw Exception('Nenhum arquivo encontrado em ${buildDirectory.path}.');
    }

    onLog('Arquivos para upload: ${files.length}');

    for (var i = 0; i < files.length; i++) {
      final localFile = files[i];
      final relative = p
          .relative(localFile.path, from: buildDirectory.path)
          .replaceAll('\\', '/');
      final remotePath = target.baseDirectory.isEmpty
          ? relative
          : '${target.baseDirectory}/$relative';
      final remoteUrl = _buildFtpUrl(host, config.ftpPort, remotePath);

      onLog('[${i + 1}/${files.length}] Enviando $relative');

      final process = await Process.start('curl', [
        '--ftp-create-dirs',
        '--ftp-pasv',
        ..._cwdQuotes(target.upLevels),
        '-T',
        localFile.path,
        remoteUrl,
        '--user',
        '${config.ftpUsername}:${config.ftpPassword}',
      ], runInShell: true);

      process.stdout
          .transform(SystemEncoding().decoder)
          .transform(const LineSplitter())
          .listen((line) => onLog('[ftp-web] $line'));
      process.stderr
          .transform(SystemEncoding().decoder)
          .transform(const LineSplitter())
          .listen((line) => onLog('[ftp-web] $line'));

      final code = await process.exitCode;
      if (code != 0) {
        throw Exception('Falha no upload de $relative (codigo $code).');
      }
    }

    onLog('Upload Web FTP concluido com sucesso.');
  }

  void _validate(AppConfig config) {
    if (config.webProjectDirectory.trim().isEmpty) {
      throw Exception('Pasta do projeto Web nao configurada.');
    }
    if (config.ftpHost.trim().isEmpty) {
      throw Exception('Host FTP nao configurado.');
    }
    if (config.ftpPort <= 0) {
      throw Exception('Porta FTP invalida.');
    }
    if (config.ftpUsername.trim().isEmpty) {
      throw Exception('Usuario FTP nao configurado.');
    }
    if (config.ftpPassword.trim().isEmpty) {
      throw Exception('Senha FTP nao configurada.');
    }
  }

  String _normalizeHost(String raw) {
    var host = raw.trim();
    host = host.replaceFirst(RegExp(r'^\w+://'), '');
    return host.replaceAll(RegExp(r'/+$'), '');
  }

  _WebRemoteTarget _parseRemoteTarget(String raw) {
    var value = raw.trim().replaceAll('\\', '/');

    var upLevels = 0;
    while (value.startsWith('../')) {
      upLevels += 1;
      value = value.substring(3);
    }

    final parts = value
        .replaceAll(RegExp(r'^/+'), '')
        .replaceAll(RegExp(r'/+$'), '')
        .split('/')
        .map((part) => part.trim())
        .where((part) => part.isNotEmpty)
        .toList();

    if (parts.isEmpty) {
      return _WebRemoteTarget(upLevels: upLevels, baseDirectory: '');
    }

    final allPublicHtml = parts.every(
      (part) => part.toLowerCase() == 'public_html',
    );
    if (allPublicHtml) {
      return _WebRemoteTarget(upLevels: upLevels, baseDirectory: '');
    }

    return _WebRemoteTarget(upLevels: upLevels, baseDirectory: parts.join('/'));
  }

  String _buildFtpUrl(String host, int port, String remotePath) {
    final encodedPath = remotePath
        .split('/')
        .map(Uri.encodeComponent)
        .join('/');
    return 'ftp://$host:$port/$encodedPath';
  }

  List<String> _cwdQuotes(int upLevels) {
    if (upLevels <= 0) {
      return const [];
    }

    final args = <String>[];
    for (var i = 0; i < upLevels; i++) {
      args
        ..add('--quote')
        ..add('CWD ..');
    }
    return args;
  }

  Future<void> _ensureRemoteDirectory({
    required String host,
    required int port,
    required String username,
    required String password,
    required _WebRemoteTarget target,
    required void Function(String message) onLog,
  }) async {
    final segments = target.baseDirectory
        .split('/')
        .map((segment) => segment.trim())
        .where((segment) => segment.isNotEmpty)
        .toList();

    if (segments.isEmpty) {
      return;
    }

    var current = '';
    for (final segment in segments) {
      current = current.isEmpty ? segment : '$current/$segment';
      final process = await Process.start('curl', [
        '--silent',
        '--show-error',
        '--ftp-pasv',
        '--user',
        '$username:$password',
        ..._cwdQuotes(target.upLevels),
        '--quote',
        'MKD $current',
        'ftp://$host:$port/',
      ], runInShell: true);

      final out = await process.stdout
          .transform(SystemEncoding().decoder)
          .join();
      final err = await process.stderr
          .transform(SystemEncoding().decoder)
          .join();
      final code = await process.exitCode;

      if (code != 0) {
        final lowerErr = err.toLowerCase();
        final alreadyExists =
            lowerErr.contains('exist') || lowerErr.contains('550');
        if (alreadyExists) {
          onLog('[ftp-web] Diretorio ja existe: $current');
          continue;
        }

        onLog(
          '[ftp-web] Aviso ao criar pasta $current (codigo $code): ${err.trim()}',
        );
      } else if (out.trim().isNotEmpty) {
        onLog('[ftp-web] ${out.trim()}');
      }
    }
  }
}

class _WebRemoteTarget {
  const _WebRemoteTarget({required this.upLevels, required this.baseDirectory});

  final int upLevels;
  final String baseDirectory;

  String get displayPath {
    final prefix = upLevels > 0 ? '../' * upLevels : '';
    if (baseDirectory.isEmpty) {
      return prefix.isEmpty ? '(raiz do FTP)' : prefix;
    }
    return '$prefix$baseDirectory';
  }
}
