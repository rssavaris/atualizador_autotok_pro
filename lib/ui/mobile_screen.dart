import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../models/app_config.dart';
import '../services/config_store.dart';
import '../services/git_release_service.dart';
import '../services/mobile_atlas_service.dart';
import '../services/mobile_upload_service.dart';
import '../services/version_file_service.dart';
import '../services/version_signer.dart';

enum _VersionPart { major, minor, patch }

class MobileScreen extends StatefulWidget {
  const MobileScreen({super.key});

  @override
  State<MobileScreen> createState() => _MobileScreenState();
}

class _MobileScreenState extends State<MobileScreen> {
  final _configStore = ConfigStore();
  final _versionFileService = VersionFileService();
  final _versionSigner = VersionSigner();
  final _uploadService = MobileUploadService();
  final _atlasService = MobileAtlasService();
  final _gitReleaseService = GitReleaseService();

  List<int> _version = [1, 0, 0, 0];
  final List<List<int>> _history = [];
  AppConfig _config = AppConfig.empty();
  bool _isLoading = true;

  bool _isSigning = false;
  bool _isBuilding = false;
  bool _isUploading = false;
  bool _isPublishing = false;
  bool _isCommitting = false;
  bool _isRunningFull = false;

  bool _showLogs = false;
  String? _pipelineStatus;
  final List<_LogEntry> _pipelineLogs = [];

  bool get _isBusy =>
      _isSigning ||
      _isBuilding ||
      _isUploading ||
      _isPublishing ||
      _isCommitting ||
      _isRunningFull;

  @override
  void initState() {
    super.initState();
    _loadConfigAndVersion();
  }

  String get _versionText => _version.join('.');
  String get _nextBuildText =>
      [_version[0], _version[1], _version[2], _version[3] + 1].join('.');

  Future<void> _loadConfigAndVersion() async {
    final config = await _configStore.load();
    List<int> version = _version;

    final versionInfoPath = _resolveVersionInfoPath(config);
    if (versionInfoPath != null && await File(versionInfoPath).exists()) {
      final parsed = await _versionFileService.readVersionParts(versionInfoPath);
      if (parsed != null) version = parsed;
    }

    if (!mounted) return;
    setState(() {
      _config = config;
      _version = version;
      _isLoading = false;
    });
  }

  String? _resolveVersionInfoPath(AppConfig config) {
    if (config.mobileVersionInfoPath.trim().isNotEmpty) {
      return config.mobileVersionInfoPath.trim();
    }
    if (config.mobileProjectDirectory.trim().isEmpty) return null;
    final candidates = [
      p.join(config.mobileProjectDirectory, 'lib', 'app', 'constants', 'version_info.dart'),
      p.join(config.mobileProjectDirectory, 'lib', 'constants', 'version_info.dart'),
      p.join(config.mobileProjectDirectory, 'lib', 'version_info.dart'),
    ];
    for (final c in candidates) {
      if (File(c).existsSync()) return c;
    }
    return null;
  }

  List<int> _nextFor(_VersionPart part) {
    final next = List<int>.from(_version);
    switch (part) {
      case _VersionPart.major:
        next[0] += 1; next[1] = 0; next[2] = 0; next[3] = 0;
      case _VersionPart.minor:
        next[1] += 1; next[2] = 0; next[3] = 0;
      case _VersionPart.patch:
        next[2] += 1; next[3] = 0;
    }
    return next;
  }

  void _applyBump(_VersionPart part) {
    _history.add(List<int>.from(_version));
    setState(() => _version = _nextFor(part));
  }

  void _incrementBuild() {
    _history.add(List<int>.from(_version));
    final next = List<int>.from(_version);
    next[3] += 1;
    setState(() => _version = next);
  }

  void _undoVersion() {
    if (_history.isEmpty) return;
    setState(() => _version = _history.removeLast());
  }

  // ── Etapas ─────────────────────────────────────────────────

