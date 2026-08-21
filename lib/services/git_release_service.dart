import 'dart:convert';
import 'dart:io';
import 'dart:async';

import 'package:path/path.dart' as p;

import '../models/app_config.dart';

class GitReleaseService {
  static const _defaultTimeout = Duration(minutes: 3);

  Future<void> commitAndPushRelease({
    required AppConfig config,
    required String version,
    required String updateNote,
    required void Function(String message) onLog,
  }) async {
    final projectDirectory = config.projectDirectory.trim();
    if (projectDirectory.isEmpty) {
      throw Exception('Pasta do projeto AutoTok nao configurada.');
    }

    final projectDir = Directory(projectDirectory);
    if (!await projectDir.exists()) {
      throw Exception('Pasta do projeto nao encontrada: $projectDirectory');
    }

    final gitDir = Directory(p.join(projectDirectory, '.git'));
    if (!await gitDir.exists()) {
      throw Exception('Repositorio Git nao encontrado em: $projectDirectory');
    }

    final gitPath = await _resolveGitPath();
    if (gitPath == null) {
      throw Exception('Git nao encontrado. Instale o Git ou adicione no PATH.');
    }

    onLog('Repositorio alvo do Git: $projectDirectory');
    onLog('Usando Git: $gitPath');

    onLog(
      'Git 1/3: adicionando arquivos de source (lib/ pubspec.yaml pubspec.lock)',
    );
    await _runGit(
      gitPath: gitPath,
      projectDirectory: projectDirectory,
      args: ['add', '--', 'lib/', 'pubspec.yaml', 'pubspec.lock'],
      onLog: onLog,
    );

    onLog('Git 2/3: verificando alteracoes pendentes');
    final hasChanges = await _hasStagedOrWorkingChanges(
      gitPath: gitPath,
      projectDirectory: projectDirectory,
      onLog: onLog,
    );
    if (!hasChanges) {
      onLog('Nenhuma alteracao para commit.');
      return;
    }

    onLog('Git 3/3: criando commit');
    final body = updateNote.trim().isEmpty
        ? 'Atualizacao da versao $version.'
        : updateNote.trim();
    // Mensagem vai por ARQUIVO (-F), nunca por argumento: o CreateProcess do
    // Windows corta a linha de comando em ~32k chars, e uma nota de release
    // longa estourava com "O nome do arquivo ou a extensão é muito grande"
    // (aconteceu em 21/08/2026 com as notas do redesign de temas).
    final msgFile = File(
      '${Directory.systemTemp.path}${Platform.pathSeparator}autotok_release_msg.txt',
    );
    await msgFile.writeAsString('${version.trim()}\n\n$body');
    try {
      await _runGit(
        gitPath: gitPath,
        projectDirectory: projectDirectory,
        args: ['commit', '-F', msgFile.path],
        onLog: onLog,
      );

      final tagName = 'v${version.trim()}';
      final tagExists = await _tagExists(
        gitPath: gitPath,
        projectDirectory: projectDirectory,
        tagName: tagName,
      );
      if (tagExists) {
        onLog('Tag $tagName ja existe. Pulando criacao de tag.');
      } else {
        onLog('Git tag: criando tag $tagName');
        await _runGit(
          gitPath: gitPath,
          projectDirectory: projectDirectory,
          args: ['tag', '-a', tagName, '-F', msgFile.path],
          onLog: onLog,
        );
      }

      onLog('Git push: enviando para remoto');
      await _runGit(
        gitPath: gitPath,
        projectDirectory: projectDirectory,
        args: ['push', '--verbose'],
        onLog: onLog,
        timeout: const Duration(minutes: 5),
      );
      await _runGit(
        gitPath: gitPath,
        projectDirectory: projectDirectory,
        args: ['push', 'origin', tagName],
        onLog: onLog,
        timeout: const Duration(minutes: 5),
      );
    } finally {
      try {
        await msgFile.delete();
      } catch (_) {}
    }
  }

  Future<bool> _hasStagedOrWorkingChanges({
    required String gitPath,
    required String projectDirectory,
    required void Function(String message) onLog,
  }) async {
    final process = await Process.start(
      gitPath,
      ['status', '--porcelain'],
      workingDirectory: projectDirectory,
      runInShell: false,
      environment: _gitEnvironment(),
    );

    final stdoutBuffer = StringBuffer();
    final stderrBuffer = StringBuffer();

    process.stdout
        .transform(SystemEncoding().decoder)
        .transform(const LineSplitter())
        .listen((line) {
          stdoutBuffer.writeln(line);
          onLog('[git] $line');
        });
    process.stderr
        .transform(SystemEncoding().decoder)
        .transform(const LineSplitter())
        .listen((line) {
          stderrBuffer.writeln(line);
          onLog('[git] $line');
        });

    final exitCode = await process.exitCode.timeout(
      _defaultTimeout,
      onTimeout: () {
        process.kill(ProcessSignal.sigterm);
        throw TimeoutException('Timeout ao executar git status.');
      },
    );
    if (exitCode != 0) {
      final error = stderrBuffer.toString().trim();
      throw Exception(
        error.isEmpty
            ? 'Falha ao verificar status do git (codigo $exitCode).'
            : error,
      );
    }

    return stdoutBuffer.toString().trim().isNotEmpty;
  }

