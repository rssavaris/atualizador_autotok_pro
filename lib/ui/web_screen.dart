import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../models/app_config.dart';
import '../services/config_store.dart';
import '../services/web_ftp_upload_service.dart';
import '../services/web_git_publish_service.dart';
import '../services/web_release_pipeline_service.dart';

class WebScreen extends StatefulWidget {
  const WebScreen({super.key});

  @override
  State<WebScreen> createState() => _WebScreenState();
}

class _WebScreenState extends State<WebScreen> {
  final _webProjectDirController = TextEditingController();
  final _webRemoteDirController = TextEditingController();
  final _store = ConfigStore();
  final _webBuildService = WebReleasePipelineService();
  final _webFtpUploadService = WebFtpUploadService();
  final _webGitPublishService = WebGitPublishService();

  bool _isLoading = true;
  bool _isSaving = false;
  bool _isCompiling = false;
  bool _isUploading = false;
  bool _isPublishingGit = false;
  bool _isPublishingGitRelease = false;
  bool _isRunningFullRelease = false;
  bool _showLogs = false;
  String? _pipelineStatus;
  final List<_LogEntry> _pipelineLogs = [];

  int _selectedIndex = 0;

  bool get _isBusy =>
      _isCompiling ||
      _isUploading ||
      _isPublishingGit ||
      _isPublishingGitRelease ||
      _isRunningFullRelease;

  @override
  void initState() {
    super.initState();
    _loadConfig();
  }

  @override
  void dispose() {
    _webProjectDirController.dispose();
    _webRemoteDirController.dispose();
    super.dispose();
  }

  Future<void> _loadConfig() async {
    final config = await _store.load();
    _webProjectDirController.text = config.webProjectDirectory;
    _webRemoteDirController.text = config.webRemoteDirectory;

    if (!mounted) return;
    setState(() {
      _isLoading = false;
    });
  }

  Future<void> _pickWebProjectDirectory() async {
    final selected = await FilePicker.platform.getDirectoryPath();
    if (selected == null || selected.isEmpty) return;

    setState(() {
      _webProjectDirController.text = selected;
    });
  }

  Future<void> _saveConfig() async {
    setState(() {
      _isSaving = true;
    });

    final current = await _store.load();
    final updated = current.copyWith(
      webProjectDirectory: _webProjectDirController.text.trim(),
      webRemoteDirectory: _webRemoteDirController.text.trim(),
    );
    await _store.save(updated);

    if (!mounted) return;
    setState(() {
      _isSaving = false;
    });

    _showMessage('Configuracao Web salva com sucesso.');
  }

  Future<AppConfig> _loadCurrentConfig() {
    return _store.load();
  }

