import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../models/app_config.dart';

class FtpUploadService {
  Future<void> uploadInstaller({
    required AppConfig config,
    required String version,
    required void Function(String message) onLog,
  }) async {
    _validate(config);

    final localFile = await _resolveLocalInstaller(config, version);
    if (!await localFile.exists()) {
      throw Exception('Arquivo nao encontrado: ${localFile.path}');
    }

    final host = _normalizeHost(config.ftpHost);
    final candidateDirs = _buildRemoteDirCandidates(config.ftpRemoteDirectory);
    onLog('Enviando ${localFile.path}');
    onLog('Host FTP normalizado: $host:${config.ftpPort}');
    onLog('Usuario FTP: ${config.ftpUsername}');
    onLog('Pasta remota configurada: ${config.ftpRemoteDirectory}');
    onLog('Pasta remota resolvida: ${candidateDirs.join(' | ')}');

    String? lastError;
    for (final remoteDir in candidateDirs) {
      final remotePath = remoteDir.isEmpty
          ? 'AutoTokProSetup.exe'
          : '$remoteDir/AutoTokProSetup.exe';
      final remoteUrl = 'ftp://$host:${config.ftpPort}/$remotePath';
      onLog('Tentando destino FTP: $remoteUrl');

      final process = await Process.start(
        'curl',
        [
          '--ftp-create-dirs',
          '--ftp-pasv',
          '-T',
          localFile.path,
          remoteUrl,
          '--user',
          '${config.ftpUsername}:${config.ftpPassword}',
        ],
        runInShell: true,
      );

      process.stdout
          .transform(SystemEncoding().decoder)
          .transform(const LineSplitter())
          .listen((line) => onLog('[ftp] $line'));
      process.stderr
          .transform(SystemEncoding().decoder)
          .transform(const LineSplitter())
          .listen((line) => onLog('[ftp] $line'));

      final code = await process.exitCode;
      if (code != 0) {
        lastError = 'Falha no upload FTP (codigo $code) em $remoteDir';
        onLog('[ftp] $lastError');
        continue;
      }

      await _verifyUploadedFile(
        config: config,
        host: host,
        remoteDir: remoteDir,
        onLog: onLog,
      );
      onLog('Upload FTP concluido com sucesso.');
      return;
    }

    throw Exception(lastError ?? 'Falha no upload FTP.');
  }

  void _validate(AppConfig config) {
    if (config.installerDirectory.trim().isEmpty) {
      throw Exception('Pasta do instalador nao configurada.');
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
    if (config.ftpRemoteDirectory.trim().isEmpty) {
      throw Exception('Pasta remota FTP nao configurada.');
    }
  }

  String _normalizeRemoteDir(String raw) {
    var dir = raw.trim().replaceAll('\\', '/').replaceAll(RegExp(r'^/+'), '');
    if (dir.isEmpty) {
      return '';
    }
    return dir.replaceAll(RegExp(r'/+$'), '');
  }

  String _normalizeHost(String raw) {
    var host = raw.trim();
    host = host.replaceAll(RegExp(r'^\w+://'), '');
    host = host.replaceAll(RegExp(r'/+$'), '');
    return host;
  }

  List<String> _buildRemoteDirCandidates(String raw) {
    final normalized = _normalizeRemoteDir(raw);
    final parts = normalized
        .split('/')
        .map((p) => p.trim())
        .where((p) => p.isNotEmpty)
        .toList();
    if (parts.isEmpty) {
      return const ['downloads'];
    }
    return [parts.last];
  }

  Future<void> _verifyUploadedFile({
    required AppConfig config,
    required String host,
    required String remoteDir,
    required void Function(String message) onLog,
  }) async {
    final listUrl = remoteDir.isEmpty
        ? 'ftp://$host:${config.ftpPort}/'
        : 'ftp://$host:${config.ftpPort}/$remoteDir/';
    final process = await Process.start(
      'curl',
      [
        '--silent',
        '--show-error',
        '--list-only',
        listUrl,
        '--user',
        '${config.ftpUsername}:${config.ftpPassword}',
      ],
      runInShell: true,
    );
    final output = await process.stdout.transform(SystemEncoding().decoder).join();
    final err = await process.stderr.transform(SystemEncoding().decoder).join();
    final code = await process.exitCode;
    if (code != 0) {
      onLog('[ftp] Aviso: nao foi possivel listar diretorio remoto ($code): ${err.trim()}');
      return;
    }

    final files = const LineSplitter().convert(output);
    if (files.any((f) => f.trim() == 'AutoTokProSetup.exe')) {
      onLog('Arquivo confirmado no servidor FTP: $listUrl' 'AutoTokProSetup.exe');
    } else {
      onLog('[ftp] Aviso: upload retornou sucesso, mas arquivo nao apareceu na listagem de $listUrl');
    }
  }

  Future<File> _resolveLocalInstaller(AppConfig config, String version) async {
    final fromVersionFolder = File(
      p.join(
        config.installerDirectory,
        'outputs',
        version,
        'AutoTokProSetup.exe',
      ),
    );
    if (await fromVersionFolder.exists()) {
      return fromVersionFolder;
    }

    // Fallback para compatibilidade com estrutura antiga.
    return File(p.join(config.installerDirectory, 'AutoTokProSetup.exe'));
  }
}