  Future<void> _signVersion() async {
    final versionInfoPath = _resolveVersionInfoPath(_config);
    if (_config.pemPath.isEmpty || versionInfoPath == null) {
      _msg('Configure .pem e pasta do projeto mobile na aba Configuracao.');
      return;
    }
    setState(() => _isSigning = true);
    try {
      final sig = await _versionSigner.signVersion(
        version: _versionText,
        pemPath: _config.pemPath,
      );
      await _versionFileService.updateVersionAndSignature(
        filePath: versionInfoPath,
        version: _versionText,
        signature: sig,
      );
      if (!mounted) return;
      _msg('version_info.dart mobile atualizado: $_versionText assinado.');
    } catch (e) {
      if (!mounted) return;
      _msg('Falha ao assinar: $e');
    } finally {
      if (mounted) setState(() => _isSigning = false);
    }
  }

  /// Args do build oficial: release + obfuscacao Dart + simbolos + secrets.
  /// secrets.json fica na raiz do projeto mobile (gitignored) e carrega
  /// PARSE_APP_ID, PARSE_REST_KEY e EXPECTED_SIG_SHA256 via --dart-define.
  static const List<String> _buildArgs = <String>[
    'build',
    'apk',
    '--release',
    '--obfuscate',
    '--split-debug-info=build/symbols',
    '--dart-define-from-file=secrets.json',
  ];

  /// Garante que secrets.json existe antes de buildar — sem ele o app sai
  /// sem chaves (quebra rede) e sem digital (protecao em modo setup).
  Future<void> _verificarSecrets() async {
    final dir = _config.mobileProjectDirectory.trim();
    final f = File(p.join(dir, 'secrets.json'));
    if (!await f.exists()) {
      throw Exception(
        'secrets.json nao encontrado em ${f.path}.\n'
        'Copie secrets.json.example para secrets.json e preencha as chaves '
        '(PARSE_APP_ID, PARSE_REST_KEY, EXPECTED_SIG_SHA256).',
      );
    }
  }

  Future<void> _buildApk() async {
    if (_isBuilding) return;
    if (_config.mobileProjectDirectory.trim().isEmpty) {
      _msg('Pasta do projeto mobile nao configurada.');
      return;
    }
    setState(() {
      _isBuilding = true;
      _pipelineStatus = 'Executando flutter build apk --release --obfuscate...';
      _pipelineLogs.clear();
      _showLogs = true;
    });
    _log('Build APK iniciado', _LogType.step);
    try {
      await _verificarSecrets();
      final flutterExe = await _resolveFlutter();
      if (flutterExe == null) {
        throw Exception('flutter nao encontrado no PATH.');
      }

      final process = await Process.start(
        flutterExe,
        _buildArgs,
        workingDirectory: _config.mobileProjectDirectory.trim(),
        runInShell: false,
      );

      process.stdout
          .transform(SystemEncoding().decoder)
          .transform(const LineSplitter())
          .listen((line) {
        _logFromService(line);
      });
      process.stderr
          .transform(SystemEncoding().decoder)
          .transform(const LineSplitter())
          .listen((line) {
        _logFromService(line);
      });

      final exitCode = await process.exitCode.timeout(
        const Duration(minutes: 10),
        onTimeout: () {
          process.kill(ProcessSignal.sigterm);
          throw TimeoutException('Timeout: flutter build apk demorou mais de 10 minutos.');
        },
      );

      if (exitCode != 0) {
        throw Exception('flutter build apk falhou com codigo $exitCode.');
      }

      if (!mounted) return;
      setState(() => _pipelineStatus = 'Build APK concluido.');
      _log('APK gerado com sucesso', _LogType.success);
      _msg('flutter build apk concluido.');
    } catch (e) {
      if (!mounted) return;
      setState(() => _pipelineStatus = 'Falha: $e');
      _log('Falha: $e', _LogType.error);
      _msg('Falha no build: $e');
    } finally {
      if (mounted) setState(() => _isBuilding = false);
    }
  }

