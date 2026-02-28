import 'dart:io';

import 'package:flutter/material.dart';

import '../models/app_config.dart';
import '../services/config_store.dart';
import '../services/back4app_release_service.dart';
import '../services/ftp_upload_service.dart';
import '../services/git_release_service.dart';
import '../services/version_notes_service.dart';
import '../services/version_file_service.dart';
import '../services/version_signer.dart';
import '../services/windows_release_pipeline_service.dart';

enum VersionPart { major, minor, patch }

class UpdateScreen extends StatefulWidget {
  const UpdateScreen({super.key});

  @override
  State<UpdateScreen> createState() => _UpdateScreenState();
}

class _UpdateScreenState extends State<UpdateScreen> {
  final _configStore = ConfigStore();
  final _versionFileService = VersionFileService();
  final _versionSigner = VersionSigner();
  late final Back4AppReleaseService _back4AppReleaseService;
  final _pipelineService = WindowsReleasePipelineService();
  final _ftpUploadService = FtpUploadService();
  final _gitReleaseService = GitReleaseService();
  final _versionNotesService = VersionNotesService();

  List<int> _version = [1, 0, 0, 0];
  List<int> _baseVersionForNotes = [1, 0, 0, 0];
  final List<List<int>> _history = [];
  AppConfig _config = AppConfig.empty();
  bool _isLoading = true;
  bool _isSigning = false;
  bool _isPreparingInstaller = false;
  bool _isCompilingInstaller = false;
  bool _isUploadingInstaller = false;
  bool _isPublishingBack4App = false;
  bool _isCommittingGit = false;
  bool _isRunningFullRelease = false;
  bool _showLogs = false;
  String? _pipelineStatus;
  final List<_LogEntry> _pipelineLogs = [];

  @override
  void initState() {
    super.initState();
    _back4AppReleaseService = Back4AppReleaseService(_versionSigner);
    _loadConfigAndVersion();
  }

  String get _versionText => _version.join('.');
  String get _nextBuildText =>
      [_version[0], _version[1], _version[2], _version[3] + 1].join('.');

  Future<void> _loadConfigAndVersion() async {
    final config = await _configStore.load();
    List<int> version = _version;

    if (config.versionInfoPath.isNotEmpty &&
        await File(config.versionInfoPath).exists()) {
      final parsed = await _versionFileService.readVersionParts(
        config.versionInfoPath,
      );
      if (parsed != null) {
        version = parsed;
      }
    }

    if (!mounted) return;
    setState(() {
      _config = config;
      _version = version;
      _baseVersionForNotes = List<int>.from(version);
      _isLoading = false;
    });
  }

  List<int> _nextFor(VersionPart part) {
    final next = List<int>.from(_version);
    switch (part) {
      case VersionPart.major:
        next[0] += 1;
        next[1] = 0;
        next[2] = 0;
        next[3] = 0;
      case VersionPart.minor:
        next[1] += 1;
        next[2] = 0;
        next[3] = 0;
      case VersionPart.patch:
        next[2] += 1;
        next[3] = 0;
    }
    return next;
  }

  void _applyRelease(VersionPart part) {
    _history.add(List<int>.from(_version));
    final next = _nextFor(part);
    setState(() {
      _version = next;
    });
  }

  void _incrementBuildOnly() {
    _history.add(List<int>.from(_version));
    final next = List<int>.from(_version);
    next[3] += 1;
    setState(() {
      _version = next;
    });
  }

  void _undoVersionChange() {
    if (_history.isEmpty) {
      return;
    }
    final previous = _history.removeLast();
    setState(() {
      _version = previous;
    });
  }

  Future<void> _signAndUpdateVersionFile() async {
    if (_config.pemPath.isEmpty || _config.versionInfoPath.isEmpty) {
      _showMessage('Configure .pem e version_info.dart na tela Configuracao.');
      return;
    }

    setState(() {
      _isSigning = true;
    });

    try {
      final signature = await _versionSigner.signVersion(
        version: _versionText,
        pemPath: _config.pemPath,
      );

      await _versionFileService.updateVersionAndSignature(
        filePath: _config.versionInfoPath,
        version: _versionText,
        signature: signature,
      );

      if (!mounted) return;
      _showMessage(
        'Arquivo atualizado com sucesso: versao $_versionText assinada.',
      );
    } catch (e) {
      if (!mounted) return;
      _showMessage('Falha ao assinar/atualizar arquivo: $e');
    } finally {
      if (mounted) {
        setState(() {
          _isSigning = false;
        });
      }
    }
  }