  Future<void> _runWebCompile() async {
    if (_isBusy) return;

    setState(() {
      _isCompiling = true;
      _pipelineStatus = 'Compilando Flutter Web...';
      _pipelineLogs.clear();
      _showLogs = false;
    });
    _appendLog('Iniciando compilacao Flutter Web', _LogType.step);

    try {
      final config = await _loadCurrentConfig();
      await _webBuildService.buildWeb(
        config: config,
        onLog: (message) {
          debugPrint(message);
          _appendLogFromService(message);
        },
      );

      if (!mounted) return;
      setState(() {
        _pipelineStatus = 'Compilacao concluida com sucesso.';
      });
      _appendLog('Compilacao Web finalizada', _LogType.success);
      _showMessage('Build Web concluido com sucesso.');
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _pipelineStatus = 'Falha: $e';
      });
      _appendLog('Falha no build Web: $e', _LogType.error);
      _showMessage('Falha no build Web: $e');
    } finally {
      if (mounted) {
        setState(() {
          _isCompiling = false;
        });
      }
    }
  }

  Future<void> _runHostingerUpload() async {
    if (_isBusy) return;

    setState(() {
      _isUploading = true;
      _pipelineStatus = 'Enviando build Web para Hostinger...';
      _pipelineLogs.clear();
      _showLogs = false;
    });
    _appendLog('Iniciando upload Web via FTP', _LogType.step);

    try {
      final config = await _loadCurrentConfig();
      await _webFtpUploadService.uploadBuild(
        config: config,
        onLog: (message) {
          debugPrint(message);
          _appendLogFromService(message);
        },
      );

      if (!mounted) return;
      setState(() {
        _pipelineStatus = 'Upload concluido com sucesso.';
      });
      _appendLog('Upload Web para Hostinger concluido', _LogType.success);
      _showMessage('Upload Web para Hostinger concluido.');
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _pipelineStatus = 'Falha: $e';
      });
      _appendLog('Falha no upload Web: $e', _LogType.error);
      _showMessage('Falha no upload Web: $e');
    } finally {
      if (mounted) {
        setState(() {
          _isUploading = false;
        });
      }
    }
  }

  Future<void> _runGitPublish() async {
    if (_isBusy) return;

    final params = await _showGitDialog(includeTag: false);
    if (params == null) return;

    setState(() {
      _isPublishingGit = true;
      _pipelineStatus = 'Executando commit/push no Git...';
      _pipelineLogs.clear();
      _showLogs = false;
    });
    _appendLog('Iniciando commit/push Git Web', _LogType.step);

    try {
      final config = await _loadCurrentConfig();
      await _webGitPublishService.commitAndPush(
        config: config,
        commitMessage: params.commitMessage,
        onLog: (message) => _appendLog(message, _LogType.info),
      );

      if (!mounted) return;
      setState(() {
        _pipelineStatus = 'Commit/push concluidos com sucesso.';
      });
      _appendLog('Commit/push Git Web concluido', _LogType.success);
      _showMessage('Push no Git Web concluido.');
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _pipelineStatus = 'Falha: $e';
      });
      _appendLog('Falha no Git Web: $e', _LogType.error);
      _showMessage('Falha no Git Web: $e');
    } finally {
      if (mounted) {
        setState(() {
          _isPublishingGit = false;
        });
      }
    }
  }

  Future<void> _runGitTagRelease() async {
    if (_isBusy) return;

    final params = await _showGitDialog(includeTag: true);
    if (params == null) return;

    setState(() {
      _isPublishingGitRelease = true;
      _pipelineStatus = 'Executando Git com tag/release...';
      _pipelineLogs.clear();
      _showLogs = false;
    });
    _appendLog('Iniciando commit/push/tag Git Web', _LogType.step);

    try {
      final config = await _loadCurrentConfig();
      await _webGitPublishService.commitAndPush(
        config: config,
        commitMessage: params.commitMessage,
        tagName: params.tagName,
        tagMessage: params.commitMessage,
        onLog: (message) => _appendLog(message, _LogType.info),
      );

      if (!mounted) return;
      setState(() {
        _pipelineStatus = 'Git tag/release concluido com sucesso.';
      });
      _appendLog('Commit/push/tag Git Web concluido', _LogType.success);
      _showMessage('Git tag/release Web concluido.');
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _pipelineStatus = 'Falha: $e';
      });
      _appendLog('Falha no Git tag/release Web: $e', _LogType.error);
      _showMessage('Falha no Git tag/release Web: $e');
    } finally {
      if (mounted) {
        setState(() {
          _isPublishingGitRelease = false;
        });
      }
    }
  }

  Future<void> _runFullWebRelease() async {
    if (_isBusy) return;

    final params = await _showGitDialog(includeTag: true);
    if (params == null) return;

    setState(() {
      _isRunningFullRelease = true;
      _pipelineStatus = 'Executando release Web completo...';
      _pipelineLogs.clear();
      _showLogs = false;
    });

    try {
      final config = await _loadCurrentConfig();

      _appendLog('1/3 Compilar Flutter Web', _LogType.step);
      await _webBuildService.buildWeb(
        config: config,
        onLog: (message) {
          debugPrint(message);
          _appendLogFromService(message);
        },
      );
      _appendLog('Compilacao Web concluida', _LogType.success);

      _appendLog('2/3 Upload Web para Hostinger', _LogType.step);
      await _webFtpUploadService.uploadBuild(
        config: config,
        onLog: (message) {
          debugPrint(message);
          _appendLogFromService(message);
        },
      );
      _appendLog('Upload Web concluido', _LogType.success);

      _appendLog('3/3 Git commit/push/tag (release)', _LogType.step);
      await _webGitPublishService.commitAndPush(
        config: config,
        commitMessage: params.commitMessage,
        tagName: params.tagName,
        tagMessage: params.commitMessage,
        onLog: (message) => _appendLog(message, _LogType.info),
      );
      _appendLog('Git tag/release concluido', _LogType.success);

      if (!mounted) return;
      setState(() {
        _pipelineStatus = 'Release Web completo finalizado com sucesso.';
      });
      _showMessage('Release Web completo finalizado com sucesso.');
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _pipelineStatus = 'Falha: $e';
      });
      _appendLog('Falha no release Web completo: $e', _LogType.error);
      _showMessage('Falha no release Web completo: $e');
    } finally {
      if (mounted) {
        setState(() {
          _isRunningFullRelease = false;
        });
      }
    }
  }

  Future<_GitDialogResult?> _showGitDialog({required bool includeTag}) async {
    final commitController = TextEditingController(text: 'Atualizacao Web');
    final tagController = TextEditingController();

    final result = await showDialog<_GitDialogResult>(
      context: context,
      builder: (dialogContext) {
        return AlertDialog(
          title: Text(includeTag ? 'Git + Tag/Release' : 'Git Commit/Push'),
          content: SizedBox(
            width: 460,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: commitController,
                  decoration: const InputDecoration(
                    labelText: 'Mensagem do commit',
                    hintText: 'Ex.: Deploy web',
                  ),
                ),
                if (includeTag) ...[
                  const SizedBox(height: 12),
                  TextField(
                    controller: tagController,
                    decoration: const InputDecoration(
                      labelText: 'Tag/release',
                      hintText: 'Ex.: 1.2.3 (sera v1.2.3)',
                    ),
                  ),
                ],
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
                final commitMessage = commitController.text.trim();
                final tagValue = tagController.text.trim();

                if (includeTag && tagValue.isEmpty) {
                  ScaffoldMessenger.of(dialogContext).showSnackBar(
                    const SnackBar(content: Text('Informe a tag/release.')),
                  );
                  return;
                }

                Navigator.of(dialogContext).pop(
                  _GitDialogResult(
                    commitMessage: commitMessage.isEmpty
                        ? 'Atualizacao Web'
                        : commitMessage,
                    tagName: includeTag ? tagValue : null,
                  ),
                );
              },
              child: Text(includeTag ? 'Commit + Push + Tag' : 'Commit + Push'),
            ),
          ],
        );
      },
    );

    commitController.dispose();
    tagController.dispose();
    return result;
  }

  void _appendLogFromService(String message) {
    final lower = message.toLowerCase();
    final type =
        lower.contains('erro') ||
            lower.contains('falha') ||
            lower.contains('exception') ||
            lower.contains('invalid')
        ? _LogType.error
        : _LogType.info;
    _appendLog(message, type);
  }

  void _appendLog(String message, _LogType type) {
    final now = DateTime.now();
    final hh = now.hour.toString().padLeft(2, '0');
    final mm = now.minute.toString().padLeft(2, '0');
    final ss = now.second.toString().padLeft(2, '0');

    if (!mounted) {
      return;
    }

    setState(() {
      _pipelineLogs.add(
        _LogEntry(time: '$hh:$mm:$ss', message: message, type: type),
      );
      if (_pipelineLogs.length > 120) {
        _pipelineLogs.removeAt(0);
      }
    });
  }

  void _showMessage(String message) {
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    if (_isLoading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }

    final pages = [
      _WebUpdateTab(
        isCompiling: _isCompiling,
        isUploading: _isUploading,
        isPublishingGit: _isPublishingGit,
        isPublishingGitRelease: _isPublishingGitRelease,
        isRunningFullRelease: _isRunningFullRelease,
        isBusy: _isBusy,
        onRunAll: _runFullWebRelease,
        onCompile: _runWebCompile,
        onUpload: _runHostingerUpload,
        onGit: _runGitPublish,
        onGitTagRelease: _runGitTagRelease,
        pipelineStatus: _pipelineStatus,
        pipelineLogs: _pipelineLogs,
        showLogs: _showLogs,
        onToggleLogs: () {
          setState(() {
            _showLogs = !_showLogs;
          });
        },
      ),
      _WebConfigTab(
        webProjectDirController: _webProjectDirController,
        webRemoteDirController: _webRemoteDirController,
        isSaving: _isSaving,
        onPickDirectory: _pickWebProjectDirectory,
        onSave: _saveConfig,
      ),
    ];

    return Scaffold(
      appBar: AppBar(title: const Text('Atualizador Web')),
      body: pages[_selectedIndex],
      bottomNavigationBar: NavigationBar(
        selectedIndex: _selectedIndex,
        onDestinationSelected: (index) {
          setState(() {
            _selectedIndex = index;
          });
        },
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.system_update_alt),
            label: 'Atualizar',
          ),
          NavigationDestination(
            icon: Icon(Icons.settings),
            label: 'Configuracao',
          ),
        ],
      ),
    );
  }
}