  Future<void> _uploadApk() async {
    if (_isUploading) return;
    setState(() {
      _isUploading = true;
      _pipelineStatus = 'Enviando APK via SCP...';
      _pipelineLogs.clear();
      _showLogs = true;
    });
    _log('Upload APK iniciado', _LogType.step);
    try {
      await _uploadService.uploadApk(
        config: _config,
        version: _versionText,
        onLog: _logFromService,
      );
      if (!mounted) return;
      final url = _uploadService.publicApkUrl(_versionText);
      setState(() => _pipelineStatus = 'Upload concluido.');
      _log('Upload OK: $url', _LogType.success);
      _msg('APK enviado para Atlas.');
    } catch (e) {
      if (!mounted) return;
      setState(() => _pipelineStatus = 'Falha: $e');
      _log('Falha: $e', _LogType.error);
      _msg('Falha no upload: $e');
    } finally {
      if (mounted) setState(() => _isUploading = false);
    }
  }

  Future<void> _publishMongo() async {
    if (_isPublishing) return;
    if (_config.pemPath.isEmpty) {
      _msg('Configure a chave .pem na aba Configuracao.');
      return;
    }
    final note = await _showNoteDialog();
    if (note == null) return;

    setState(() {
      _isPublishing = true;
      _pipelineStatus = 'Atualizando VersaoMobile...';
      _pipelineLogs.clear();
      _showLogs = true;
    });
    _log('Publicar no MongoDB iniciado', _LogType.step);
    try {
      final apkUrl = _uploadService.publicApkUrl(_versionText);
      await _atlasService.publishVersion(
        config: _config,
        version: _versionText,
        apkUrl: apkUrl,
        updateNote: note,
        onLog: _logFromService,
      );
      if (!mounted) return;
      setState(() => _pipelineStatus = 'VersaoMobile atualizado.');
      _log('Publicado: $_versionText', _LogType.success);
      _msg('VersaoMobile atualizado no Atlas.');
    } catch (e) {
      if (!mounted) return;
      setState(() => _pipelineStatus = 'Falha: $e');
      _log('Falha: $e', _LogType.error);
      _msg('Falha ao publicar: $e');
    } finally {
      if (mounted) setState(() => _isPublishing = false);
    }
  }

  Future<void> _commitGit() async {
    if (_isCommitting) return;
    if (_config.mobileProjectDirectory.trim().isEmpty) {
      _msg('Pasta do projeto mobile nao configurada.');
      return;
    }
    final note = await _showGitDialog();
    if (note == null) return;

    setState(() {
      _isCommitting = true;
      _pipelineStatus = 'Commit/push no projeto mobile...';
      _pipelineLogs.clear();
      _showLogs = false;
    });
    _log('Commit Git iniciado', _LogType.step);
    try {
      await _gitReleaseService.commitAndPushRelease(
        config: _config.copyWith(
          projectDirectory: _config.mobileProjectDirectory,
        ),
        version: _versionText,
        updateNote: note,
        onLog: (m) => _log(m, _LogType.info),
      );
      if (!mounted) return;
      setState(() => _pipelineStatus = 'Commit e push concluidos.');
      _log('Git OK', _LogType.success);
      _msg('Commit e push concluidos.');
    } catch (e) {
      if (!mounted) return;
      setState(() => _pipelineStatus = 'Falha: $e');
      _log('Falha: $e', _LogType.error);
      _msg('Falha no git: $e');
    } finally {
      if (mounted) setState(() => _isCommitting = false);
    }
  }

  // ── Release completo ────────────────────────────────────────