  Future<void> _buildAndPrepareInstaller() async {
    if (_isPreparingInstaller) {
      return;
    }

    setState(() {
      _isPreparingInstaller = true;
      _pipelineStatus = 'Executando pipeline...';
      _pipelineLogs.clear();
      _showLogs = false;
    });
    _appendLog('Iniciando build e preparacao do instalador', _LogType.step);

    try {
      await _pipelineService.buildAndPrepareInstaller(
        config: _config,
        version: _versionText,
        onLog: (message) {
          debugPrint(message);
          _appendLogFromService(message);
        },
      );

      if (!mounted) return;
      setState(() {
        _pipelineStatus = 'Concluido com sucesso.';
      });
      _appendLog('Build e preparacao finalizados', _LogType.success);
      _showMessage('Build e atualizacao do instalador concluidos.');
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _pipelineStatus = 'Falha: $e';
      });
      _showMessage('Falha no pipeline: $e');
    } finally {
      if (mounted) {
        setState(() {
          _isPreparingInstaller = false;
        });
      }
    }
  }

  Future<void> _compileSetupIssOnly() async {
    if (_isCompilingInstaller) {
      return;
    }

    setState(() {
      _isCompilingInstaller = true;
      _pipelineStatus = 'Compilando setup.iss...';
      _pipelineLogs.clear();
      _showLogs = false;
    });
    _appendLog('Iniciando compilacao setup.iss', _LogType.step);

    try {
      await _pipelineService.compileInstaller(
        config: _config,
        version: _versionText,
        onLog: (message) {
          debugPrint(message);
          _appendLogFromService(message);
        },
      );

      if (!mounted) return;
      setState(() {
        _pipelineStatus = 'Compilacao concluida com sucesso.';
      });
      _appendLog('Compilacao do setup concluida', _LogType.success);
      _showMessage('setup.iss compilado com sucesso.');
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _pipelineStatus = 'Falha: $e';
      });
      _showMessage('Falha ao compilar setup.iss: $e');
    } finally {
      if (mounted) {
        setState(() {
          _isCompilingInstaller = false;
        });
      }
    }
  }

  Future<void> _publishVersionOnBack4App() async {
    if (_isPublishingBack4App) {
      return;
    }
    if (_config.pemPath.isEmpty) {
      _showMessage('Configure a chave .pem na tela Configuracao.');
      return;
    }

    final params = await _showPublishDialog();
    if (params == null) {
      return;
    }

    setState(() {
      _isPublishingBack4App = true;
    });

    try {
      final versionSig = await _versionSigner.signVersion(
        version: _versionText,
        pemPath: _config.pemPath,
      );

      await _back4AppReleaseService.publishVersion(
        config: _config,
        version: _versionText,
        versionSignature: versionSig,
        installerUrl: params.installerUrl,
        updateNote: params.back4appNote,
      );
      await _commitAndPushVersion(params.githubNote);

      if (!mounted) return;
      _showMessage('Nova versao publicada no Back4App com sucesso.');
    } catch (e) {
      if (!mounted) return;
      _showMessage('Falha ao publicar no Back4App: $e');
    } finally {
      if (mounted) {
        setState(() {
          _isPublishingBack4App = false;
        });
      }
    }
  }

  Future<void> _uploadInstallerToHostinger() async {
    if (_isUploadingInstaller) {
      return;
    }

    setState(() {
      _isUploadingInstaller = true;
      _pipelineStatus = 'Enviando instalador para FTP...';
      _pipelineLogs.clear();
      _showLogs = false;
    });
    _appendLog('Iniciando upload FTP', _LogType.step);

    try {
      await _ftpUploadService.uploadInstaller(
        config: _config,
        version: _versionText,
        onLog: (message) {
          debugPrint(message);
          _appendLogFromService(message);
        },
      );

      if (!mounted) return;
      setState(() {
        _pipelineStatus = 'Upload concluido com sucesso.';
      });
      _appendLog('Upload para Hostinger concluido', _LogType.success);
      _showMessage('Upload do AutoTokProSetup.exe concluido.');
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _pipelineStatus = 'Falha: $e';
      });
      _showMessage('Falha no upload FTP: $e');
    } finally {
      if (mounted) {
        setState(() {
          _isUploadingInstaller = false;
        });
      }
    }
  }

  Future<_PublishDialogResult?> _showPublishDialog() async {
    var preparedNotes = await _loadPreparedReleaseNotes();
    if (!mounted) {
      return null;
    }
    var isReloadingNotes = false;
    final urlController = TextEditingController(
      text: _normalizeInstallerUrl(_config.back4appDefaultInstallerUrl),
    );
    final back4appNoteController = TextEditingController(
      text: preparedNotes?.back4appNote ?? '',
    );

    final result = await showDialog<_PublishDialogResult>(
      context: context,
      builder: (context) {
        return StatefulBuilder(
          builder: (dialogContext, setDialogState) {
            Future<void> reloadNotes() async {
              setDialogState(() {
                isReloadingNotes = true;
              });
              final latest = await _loadPreparedReleaseNotes();
              if (!mounted || !dialogContext.mounted) {
                return;
              }
              setDialogState(() {
                isReloadingNotes = false;
                preparedNotes = latest;
                back4appNoteController
                  ..text = latest?.back4appNote ?? ''
                  ..selection = TextSelection.collapsed(
                    offset: (latest?.back4appNote ?? '').length,
                  );
              });
            }

            return AlertDialog(
              title: const Text('Publicar versao no Back4App'),
              content: SizedBox(
                width: 560,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: Text(
                              preparedNotes != null
                                  ? 'Notas carregadas de ${preparedNotes!.sourceVersion}.md'
                                  : 'Sem notas carregadas',
                              style: Theme.of(
                                dialogContext,
                              ).textTheme.bodySmall,
                            ),
                          ),
                        ),
                        TextButton.icon(
                          onPressed: isReloadingNotes ? null : reloadNotes,
                          icon: isReloadingNotes
                              ? const SizedBox(
                                  width: 12,
                                  height: 12,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.refresh, size: 14),
                          label: const Text('Recarregar notas'),
                        ),
                      ],
                    ),
                    TextField(
                      controller: urlController,
                      decoration: const InputDecoration(
                        labelText: 'URL do instalador (.exe)',
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: back4appNoteController,
                      maxLines: 4,
                      decoration: const InputDecoration(
                        labelText: 'Nota para Back4App/B4A (user_notes)',
                        alignLabelWithHint: true,
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  child: const Text('Cancelar'),
                ),
                FilledButton(
                  onPressed: () {
                    Navigator.of(dialogContext).pop(
                      _PublishDialogResult(
                        installerUrl: _normalizeInstallerUrl(
                          urlController.text.trim(),
                        ),
                        githubNote: preparedNotes?.githubNote ?? '',
                        back4appNote: back4appNoteController.text.trim(),
                      ),
                    );
                  },
                  child: const Text('Publicar'),
                ),
              ],
            );
          },
        );
      },
    );

    urlController.dispose();
    back4appNoteController.dispose();
    return result;
  }

  Future<String?> _showGitDialog() async {
    var preparedNotes = await _loadPreparedReleaseNotes();
    if (!mounted) {
      return null;
    }
    var isReloadingNotes = false;
    final noteController = TextEditingController(
      text: preparedNotes?.githubNote ?? '',
    );
    final result = await showDialog<String>(
      context: context,
      builder: (context) {
        return StatefulBuilder(
          builder: (dialogContext, setDialogState) {
            Future<void> reloadNotes() async {
              setDialogState(() {
                isReloadingNotes = true;
              });
              final latest = await _loadPreparedReleaseNotes();
              if (!mounted || !dialogContext.mounted) {
                return;
              }
              setDialogState(() {
                isReloadingNotes = false;
                preparedNotes = latest;
                noteController
                  ..text = latest?.githubNote ?? ''
                  ..selection = TextSelection.collapsed(
                    offset: (latest?.githubNote ?? '').length,
                  );
              });
            }

            return AlertDialog(
              title: const Text('Commit e push no Git'),
              content: SizedBox(
                width: 460,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Align(
                            alignment: Alignment.centerLeft,
                            child: Text(
                              preparedNotes != null
                                  ? 'Nota carregada de ${preparedNotes!.sourceVersion}.md'
                                  : 'Sem notas carregadas',
                              style: Theme.of(
                                dialogContext,
                              ).textTheme.bodySmall,
                            ),
                          ),
                        ),
                        TextButton.icon(
                          onPressed: isReloadingNotes ? null : reloadNotes,
                          icon: isReloadingNotes
                              ? const SizedBox(
                                  width: 12,
                                  height: 12,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.refresh, size: 14),
                          label: const Text('Recarregar notas'),
                        ),
                      ],
                    ),
                    TextField(
                      controller: noteController,
                      maxLines: 6,
                      decoration: const InputDecoration(
                        labelText: 'Nota de atualizacao (description)',
                        alignLabelWithHint: true,
                        helperText: 'O summary sera a versao atual.',
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.of(dialogContext).pop(),
                  child: const Text('Cancelar'),
                ),
                FilledButton(
                  onPressed: () => Navigator.of(
                    dialogContext,
                  ).pop(noteController.text.trim()),
                  child: const Text('Commitar e enviar'),
                ),
              ],
            );
          },
        );
      },
    );
    noteController.dispose();
    return result;
  }

  Future<PreparedReleaseNotes?> _loadPreparedReleaseNotes() async {
    final notesDirectory = _resolveVersionNotesDirectory();
    if (notesDirectory == null) {
      return null;
    }

    return _versionNotesService.loadPreparedNotes(
      notesDirectory: notesDirectory,
      currentVersion: _baseVersionForNotes.join('.'),
      allowPreviousFallback: false,
    );
  }

  String? _resolveVersionNotesDirectory() {
    if (_config.versionNotesDirectory.trim().isNotEmpty) {
      return _config.versionNotesDirectory.trim();
    }
    if (_config.projectDirectory.trim().isEmpty) {
      return null;
    }

    final fallback = [
      _config.projectDirectory.trim(),
      'docs',
      'version_notes',
    ].join(Platform.pathSeparator);
    if (Directory(fallback).existsSync()) {
      return fallback;
    }
    return null;
  }

  String _normalizeInstallerUrl(String raw) {
    final url = raw.trim();
    if (url.isEmpty) {
      return 'https://autotokpro.com.br/public_html/downloads/AutoTokProSetup.exe';
    }
    return url;
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _runFullReleaseFlow() async {
    if (_isRunningFullRelease) {
      return;
    }
    if (_config.pemPath.isEmpty || _config.versionInfoPath.isEmpty) {
      _showMessage('Configure .pem e version_info.dart na tela Configuracao.');
      return;
    }

    final params = await _showPublishDialog();
    if (params == null) {
      return;
    }

    setState(() {
      _isRunningFullRelease = true;
      _pipelineStatus = 'Executando release completo...';
      _pipelineLogs.clear();
      _showLogs = false;
    });

    try {
      _appendLog(
        '1/5 Assinar versao e atualizar version_info.dart',
        _LogType.step,
      );
      final versionSig = await _versionSigner.signVersion(
        version: _versionText,
        pemPath: _config.pemPath,
      );
      await _versionFileService.updateVersionAndSignature(
        filePath: _config.versionInfoPath,
        version: _versionText,
        signature: versionSig,
      );
      _appendLog('VersionInfo atualizado com assinatura', _LogType.success);

      _appendLog('2/5 Build Windows e atualizar instalador', _LogType.step);
      await _pipelineService.buildAndPrepareInstaller(
        config: _config,
        version: _versionText,
        onLog: _appendLogFromService,
      );
      _appendLog(
        'Build e atualizacao do instalador concluido',
        _LogType.success,
      );

      _appendLog('3/5 Compilar setup.iss', _LogType.step);
      await _pipelineService.compileInstaller(
        config: _config,
        version: _versionText,
        onLog: _appendLogFromService,
      );
      _appendLog(
        'Instalador compilado em outputs/$_versionText',
        _LogType.success,
      );

      _appendLog('4/5 Enviar instalador para Hostinger', _LogType.step);
      await _ftpUploadService.uploadInstaller(
        config: _config,
        version: _versionText,
        onLog: _appendLogFromService,
      );
      _appendLog('Upload FTP concluido', _LogType.success);

      _appendLog('5/6 Publicar versao no Back4App', _LogType.step);
      await _back4AppReleaseService.publishVersion(
        config: _config,
        version: _versionText,
        versionSignature: versionSig,
        installerUrl: params.installerUrl,
        updateNote: params.back4appNote,
      );
      _appendLog('Versao publicada no Back4App', _LogType.success);

      _appendLog('6/6 Commit e push no Git', _LogType.step);
      await _commitAndPushVersion(
        params.githubNote,
        onLog: (message) => _appendLog(message, _LogType.info),
      );
      _appendLog('Commit e push concluidos no Git', _LogType.success);

      if (!mounted) return;
      setState(() {
        _pipelineStatus = 'Release completo finalizado com sucesso.';
      });
      _showMessage('Release completo executado com sucesso.');
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _pipelineStatus = 'Falha: $e';
      });
      _appendLog('Falha no release completo: $e', _LogType.error);
      _showMessage('Falha no release completo: $e');
    } finally {
      if (mounted) {
        setState(() {
          _isRunningFullRelease = false;
        });
      }
    }
  }

  Future<void> _commitAndPushGitOnly() async {
    if (_isCommittingGit) {
      return;
    }

    final note = await _showGitDialog();
    if (note == null) {
      return;
    }

    setState(() {
      _isCommittingGit = true;
      _pipelineStatus = 'Executando commit/push no Git...';
      _pipelineLogs.clear();
      _showLogs = false;
    });
    _appendLog('Iniciando commit e push no Git', _LogType.step);

    try {
      await _commitAndPushVersion(
        note,
        onLog: (message) => _appendLog(message, _LogType.info),
      );

      if (!mounted) return;
      setState(() {
        _pipelineStatus = 'Commit e push concluidos com sucesso.';
      });
      _appendLog('Commit e push concluidos no Git', _LogType.success);
      _showMessage('Commit e push no Git concluidos.');
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _pipelineStatus = 'Falha: $e';
      });
      _appendLog('Falha no commit/push Git: $e', _LogType.error);
      _showMessage('Falha no commit/push Git: $e');
    } finally {
      if (mounted) {
        setState(() {
          _isCommittingGit = false;
        });
      }
    }
  }

  void _appendLogFromService(String message) {
    if (!mounted) return;
    setState(() {
      _pipelineStatus = message;
      final lower = message.toLowerCase();
      final type = lower.contains('falha') || lower.contains('error')
          ? _LogType.error
          : _LogType.info;
      _appendLog(message, type);
      if (_pipelineLogs.length > 120) {
        _pipelineLogs.removeAt(0);
      }
    });
  }

  void _appendLog(String message, _LogType type) {
    final now = DateTime.now();
    final hh = now.hour.toString().padLeft(2, '0');
    final mm = now.minute.toString().padLeft(2, '0');
    final ss = now.second.toString().padLeft(2, '0');
    _pipelineLogs.add(
      _LogEntry(time: '$hh:$mm:$ss', message: message, type: type),
    );
  }

  Future<void> _commitAndPushVersion(
    String updateNote, {
    void Function(String message)? onLog,
  }) async {
    await _gitReleaseService.commitAndPushRelease(
      config: _config,
      version: _versionText,
      updateNote: updateNote,
      onLog: onLog ?? debugPrint,
    );
    await _refreshVersionFromFile();
  }

  Future<void> _refreshVersionFromFile() async {
    _history.clear();
    if (_config.versionInfoPath.isEmpty) {
      return;
    }
    final parsed = await _versionFileService.readVersionParts(
      _config.versionInfoPath,
    );
    if (!mounted) return;
    if (parsed == null) {
      setState(() {});
      return;
    }
    setState(() {
      _version = parsed;
      _baseVersionForNotes = List<int>.from(parsed);
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Atualizar versao')),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 760),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(16),
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      final isWide = constraints.maxWidth >= 680;
                      final tileWidth = isWide
                          ? (constraints.maxWidth - 12) / 2
                          : constraints.maxWidth;

                      return Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Text(
                            'Versao atual',
                            style: Theme.of(context).textTheme.titleMedium
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Padrao: major.minor.patch.build',
                            style: Theme.of(context).textTheme.bodySmall
                                ?.copyWith(color: colors.onSurfaceVariant),
                          ),
                          const SizedBox(height: 10),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 14,
                              vertical: 12,
                            ),
                            decoration: BoxDecoration(
                              color: colors.surfaceContainerHighest,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              _versionText,
                              style: Theme.of(context).textTheme.headlineMedium
                                  ?.copyWith(
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 0.8,
                                  ),
                            ),
                          ),
                          const SizedBox(height: 14),
                          Wrap(
                            spacing: 12,
                            runSpacing: 10,
                            children: [
                              _ActionTile(
                                width: tileWidth,
                                icon: Icons.add_circle_outline,
                                title: 'Correcao (Patch)',
                                nextVersion: _nextFor(
                                  VersionPart.patch,
                                ).join('.'),
                                onTap: () => _applyRelease(VersionPart.patch),
                              ),
                              _ActionTile(
                                width: tileWidth,
                                icon: Icons.auto_awesome,
                                title: 'Nova funcionalidade (Minor)',
                                nextVersion: _nextFor(
                                  VersionPart.minor,
                                ).join('.'),
                                onTap: () => _applyRelease(VersionPart.minor),
                              ),
                              _ActionTile(
                                width: tileWidth,
                                icon: Icons.warning_amber_outlined,
                                title: 'Mudanca grande (Major)',
                                nextVersion: _nextFor(
                                  VersionPart.major,
                                ).join('.'),
                                onTap: () => _applyRelease(VersionPart.major),
                              ),
                              _ActionTile(
                                width: tileWidth,
                                icon: Icons.build_circle_outlined,
                                title: 'Gerar novo build',
                                nextVersion: _nextBuildText,
                                onTap: _incrementBuildOnly,
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          OutlinedButton.icon(
                            onPressed: _history.isEmpty
                                ? null
                                : _undoVersionChange,
                            icon: const Icon(Icons.undo),
                            label: const Text('Voltar versao'),
                          ),
                          const SizedBox(height: 12),
                          SizedBox(
                            width: double.infinity,
                            child: FilledButton.icon(
                              onPressed:
                                  (_isSigning ||
                                      _isPreparingInstaller ||
                                      _isCompilingInstaller ||
                                      _isUploadingInstaller ||
                                      _isRunningFullRelease ||
                                      _isCommittingGit ||
                                      _isPublishingBack4App)
                                  ? null
                                  : _runFullReleaseFlow,
                              icon: _isRunningFullRelease
                                  ? const SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : const Icon(Icons.rocket_launch_outlined),
                              label: Text(
                                _isRunningFullRelease
                                    ? 'Executando release completo...'
                                    : 'Release completo (1 clique)',
                              ),
                            ),
                          ),
                          const SizedBox(height: 8),
                          const SizedBox(height: 8),
                          Wrap(
                            alignment: WrapAlignment.center,
                            spacing: 8,
                            children: [
                              _IconActionButton(
                                tooltip: _isSigning
                                    ? 'Assinando...'
                                    : 'Assinar e atualizar version_info.dart',
                                icon: _isSigning
                                    ? const SizedBox(
                                        width: 14,
                                        height: 14,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                        ),
                                      )
                                    : const Icon(Icons.verified, size: 18),
                                onPressed:
                                    (_isSigning ||
                                        _isPreparingInstaller ||
                                        _isCompilingInstaller ||
                                        _isUploadingInstaller ||
                                        _isRunningFullRelease ||
                                        _isCommittingGit ||
                                        _isPublishingBack4App)
                                    ? null
                                    : _signAndUpdateVersionFile,
                              ),
                              _IconActionButton(
                                tooltip: _isPreparingInstaller
                                    ? 'Processando build...'
                                    : 'Build Windows + Atualizar instalador',
                                icon: _isPreparingInstaller
                                    ? const SizedBox(
                                        width: 14,
                                        height: 14,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                        ),
                                      )
                                    : const Icon(
                                        Icons.desktop_windows_outlined,
                                        size: 18,
                                      ),
                                onPressed:
                                    (_isSigning ||
                                        _isPreparingInstaller ||
                                        _isCompilingInstaller ||
                                        _isUploadingInstaller ||
                                        _isRunningFullRelease ||
                                        _isCommittingGit ||
                                        _isPublishingBack4App)
                                    ? null
                                    : _buildAndPrepareInstaller,
                              ),
                              _IconActionButton(
                                tooltip: _isCompilingInstaller
                                    ? 'Compilando setup.iss...'
                                    : 'Compilar setup.iss',
                                icon: _isCompilingInstaller
                                    ? const SizedBox(
                                        width: 14,
                                        height: 14,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                        ),
                                      )
                                    : const Icon(
                                        Icons.inventory_2_outlined,
                                        size: 18,
                                      ),
                                onPressed:
                                    (_isSigning ||
                                        _isPreparingInstaller ||
                                        _isCompilingInstaller ||
                                        _isUploadingInstaller ||
                                        _isRunningFullRelease ||
                                        _isCommittingGit ||
                                        _isPublishingBack4App)
                                    ? null
                                    : _compileSetupIssOnly,
                              ),
                              _IconActionButton(
                                tooltip: _isUploadingInstaller
                                    ? 'Enviando para Hostinger...'
                                    : 'Enviar instalador para Hostinger (FTP)',
                                icon: _isUploadingInstaller
                                    ? const SizedBox(
                                        width: 14,
                                        height: 14,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                        ),
                                      )
                                    : const Icon(
                                        Icons.upload_file_outlined,
                                        size: 18,
                                      ),
                                onPressed:
                                    (_isSigning ||
                                        _isPreparingInstaller ||
                                        _isCompilingInstaller ||
                                        _isUploadingInstaller ||
                                        _isRunningFullRelease ||
                                        _isCommittingGit ||
                                        _isPublishingBack4App)
                                    ? null
                                    : _uploadInstallerToHostinger,
                              ),
                              _IconActionButton(
                                tooltip: _isPublishingBack4App
                                    ? 'Publicando no Back4App...'
                                    : 'Publicar versao no Back4App',
                                icon: _isPublishingBack4App
                                    ? const SizedBox(
                                        width: 14,
                                        height: 14,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                        ),
                                      )
                                    : const Icon(
                                        Icons.cloud_upload_outlined,
                                        size: 18,
                                      ),
                                onPressed:
                                    (_isSigning ||
                                        _isPreparingInstaller ||
                                        _isCompilingInstaller ||
                                        _isUploadingInstaller ||
                                        _isRunningFullRelease ||
                                        _isCommittingGit ||
                                        _isPublishingBack4App)
                                    ? null
                                    : _publishVersionOnBack4App,
                              ),
                              _IconActionButton(
                                tooltip: _isCommittingGit
                                    ? 'Executando commit/push...'
                                    : 'Commit e push no Git',
                                icon: _isCommittingGit
                                    ? const SizedBox(
                                        width: 14,
                                        height: 14,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                        ),
                                      )
                                    : const Icon(
                                        Icons.account_tree_outlined,
                                        size: 18,
                                      ),
                                onPressed:
                                    (_isSigning ||
                                        _isPreparingInstaller ||
                                        _isCompilingInstaller ||
                                        _isUploadingInstaller ||
                                        _isRunningFullRelease ||
                                        _isCommittingGit ||
                                        _isPublishingBack4App)
                                    ? null
                                    : _commitAndPushGitOnly,
                              ),
                            ],
                          ),
                          if (_pipelineStatus != null) ...[
                            const SizedBox(height: 6),
                            Text(
                              _pipelineStatus!,
                              style: Theme.of(context).textTheme.bodySmall
                                  ?.copyWith(color: colors.onSurfaceVariant),
                            ),
                            if (_pipelineLogs.isNotEmpty) ...[
                              const SizedBox(height: 6),
                              Align(
                                alignment: Alignment.centerLeft,
                                child: TextButton.icon(
                                  onPressed: () {
                                    setState(() {
                                      _showLogs = !_showLogs;
                                    });
                                  },
                                  icon: Icon(
                                    _showLogs
                                        ? Icons.keyboard_arrow_up
                                        : Icons.keyboard_arrow_down,
                                  ),
                                  label: Text(
                                    _showLogs ? 'Ocultar log' : 'Mostrar log',
                                  ),
                                ),
                              ),
                            ],
                            if (_pipelineLogs.isNotEmpty && _showLogs) ...[
                              Container(
                                width: double.infinity,
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                  color: colors.surfaceContainerHighest,
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: _pipelineLogs.reversed
                                      .map(
                                        (entry) => Padding(
                                          padding: const EdgeInsets.only(
                                            bottom: 4,
                                          ),
                                          child: Row(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            children: [
                                              Text(
                                                entry.time,
                                                style: Theme.of(context)
                                                    .textTheme
                                                    .bodySmall
                                                    ?.copyWith(
                                                      color: colors
                                                          .onSurfaceVariant,
                                                    ),
                                              ),
                                              const SizedBox(width: 8),
                                              Icon(
                                                entry.icon,
                                                size: 14,
                                                color: entry.color(colors),
                                              ),
                                              const SizedBox(width: 6),
                                              Expanded(
                                                child: Text(
                                                  entry.message,
                                                  style: Theme.of(context)
                                                      .textTheme
                                                      .bodySmall
                                                      ?.copyWith(
                                                        color: entry.color(
                                                          colors,
                                                        ),
                                                      ),
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      )
                                      .toList(),
                                ),
                              ),
                            ],
                          ],
                        ],
                      );
                    },
                  ),
                ),
              ),
            ),
    );
  }
}