class _WebUpdateTab extends StatelessWidget {
  const _WebUpdateTab({
    required this.isCompiling,
    required this.isUploading,
    required this.isPublishingGit,
    required this.isPublishingGitRelease,
    required this.isRunningFullRelease,
    required this.isBusy,
    required this.onRunAll,
    required this.onCompile,
    required this.onUpload,
    required this.onGit,
    required this.onGitTagRelease,
    required this.pipelineStatus,
    required this.pipelineLogs,
    required this.showLogs,
    required this.onToggleLogs,
  });

  final bool isCompiling;
  final bool isUploading;
  final bool isPublishingGit;
  final bool isPublishingGitRelease;
  final bool isRunningFullRelease;
  final bool isBusy;
  final Future<void> Function() onRunAll;
  final Future<void> Function() onCompile;
  final Future<void> Function() onUpload;
  final Future<void> Function() onGit;
  final Future<void> Function() onGitTagRelease;
  final String? pipelineStatus;
  final List<_LogEntry> pipelineLogs;
  final bool showLogs;
  final VoidCallback onToggleLogs;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 900),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Atualizacao Web',
                style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              const Text('Build, upload FTP e Git (commit/push/tag).'),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: isBusy
                      ? null
                      : () {
                          onRunAll();
                        },
                  icon: isRunningFullRelease
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.rocket_launch_outlined),
                  label: Text(
                    isRunningFullRelease
                        ? 'Executando release Web completo...'
                        : 'Release Web completo (1 clique)',
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: [
                  _IconActionButton(
                    tooltip: isCompiling
                        ? 'Compilando Flutter Web...'
                        : 'Compilar Flutter Web',
                    icon: isCompiling
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.web, size: 18),
                    onPressed: isBusy
                        ? null
                        : () {
                            onCompile();
                          },
                  ),
                  _IconActionButton(
                    tooltip: isUploading
                        ? 'Enviando para Hostinger...'
                        : 'Upload Web para Hostinger (FTP)',
                    icon: isUploading
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.cloud_upload_outlined, size: 18),
                    onPressed: isBusy
                        ? null
                        : () {
                            onUpload();
                          },
                  ),
                  _IconActionButton(
                    tooltip: isPublishingGit
                        ? 'Executando commit/push...'
                        : 'Git commit/push',
                    icon: isPublishingGit
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.account_tree_outlined, size: 18),
                    onPressed: isBusy
                        ? null
                        : () {
                            onGit();
                          },
                  ),
                  _IconActionButton(
                    tooltip: isPublishingGitRelease
                        ? 'Executando tag/release...'
                        : 'Git tag/release',
                    icon: isPublishingGitRelease
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.new_releases_outlined, size: 18),
                    onPressed: isBusy
                        ? null
                        : () {
                            onGitTagRelease();
                          },
                  ),
                ],
              ),
              if (pipelineStatus != null) ...[
                const SizedBox(height: 6),
                Text(
                  pipelineStatus!,
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
                if (pipelineLogs.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: onToggleLogs,
                      icon: Icon(
                        showLogs
                            ? Icons.keyboard_arrow_up
                            : Icons.keyboard_arrow_down,
                      ),
                      label: Text(showLogs ? 'Ocultar log' : 'Mostrar log'),
                    ),
                  ),
                ],
                if (pipelineLogs.isNotEmpty && showLogs) ...[
                  Expanded(
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: colors.surfaceContainerHighest,
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: ListView(
                        children: pipelineLogs.reversed
                            .map(
                              (entry) => Padding(
                                padding: const EdgeInsets.only(bottom: 4),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      entry.time,
                                      style: Theme.of(context)
                                          .textTheme
                                          .bodySmall
                                          ?.copyWith(
                                            color: colors.onSurfaceVariant,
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
                                              color: entry.color(colors),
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
                  ),
                ],
              ],
              if (pipelineStatus == null)
                const Expanded(
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text('Execute uma acao para iniciar o log.'),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _WebConfigTab extends StatelessWidget {
  const _WebConfigTab({
    required this.webProjectDirController,
    required this.webRemoteDirController,
    required this.isSaving,
    required this.onPickDirectory,
    required this.onSave,
  });

  final TextEditingController webProjectDirController;
  final TextEditingController webRemoteDirController;
  final bool isSaving;
  final Future<void> Function() onPickDirectory;
  final Future<void> Function() onSave;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 900),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Configuracao Web',
                style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              const Text('Defina o projeto web e o destino remoto no FTP.'),
              const SizedBox(height: 24),
              Text(
                'Pasta do projeto Web',
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const SizedBox(height: 8),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: TextField(
                      controller: webProjectDirController,
                      decoration: const InputDecoration(
                        border: OutlineInputBorder(),
                        hintText: 'Selecione a pasta do projeto web',
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton(
                    onPressed: () {
                      onPickDirectory();
                    },
                    child: const Text('Selecionar pasta'),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Text(
                'Pasta remota Web no FTP',
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const SizedBox(height: 8),
              TextField(
                controller: webRemoteDirController,
                decoration: const InputDecoration(
                  border: OutlineInputBorder(),
                  hintText: 'Vazio = raiz FTP | Ex.: ../public_html',
                ),
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                onPressed: isSaving
                    ? null
                    : () {
                        onSave();
                      },
                icon: isSaving
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.save),
                label: Text(
                  isSaving ? 'Salvando...' : 'Salvar configuracao web',
                ),
              ),
            ],
          ),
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

class _GitDialogResult {
  _GitDialogResult({required this.commitMessage, this.tagName});

  final String commitMessage;
  final String? tagName;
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