  Future<void> _runFullRelease() async {
    if (_isRunningFull) return;
    final versionInfoPath = _resolveVersionInfoPath(_config);
    if (_config.pemPath.isEmpty || versionInfoPath == null) {
      _msg('Configure .pem e pasta do projeto mobile na aba Configuracao.');
      return;
    }
    if (_config.mobileProjectDirectory.trim().isEmpty) {
      _msg('Pasta do projeto mobile nao configurada.');
      return;
    }

    final params = await _showFullReleaseDialog();
    if (params == null) return;

    setState(() {
      _isRunningFull = true;
      _pipelineStatus = 'Iniciando release mobile $_versionText...';
      _pipelineLogs.clear();
      _showLogs = true;
    });

    try {
      // 1. Assinar
      _log('1/5  Assinar version_info.dart mobile', _LogType.step);
      final sig = await _versionSigner.signVersion(
        version: _versionText,
        pemPath: _config.pemPath,
      );
      await _versionFileService.updateVersionAndSignature(
        filePath: versionInfoPath,
        version: _versionText,
        signature: sig,
      );
      _log('version_info.dart assinado', _LogType.success);

      // 2. Build APK (release + obfuscacao + secrets)
      _log('2/5  flutter build apk --release --obfuscate', _LogType.step);
      await _verificarSecrets();
      final flutterExe = await _resolveFlutter();
      if (flutterExe == null) throw Exception('flutter nao encontrado no PATH.');
      final buildProcess = await Process.start(
        flutterExe,
        _buildArgs,
        workingDirectory: _config.mobileProjectDirectory.trim(),
        runInShell: false,
      );
      buildProcess.stdout
          .transform(SystemEncoding().decoder)
          .transform(const LineSplitter())
          .listen(_logFromService);
      buildProcess.stderr
          .transform(SystemEncoding().decoder)
          .transform(const LineSplitter())
          .listen(_logFromService);
      final buildExit = await buildProcess.exitCode.timeout(
        const Duration(minutes: 10),
        onTimeout: () {
          buildProcess.kill(ProcessSignal.sigterm);
          throw TimeoutException('Timeout no flutter build apk.');
        },
      );
      if (buildExit != 0) throw Exception('flutter build apk falhou (codigo $buildExit).');
      _log('Build APK concluido', _LogType.success);

      // 3. Upload APK
      _log('3/5  Upload APK → Atlas (SSH)', _LogType.step);
      await _uploadService.uploadApk(
        config: _config,
        version: _versionText,
        onLog: _logFromService,
      );
      final apkUrl = _uploadService.publicApkUrl(_versionText);
      _log('Upload OK: $apkUrl', _LogType.success);

      // 4. Publicar no MongoDB
      _log('4/5  Atualizar VersaoMobile no MongoDB', _LogType.step);
      await _atlasService.publishVersion(
        config: _config,
        version: _versionText,
        apkUrl: apkUrl,
        updateNote: params.updateNote,
        onLog: _logFromService,
      );
      _log('VersaoMobile atualizado', _LogType.success);

      // 5. Git
      _log('5/5  Commit e push no Git (mobile)', _LogType.step);
      await _gitReleaseService.commitAndPushRelease(
        config: _config.copyWith(
          projectDirectory: _config.mobileProjectDirectory,
        ),
        version: _versionText,
        updateNote: params.gitNote,
        onLog: (m) => _log(m, _LogType.info),
      );
      _log('Commit e push concluidos', _LogType.success);

      if (!mounted) return;
      setState(() => _pipelineStatus = 'Release mobile $_versionText concluido!');
      _msg('Release mobile $_versionText executado com sucesso.');
    } catch (e) {
      if (!mounted) return;
      setState(() => _pipelineStatus = 'Falha: $e');
      _log('Falha: $e', _LogType.error);
      _msg('Falha no release mobile: $e');
    } finally {
      if (mounted) setState(() => _isRunningFull = false);
    }
  }

  // ── Dialogs ─────────────────────────────────────────────────

  Future<_ReleaseParams?> _showFullReleaseDialog() async {
    final noteController = TextEditingController();
    final gitController = TextEditingController();

    final result = await showDialog<_ReleaseParams>(
      context: context,
      builder: (ctx) {
        final colors = Theme.of(ctx).colorScheme;
        return AlertDialog(
          title: Row(
            children: [
              Icon(Icons.phone_android_outlined, color: colors.primary, size: 22),
              const SizedBox(width: 10),
              Text('Release Mobile $_versionText'),
            ],
          ),
          content: SizedBox(
            width: 480,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: noteController,
                  maxLines: 4,
                  decoration: const InputDecoration(
                    labelText: 'Nota de atualizacao (VersaoMobile)',
                    alignLabelWithHint: true,
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: gitController,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Descricao do commit (Git)',
                    alignLabelWithHint: true,
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Cancelar'),
            ),
            FilledButton.icon(
              icon: const Icon(Icons.rocket_launch_outlined, size: 16),
              onPressed: () => Navigator.of(ctx).pop(
                _ReleaseParams(
                  updateNote: noteController.text.trim(),
                  gitNote: gitController.text.trim(),
                ),
              ),
              label: const Text('Iniciar Release'),
            ),
          ],
        );
      },
    );

    noteController.dispose();
    gitController.dispose();
    return result;
  }