class _ActionTile extends StatelessWidget {
  const _ActionTile({
    required this.width,
    required this.icon,
    required this.title,
    required this.nextVersion,
    required this.onTap,
  });

  final double width;
  final IconData icon;
  final String title;
  final String nextVersion;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return SizedBox(
      width: width,
      child: OutlinedButton(
        onPressed: onTap,
        style: OutlinedButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
        ),
        child: Row(
          children: [
            Icon(icon, size: 18),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    '-> $nextVersion',
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _IconActionButton extends StatelessWidget {
  const _IconActionButton({
    required this.tooltip,
    required this.icon,
    required this.onPressed,
  });

  final String tooltip;
  final Widget icon;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: IconButton.filledTonal(onPressed: onPressed, icon: icon),
    );
  }
}

class _PublishDialogResult {
  _PublishDialogResult({
    required this.installerUrl,
    required this.githubNote,
    required this.back4appNote,
  });

  final String installerUrl;
  final String githubNote;
  final String back4appNote;
}

enum _LogType { step, info, success, error }

class _LogEntry {
  const _LogEntry({
    required this.time,
    required this.message,
    required this.type,
  });

  final String time;
  final String message;
  final _LogType type;

  IconData get icon {
    switch (type) {
      case _LogType.step:
        return Icons.flag_outlined;
      case _LogType.info:
        return Icons.info_outline;
      case _LogType.success:
        return Icons.check_circle_outline;
      case _LogType.error:
        return Icons.error_outline;
    }
  }

  Color color(ColorScheme scheme) {
    switch (type) {
      case _LogType.step:
        return scheme.primary;
      case _LogType.info:
        return scheme.onSurface;
      case _LogType.success:
        return Colors.green.shade700;
      case _LogType.error:
        return scheme.error;
    }
  }
}