  Future<void> _runGit({
    required String gitPath,
    required String projectDirectory,
    required List<String> args,
    required void Function(String message) onLog,
    Duration timeout = _defaultTimeout,
  }) async {
    onLog('[git] comando: git ${args.join(' ')}');
    final process = await Process.start(
      gitPath,
      args,
      workingDirectory: projectDirectory,
      runInShell: false,
      environment: _gitEnvironment(),
    );

    final stderrBuffer = StringBuffer();
    process.stdout
        .transform(SystemEncoding().decoder)
        .transform(const LineSplitter())
        .listen((line) => onLog('[git] $line'));
    process.stderr
        .transform(SystemEncoding().decoder)
        .transform(const LineSplitter())
        .listen((line) {
          stderrBuffer.writeln(line);
          onLog('[git] $line');
        });

    final exitCode = await process.exitCode.timeout(
      timeout,
      onTimeout: () {
        process.kill(ProcessSignal.sigterm);
        throw TimeoutException('Timeout ao executar git ${args.join(' ')}.');
      },
    );
    if (exitCode != 0) {
      final error = stderrBuffer.toString().trim();
      throw Exception(
        error.isEmpty
            ? 'Comando git falhou: ${args.join(' ')} (codigo $exitCode).'
            : error,
      );
    }
  }

  Future<String?> _resolveGitPath() async {
    final githubDesktopCandidates = await _githubDesktopGitCandidates();

    const common = [
      r'C:\Program Files\Git\bin\git.exe',
      r'C:\Program Files\Git\cmd\git.exe',
      r'C:\Program Files (x86)\Git\bin\git.exe',
      r'C:\Program Files (x86)\Git\cmd\git.exe',
      r'C:\flutter\flutter\bin\mingit\cmd\git.exe',
      r'C:\flutter\flutter\bin\mingit\mingw64\bin\git.exe',
    ];

    for (final candidate in [...githubDesktopCandidates, ...common]) {
      if (await File(candidate).exists()) {
        return candidate;
      }
    }

    try {
      final process = await Process.start('where', ['git'], runInShell: true);
      final output = await utf8.decodeStream(process.stdout);
      final exitCode = await process.exitCode;
      if (exitCode != 0) {
        return null;
      }
      final first = output
          .split(RegExp(r'\r?\n'))
          .map((line) => line.trim())
          .firstWhere((line) => line.isNotEmpty, orElse: () => '');
      return first.isEmpty ? null : first;
    } catch (_) {
      return null;
    }
  }

  Future<bool> _tagExists({
    required String gitPath,
    required String projectDirectory,
    required String tagName,
  }) async {
    final process = await Process.start(
      gitPath,
      ['tag', '--list', tagName],
      workingDirectory: projectDirectory,
      runInShell: false,
      environment: _gitEnvironment(),
    );
    final output = await utf8.decodeStream(process.stdout);
    final exitCode = await process.exitCode.timeout(
      _defaultTimeout,
      onTimeout: () {
        process.kill(ProcessSignal.sigterm);
        throw TimeoutException('Timeout ao verificar tag no git.');
      },
    );
    if (exitCode != 0) {
      return false;
    }
    return output
        .split(RegExp(r'\r?\n'))
        .map((line) => line.trim())
        .any((line) => line == tagName);
  }

  Map<String, String> _gitEnvironment() {
    return const {'GIT_TERMINAL_PROMPT': '0', 'GCM_INTERACTIVE': 'never'};
  }

  Future<List<String>> _githubDesktopGitCandidates() async {
    final localAppData = Platform.environment['LOCALAPPDATA'] ?? '';
    if (localAppData.isEmpty) {
      return const [];
    }

    final root = Directory(p.join(localAppData, 'GitHubDesktop'));
    if (!await root.exists()) {
      return const [];
    }

    final appDirs = <Directory>[];
    await for (final entity in root.list(followLinks: false)) {
      if (entity is! Directory) {
        continue;
      }
      final name = p.basename(entity.path).toLowerCase();
      if (name.startsWith('app-')) {
        appDirs.add(entity);
      }
    }

    appDirs.sort((a, b) => b.path.compareTo(a.path));

    final candidates = <String>[];
    for (final dir in appDirs) {
      candidates.add(
        p.join(dir.path, 'resources', 'app', 'git', 'cmd', 'git.exe'),
      );
      candidates.add(
        p.join(
          dir.path,
          'resources',
          'app',
          'git',
          'mingw64',
          'bin',
          'git.exe',
        ),
      );
    }
    return candidates;
  }
}