  Future<String?> _showNoteDialog() async {
    final controller = TextEditingController();
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Nota de atualizacao'),
        content: SizedBox(
          width: 420,
          child: TextField(
            controller: controller,
            maxLines: 4,
            autofocus: true,
            decoration: const InputDecoration(
              labelText: 'Nota (VersaoMobile)',
              alignLabelWithHint: true,
              border: OutlineInputBorder(),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(controller.text.trim()),
            child: const Text('Publicar'),
          ),
        ],
      ),
    );
    controller.dispose();
    return result;
  }

  Future<String?> _showGitDialog() async {
    final controller = TextEditingController();
    final result = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Commit no projeto mobile'),
        content: SizedBox(
          width: 420,
          child: TextField(
            controller: controller,
            maxLines: 3,
            autofocus: true,
            decoration: const InputDecoration(
              labelText: 'Descricao do commit',
              alignLabelWithHint: true,
              border: OutlineInputBorder(),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(controller.text.trim()),
            child: const Text('Commitar'),
          ),
        ],
      ),
    );
    controller.dispose();
    return result;
  }

  // ── Helpers ─────────────────────────────────────────────────

  void _msg(String message) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }

  void _logFromService(String message) {
    if (!mounted) return;
    setState(() {
      _pipelineStatus = message;
      final lower = message.toLowerCase();
      final type = lower.contains('falha') || lower.contains('error') || lower.contains('err!')
          ? _LogType.error
          : _LogType.info;
      _log(message, type);
    });
  }

  void _log(String message, _LogType type) {
    final now = DateTime.now();
    final time =
        '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}:${now.second.toString().padLeft(2, '0')}';
    if (!mounted) return;
    setState(() {
      _pipelineLogs.add(_LogEntry(time: time, message: message, type: type));
      if (_pipelineLogs.length > 200) _pipelineLogs.removeAt(0);
    });
  }

  Future<String?> _resolveFlutter() async {
    final candidates = [
      r'C:\flutter\bin\flutter.bat',
      r'C:\src\flutter\bin\flutter.bat',
    ];
    for (final c in candidates) {
      if (await File(c).exists()) return c;
    }
    // Tenta via PATH
    try {
      final result = await Process.run('where', ['flutter'], runInShell: true);
      if (result.exitCode == 0) {
        final first = (result.stdout as String)
            .split(RegExp(r'\r?\n'))
            .map((l) => l.trim())
            .firstWhere((l) => l.isNotEmpty, orElse: () => '');
        if (first.isNotEmpty) return first;
      }
    } catch (_) {}
    return null;
  }

  // ── Build ───────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Mobile Release Manager'),
        centerTitle: false,
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 700),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 40),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // ── Info ─────────────────────────────────────
                      _buildProjectInfo(colors, textTheme),
                      const SizedBox(height: 20),

                      // ── Versao ───────────────────────────────────
                      _SectionLabel(text: 'VERSAO ATUAL'),
                      const SizedBox(height: 8),
                      _VersionCard(
                        version: _versionText,
                        colors: colors,
                        textTheme: textTheme,
                        platform: 'Android APK',
                      ),
                      const SizedBox(height: 20),

                      // ── Bump ─────────────────────────────────────
                      _SectionLabel(text: 'INCREMENTAR'),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: _BumpCard(
                              icon: Icons.bug_report_outlined,
                              label: 'Patch',
                              sublabel: 'bug fix',
                              next: _nextFor(_VersionPart.patch).join('.'),
                              accent: Colors.blue.shade400,
                              onTap: _isBusy ? null : () => _applyBump(_VersionPart.patch),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _BumpCard(
                              icon: Icons.auto_awesome_outlined,
                              label: 'Minor',
                              sublabel: 'nova feature',
                              next: _nextFor(_VersionPart.minor).join('.'),
                              accent: Colors.green.shade500,
                              onTap: _isBusy ? null : () => _applyBump(_VersionPart.minor),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: _BumpCard(
                              icon: Icons.warning_amber_outlined,
                              label: 'Major',
                              sublabel: 'breaking change',
                              next: _nextFor(_VersionPart.major).join('.'),
                              accent: Colors.orange.shade500,
                              onTap: _isBusy ? null : () => _applyBump(_VersionPart.major),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _BumpCard(
                              icon: Icons.build_outlined,
                              label: 'Build',
                              sublabel: 'sem bump de versao',
                              next: _nextBuildText,
                              accent: colors.outline,
                              onTap: _isBusy ? null : _incrementBuild,
                            ),
                          ),
                        ],
                      ),
                      Align(
                        alignment: Alignment.centerRight,
                        child: TextButton.icon(
                          onPressed: _history.isEmpty || _isBusy ? null : _undoVersion,
                          icon: const Icon(Icons.undo, size: 16),
                          label: const Text('Desfazer'),
                          style: TextButton.styleFrom(
                            foregroundColor: colors.onSurfaceVariant,
                            visualDensity: VisualDensity.compact,
                          ),
                        ),
                      ),
                      const SizedBox(height: 8),

                      // ── Pipeline ─────────────────────────────────
                      _SectionLabel(text: 'PIPELINE MOBILE'),
                      const SizedBox(height: 10),

                      SizedBox(
                        height: 48,
                        child: FilledButton.icon(
                          onPressed: _isBusy ? null : _runFullRelease,
                          icon: _isRunningFull
                              ? const SizedBox(
                                  width: 16,
                                  height: 16,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : const Icon(Icons.phone_android_outlined),
                          label: Text(
                            _isRunningFull
                                ? 'Executando release mobile...'
                                : 'Release Completo  (1 clique)',
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          style: FilledButton.styleFrom(
                            backgroundColor: Colors.green.shade700,
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),

                      _StepsGrid(
                        busy: _isBusy,
                        steps: [
                          _StepDef(
                            icon: Icons.verified_outlined,
                            label: 'Assinar',
                            tooltip: 'Assinar e atualizar version_info.dart mobile',
                            loading: _isSigning,
                            onTap: _signVersion,
                          ),
                          _StepDef(
                            icon: Icons.phone_android_outlined,
                            label: 'Build APK',
                            tooltip: 'flutter build apk --release',
                            loading: _isBuilding,
                            onTap: _buildApk,
                          ),
                          _StepDef(
                            icon: Icons.upload_outlined,
                            label: 'Upload SSH',
                            tooltip: 'Enviar APK para Atlas via SCP',
                            loading: _isUploading,
                            onTap: _uploadApk,
                          ),
                          _StepDef(
                            icon: Icons.storage_outlined,
                            label: 'MongoDB',
                            tooltip: 'Atualizar VersaoMobile via SSH+mongosh',
                            loading: _isPublishing,
                            onTap: _publishMongo,
                          ),
                          _StepDef(
                            icon: Icons.account_tree_outlined,
                            label: 'Git',
                            tooltip: 'Commit e push no repositorio mobile',
                            loading: _isCommitting,
                            onTap: _commitGit,
                          ),
                        ],
                      ),
                      const SizedBox(height: 20),

                      // ── Log ──────────────────────────────────────
                      if (_pipelineStatus != null) ...[
                        _StatusBar(
                          status: _pipelineStatus!,
                          showLogs: _showLogs,
                          hasLogs: _pipelineLogs.isNotEmpty,
                          onToggle: () => setState(() => _showLogs = !_showLogs),
                          colors: colors,
                        ),
                        if (_pipelineLogs.isNotEmpty && _showLogs) ...[
                          const SizedBox(height: 4),
                          _LogPanel(logs: _pipelineLogs),
                        ],
                      ],
                    ],
                  ),
                ),
              ),
            ),
    );
  }

  Widget _buildProjectInfo(ColorScheme colors, TextTheme textTheme) {
    final dir = _config.mobileProjectDirectory.trim();
    final versionPath = _resolveVersionInfoPath(_config);
    final apkUrl = _uploadService.publicApkUrl(_versionText);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: colors.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _InfoRow(
            icon: Icons.folder_outlined,
            label: 'Projeto',
            value: dir.isEmpty ? 'Nao configurado' : dir,
            colors: colors,
            textTheme: textTheme,
          ),
          const SizedBox(height: 6),
          _InfoRow(
            icon: Icons.code_outlined,
            label: 'version_info',
            value: versionPath ?? 'Nao encontrado',
            colors: colors,
            textTheme: textTheme,
          ),
          const SizedBox(height: 6),
          _InfoRow(
            icon: Icons.link_outlined,
            label: 'URL APK',
            value: apkUrl,
            colors: colors,
            textTheme: textTheme,
          ),
        ],
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════
//  Sub-widgets
// ═══════════════════════════════════════════════════════════════

