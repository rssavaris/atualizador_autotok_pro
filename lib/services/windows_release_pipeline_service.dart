import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../models/app_config.dart';

class WindowsReleasePipelineService {
  Future<void> buildAndPrepareInstaller({
    required AppConfig config,
    required String version,
    required void Function(String message) onLog,
  }) async {
    _validateConfig(config);

    onLog('Iniciando flutter build windows...');
    final buildCode = await _runFlutterBuild(
      projectDirectory: config.projectDirectory,
      onLog: onLog,
    );
    if (buildCode != 0) {
      throw Exception('flutter build windows falhou (codigo $buildCode).');
    }

    final releaseDirectory = _resolveReleaseDirectory(config);
    if (!await Directory(releaseDirectory).exists()) {
      throw Exception('Pasta Release nao encontrada: $releaseDirectory');
    }
    onLog('Release encontrada em: $releaseDirectory');

    final appDirectory = p.join(config.installerDirectory, 'app');
    await _clearDirectory(appDirectory);
    onLog('Pasta do instalador limpa: $appDirectory');

    await _copyDirectoryContents(
      sourceDirectory: releaseDirectory,
      destinationDirectory: appDirectory,
    );
    onLog('Arquivos da Release copiados para: $appDirectory');

    final setupIssPath = await _findSetupIss(config.installerDirectory);
    if (setupIssPath == null) {
      throw Exception('Arquivo Setup.iss nao encontrado em ${config.installerDirectory}');
    }

    await _updateSetupForVersion(setupIssPath, version);
    onLog('Setup.iss atualizado com AppVersion e OutputDir para versao $version');
  }

  Future<void> compileInstaller({
    required AppConfig config,
    required String version,
    required void Function(String message) onLog,
  }) async {
    _validateConfig(config);

    final setupIssPath = await _findSetupIss(config.installerDirectory);
    if (setupIssPath == null) {
      throw Exception('Arquivo Setup.iss nao encontrado em ${config.installerDirectory}');
    }
    onLog('Setup.iss encontrado: $setupIssPath');
    await _updateSetupForVersion(setupIssPath, version);
    onLog('Setup.iss preparado para outputs/$version');

    onLog('Compilando Setup.iss...');
    final compileCode = await _compileSetupIss(
      setupIssPath: setupIssPath,
      onLog: onLog,
    );
    if (compileCode != 0) {
      throw Exception('Falha ao compilar Setup.iss (codigo $compileCode).');
    }
    onLog('Setup.iss compilado com sucesso.');
  }

  void _validateConfig(AppConfig config) {
    if (config.projectDirectory.trim().isEmpty) {
      throw Exception('Pasta do projeto AutoTok nao configurada.');
    }
    if (config.installerDirectory.trim().isEmpty) {
      throw Exception('Pasta do instalador nao configurada.');
    }
  }

  Future<int> _runFlutterBuild({
    required String projectDirectory,
    required void Function(String message) onLog,
  }) async {
    final process = await Process.start(
      'flutter',
      ['build', 'windows'],
      workingDirectory: projectDirectory,
      runInShell: true,
    );

    process.stdout
        .transform(SystemEncoding().decoder)
        .transform(const LineSplitter())
        .listen((line) => onLog('[build] $line'));
    process.stderr
        .transform(SystemEncoding().decoder)
        .transform(const LineSplitter())
        .listen((line) => onLog('[build] $line'));

    return process.exitCode;
  }

  String _resolveReleaseDirectory(AppConfig config) {
    if (config.releaseDirectory.trim().isNotEmpty) {
      return config.releaseDirectory.trim();
    }
    return p.join(
      config.projectDirectory,
      'build',
      'windows',
      'x64',
      'runner',
      'Release',
    );
  }

  Future<void> _clearDirectory(String directoryPath) async {
    final dir = Directory(directoryPath);
    if (!await dir.exists()) {
      await dir.create(recursive: true);
      return;
    }

    await for (final entity in dir.list(followLinks: false)) {
      await entity.delete(recursive: true);
    }
  }

