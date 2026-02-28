import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../models/app_config.dart';

class WebReleasePipelineService {
  Future<void> buildWeb({
    required AppConfig config,
    required void Function(String message) onLog,
  }) async {
    final projectDirectory = config.webProjectDirectory.trim();
    if (projectDirectory.isEmpty) {
      throw Exception('Pasta do projeto Web nao configurada.');
    }

    final projectDir = Directory(projectDirectory);
    if (!await projectDir.exists()) {
      throw Exception('Pasta do projeto Web nao encontrada: $projectDirectory');
    }

    onLog('Iniciando flutter build web...');
    final process = await Process.start(
      'flutter',
      ['build', 'web'],
      workingDirectory: projectDirectory,
      runInShell: true,
    );

    process.stdout
        .transform(SystemEncoding().decoder)
        .transform(const LineSplitter())
        .listen((line) => onLog('[build-web] $line'));
    process.stderr
        .transform(SystemEncoding().decoder)
        .transform(const LineSplitter())
        .listen((line) => onLog('[build-web] $line'));

    final code = await process.exitCode;
    if (code != 0) {
      throw Exception('flutter build web falhou (codigo $code).');
    }

    final buildPath = p.join(projectDirectory, 'build', 'web');
    if (!await Directory(buildPath).exists()) {
      throw Exception('Build web nao encontrado em: $buildPath');
    }

    onLog('Build web concluido: $buildPath');
  }
}