class _InfoRow extends StatelessWidget {
  const _InfoRow({
    required this.icon,
    required this.label,
    required this.value,
    required this.colors,
    required this.textTheme,
  });
  final IconData icon;
  final String label;
  final String value;
  final ColorScheme colors;
  final TextTheme textTheme;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 14, color: colors.onSurfaceVariant),
        const SizedBox(width: 6),
        Text(
          '$label: ',
          style: textTheme.bodySmall?.copyWith(
            color: colors.onSurfaceVariant,
            fontWeight: FontWeight.w600,
          ),
        ),
        Expanded(
          child: Text(
            value,
            style: textTheme.bodySmall?.copyWith(
              fontFamily: 'monospace',
              fontSize: 11,
            ),
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Text(
      text,
      style: Theme.of(context).textTheme.labelSmall?.copyWith(
            color: colors.onSurfaceVariant,
            letterSpacing: 1.4,
            fontWeight: FontWeight.w600,
          ),
    );
  }
}

class _VersionCard extends StatelessWidget {
  const _VersionCard({
    required this.version,
    required this.colors,
    required this.textTheme,
    required this.platform,
  });
  final String version;
  final ColorScheme colors;
  final TextTheme textTheme;
  final String platform;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
      decoration: BoxDecoration(
        color: Colors.green.shade900.withOpacity(0.25),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: Colors.green.shade700.withOpacity(0.4),
          width: 1.5,
        ),
      ),
      child: Row(
        children: [
          Icon(
            Icons.phone_android_outlined,
            size: 20,
            color: Colors.green.shade400.withOpacity(0.7),
          ),
          const SizedBox(width: 12),
          Text(
            version,
            style: textTheme.headlineMedium?.copyWith(
              fontWeight: FontWeight.w800,
              color: Colors.green.shade300,
              letterSpacing: 1.2,
              fontFamily: 'monospace',
            ),
          ),
          const Spacer(),
          Text(
            platform,
            style: textTheme.bodySmall?.copyWith(
              color: Colors.green.shade400.withOpacity(0.6),
            ),
          ),
        ],
      ),
    );
  }
}