  Future<void> _copyDirectoryContents({
    required String sourceDirectory,
    required String destinationDirectory,
  }) async {
    final sourceDir = Directory(sourceDirectory);
    final destDir = Directory(destinationDirectory);
    await destDir.create(recursive: true);

    await for (final entity in sourceDir.list(recursive: true, followLinks: false)) {
      final relative = p.relative(entity.path, from: sourceDirectory);
      final destinationPath = p.join(destinationDirectory, relative);

      if (entity is Directory) {
        await Directory(destinationPath).create(recursive: true);
      } else if (entity is File) {
        await File(destinationPath).parent.create(recursive: true);
        await entity.copy(destinationPath);
      }
    }
  }

  Future<String?> _findSetupIss(String installerDirectory) async {
    final rootSetup = File(p.join(installerDirectory, 'Setup.iss'));
    if (await rootSetup.exists()) {
      return rootSetup.path;
    }

    final rootDir = Directory(installerDirectory);
    if (!await rootDir.exists()) {
      return null;
    }

    await for (final entity in rootDir.list(recursive: true, followLinks: false)) {
      if (entity is! File) continue;
      if (p.basename(entity.path).toLowerCase() == 'setup.iss') {
        return entity.path;
      }
    }
    return null;
  }

  Future<void> _updateSetupForVersion(String setupIssPath, String version) async {
    final file = File(setupIssPath);
    final content = await file.readAsString();
    final lines = content.split('\n');
    var foundAppVersion = false;
    var foundOutputDir = false;
    final outputDirValue = 'outputs\\$version';

    for (var i = 0; i < lines.length; i++) {
      final line = lines[i];
      final trimmed = line.trimLeft();
      final leadingSpaces = line.substring(0, line.length - trimmed.length);

      if (trimmed.startsWith('AppVersion')) {
        lines[i] = '${leadingSpaces}AppVersion=$version';
        foundAppVersion = true;
        continue;
      }

      if (trimmed.startsWith('OutputDir')) {
        lines[i] = '${leadingSpaces}OutputDir=$outputDirValue';
        foundOutputDir = true;
      }
    }

    if (!foundAppVersion) {
      throw Exception('Linha AppVersion nao encontrada em $setupIssPath');
    }
    if (!foundOutputDir) {
      throw Exception('Linha OutputDir nao encontrada em $setupIssPath');
    }

    await file.writeAsString(lines.join('\n'));
  }

  Future<int> _compileSetupIss({
    required String setupIssPath,
    required void Function(String message) onLog,
  }) async {
    final isccPath = await _resolveIsccPath();
    if (isccPath == null) {
      throw Exception(
        'ISCC.exe nao encontrado. Instale o Inno Setup 6 ou adicione ISCC no PATH.',
      );
    }

    onLog('Usando ISCC: $isccPath');
    final process = await Process.start(
      isccPath,
      [setupIssPath],
      runInShell: false,
    );

    process.stdout
        .transform(SystemEncoding().decoder)
        .transform(const LineSplitter())
        .listen((line) => onLog('[iscc] $line'));
    process.stderr
        .transform(SystemEncoding().decoder)
        .transform(const LineSplitter())
        .listen((line) => onLog('[iscc] $line'));

    return process.exitCode;
  }

  Future<String?> _resolveIsccPath() async {
    final fromPath = await _whichIsccFromPath();
    if (fromPath != null) {
      return fromPath;
    }

    const common = [
      r'C:\Program Files (x86)\Inno Setup 6\ISCC.exe',
      r'C:\Program Files\Inno Setup 6\ISCC.exe',
    ];

    for (final candidate in common) {
      if (await File(candidate).exists()) {
        return candidate;
      }
    }
    return null;
  }

  Future<String?> _whichIsccFromPath() async {
    try {
      final process = await Process.start(
        'where',
        ['ISCC.exe'],
        runInShell: true,
      );
      final out = await process.stdout.transform(SystemEncoding().decoder).join();
      await process.exitCode;
      final lines = out
          .split(RegExp(r'\r?\n'))
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList();
      return lines.isEmpty ? null : lines.first;
    } catch (_) {
      return null;
    }
  }
}