class _BumpCard extends StatelessWidget {
  const _BumpCard({
    required this.icon,
    required this.label,
    required this.sublabel,
    required this.next,
    required this.accent,
    required this.onTap,
  });
  final IconData icon;
  final String label;
  final String sublabel;
  final String next;
  final Color accent;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final textTheme = Theme.of(context).textTheme;
    final disabled = onTap == null;

    return Material(
      color: disabled
          ? colors.surfaceContainerHighest.withOpacity(0.4)
          : colors.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: disabled
                  ? colors.outlineVariant.withOpacity(0.3)
                  : colors.outlineVariant,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: accent.withOpacity(disabled ? 0.07 : 0.14),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(
                  icon,
                  size: 17,
                  color: disabled ? accent.withOpacity(0.35) : accent,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: disabled ? colors.onSurface.withOpacity(0.38) : null,
                      ),
                    ),
                    Text(
                      sublabel,
                      style: textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant.withOpacity(disabled ? 0.38 : 1.0),
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
              Text(
                '→ $next',
                style: textTheme.bodySmall?.copyWith(
                  color: disabled ? accent.withOpacity(0.28) : accent,
                  fontWeight: FontWeight.w700,
                  fontFamily: 'monospace',
                  fontSize: 11,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StepDef {
  const _StepDef({
    required this.icon,
    required this.label,
    required this.tooltip,
    required this.loading,
    required this.onTap,
  });
  final IconData icon;
  final String label;
  final String tooltip;
  final bool loading;
  final VoidCallback onTap;
}

class _StepsGrid extends StatelessWidget {
  const _StepsGrid({required this.steps, required this.busy});
  final List<_StepDef> steps;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: steps.map((s) {
        return Tooltip(
          message: s.tooltip,
          child: OutlinedButton(
            onPressed: busy ? null : s.onTap,
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              visualDensity: VisualDensity.compact,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(8),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                s.loading
                    ? SizedBox(
                        width: 13,
                        height: 13,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: colors.primary,
                        ),
                      )
                    : Icon(s.icon, size: 15),
                const SizedBox(width: 6),
                Text(s.label, style: const TextStyle(fontSize: 13)),
              ],
            ),
          ),
        );
      }).toList(),
    );
  }
}

class _StatusBar extends StatelessWidget {
  const _StatusBar({
    required this.status,
    required this.showLogs,
    required this.hasLogs,
    required this.onToggle,
    required this.colors,
  });
  final String status;
  final bool showLogs;
  final bool hasLogs;
  final VoidCallback onToggle;
  final ColorScheme colors;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(Icons.terminal_outlined, size: 13, color: colors.onSurfaceVariant),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            status,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        if (hasLogs)
          TextButton.icon(
            onPressed: onToggle,
            icon: Icon(showLogs ? Icons.expand_less : Icons.expand_more, size: 15),
            label: Text(showLogs ? 'Ocultar' : 'Log'),
            style: TextButton.styleFrom(
              visualDensity: VisualDensity.compact,
              foregroundColor: colors.onSurfaceVariant,
              textStyle: const TextStyle(fontSize: 12),
            ),
          ),
      ],
    );
  }
}

class _LogPanel extends StatelessWidget {
  const _LogPanel({required this.logs});
  final List<_LogEntry> logs;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      constraints: const BoxConstraints(maxHeight: 300),
      decoration: BoxDecoration(
        color: const Color(0xFF0D0D0D),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFF2A2A2A)),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: SingleChildScrollView(
          reverse: true,
          padding: const EdgeInsets.all(10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: logs.map((e) {
              return Padding(
                padding: const EdgeInsets.only(bottom: 3),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      e.time,
                      style: const TextStyle(
                        fontSize: 11,
                        fontFamily: 'monospace',
                        color: Color(0xFF666666),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Icon(e.icon, size: 12, color: e.terminalColor),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        e.message,
                        style: TextStyle(
                          fontSize: 11,
                          fontFamily: 'monospace',
                          color: e.terminalColor,
                        ),
                      ),
                    ),
                  ],
                ),
              );
            }).toList(),
          ),
        ),
      ),
    );
  }
}

// ── Data models ─────────────────────────────────────────────────

class _ReleaseParams {
  const _ReleaseParams({required this.updateNote, required this.gitNote});
  final String updateNote;
  final String gitNote;
}

enum _LogType { step, info, success, error }

class _LogEntry {
  const _LogEntry({required this.time, required this.message, required this.type});
  final String time;
  final String message;
  final _LogType type;

  IconData get icon {
    switch (type) {
      case _LogType.step:    return Icons.arrow_right_outlined;
      case _LogType.info:    return Icons.remove;
      case _LogType.success: return Icons.check_circle_outline;
      case _LogType.error:   return Icons.error_outline;
    }
  }

  Color get terminalColor {
    switch (type) {
      case _LogType.step:    return const Color(0xFF64B5F6);
      case _LogType.info:    return const Color(0xFFAAAAAA);
      case _LogType.success: return const Color(0xFF81C784);
      case _LogType.error:   return const Color(0xFFEF5350);
    }
  }
}
