import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../models/app_config.dart';
import '../services/config_store.dart';

class ConfigScreen extends StatefulWidget {
  const ConfigScreen({super.key});

  @override
  State<ConfigScreen> createState() => _ConfigScreenState();
}

class _ConfigScreenState extends State<ConfigScreen> {
  final _formKey = GlobalKey<FormState>();
  final _projectDirController = TextEditingController();
  final _pemController = TextEditingController();
  final _installerDirController = TextEditingController();
  final _back4appAppIdController = TextEditingController();
  final _back4appRestApiKeyController = TextEditingController();
  final _back4appFunctionsBaseUrlController = TextEditingController();
  final _back4appPublishFunctionController = TextEditingController();
  final _back4appPublishKeyIdController = TextEditingController();
  final _back4appDefaultInstallerUrlController = TextEditingController();
  final _ftpHostController = TextEditingController();
  final _ftpPortController = TextEditingController();
  final _ftpUsernameController = TextEditingController();
  final _ftpPasswordController = TextEditingController();
  final _ftpRemoteDirectoryController = TextEditingController();

  final _store = ConfigStore();
  bool _isLoading = true;
  bool _isSaving = false;
  String _versionInfoPath = '';
  String _versionNotesDirectory = '';
  String _releaseDirectory = '';
  String _webProjectDirectory = '';
  String _webRemoteDirectory = 'public_html';

  @override
  void initState() {
    super.initState();
    _loadConfig();
  }

  @override
  void dispose() {
    _projectDirController.dispose();
    _pemController.dispose();
    _installerDirController.dispose();
    _back4appAppIdController.dispose();
    _back4appRestApiKeyController.dispose();
    _back4appFunctionsBaseUrlController.dispose();
    _back4appPublishFunctionController.dispose();
    _back4appPublishKeyIdController.dispose();
    _back4appDefaultInstallerUrlController.dispose();
    _ftpHostController.dispose();
    _ftpPortController.dispose();
    _ftpUsernameController.dispose();
    _ftpPasswordController.dispose();
    _ftpRemoteDirectoryController.dispose();
    super.dispose();
  }

  Future<void> _loadConfig() async {
    final config = await _store.load();
    _projectDirController.text = config.projectDirectory;
    _pemController.text = config.pemPath;
    _installerDirController.text = config.installerDirectory;
    _back4appAppIdController.text = config.back4appAppId;
    _back4appRestApiKeyController.text = config.back4appRestApiKey;
    _back4appFunctionsBaseUrlController.text = config.back4appFunctionsBaseUrl;
    _back4appPublishFunctionController.text = config.back4appPublishFunction;
    _back4appPublishKeyIdController.text = config.back4appPublishKeyId;
    _back4appDefaultInstallerUrlController.text = _normalizeInstallerUrl(
      config.back4appDefaultInstallerUrl,
    );
    _ftpHostController.text = _normalizeHost(config.ftpHost);
    _ftpPortController.text = config.ftpPort.toString();
    _ftpUsernameController.text = config.ftpUsername;
    _ftpPasswordController.text = config.ftpPassword;
    _ftpRemoteDirectoryController.text = _normalizeRemoteDir(
      config.ftpRemoteDirectory,
    );
    _versionInfoPath = config.versionInfoPath;
    _versionNotesDirectory = config.versionNotesDirectory;
    _releaseDirectory = config.releaseDirectory;
    _webProjectDirectory = config.webProjectDirectory;
    _webRemoteDirectory = config.webRemoteDirectory;

    if (config.projectDirectory.isNotEmpty) {
      await _resolveProjectChildren(config.projectDirectory);
    }

    if (mounted) {
      setState(() {
        _isLoading = false;
      });
    }
  }

  Future<void> _pickPemFile() async {
    final result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: const ['pem'],
    );
    if (result == null || result.files.single.path == null) return;

    setState(() {
      _pemController.text = result.files.single.path!;
    });
  }

  Future<void> _pickInstallerDirectory() async {
    final selected = await FilePicker.platform.getDirectoryPath();
    if (selected == null || selected.isEmpty) return;

    setState(() {
      _installerDirController.text = selected;
    });
  }

  Future<void> _pickProjectDirectory() async {
    final selected = await FilePicker.platform.getDirectoryPath();
    if (selected == null || selected.isEmpty) return;

    setState(() {
      _projectDirController.text = selected;
    });
    await _resolveProjectChildren(selected);
  }

  Future<void> _resolveProjectChildren(String projectDirectory) async {
    final versionInfo = await _findVersionInfoFile(projectDirectory);
    final versionNotesDirectory = await _findVersionNotesDirectory(
      projectDirectory,
    );
    final releaseDir = await _findReleaseDirectory(projectDirectory);
    if (!mounted) return;
    setState(() {
      _versionInfoPath = versionInfo;
      _versionNotesDirectory = versionNotesDirectory;
      _releaseDirectory = releaseDir;
    });
  }

  Future<String> _findVersionInfoFile(String projectDirectory) async {
    final preferred = p.join(projectDirectory, 'lib', 'version_info.dart');
    if (File(preferred).existsSync()) {
      return preferred;
    }

    final root = Directory(projectDirectory);
    if (!root.existsSync()) {
      return preferred;
    }

    try {
      await for (final entity in root.list(
        recursive: true,
        followLinks: false,
      )) {
        if (entity is! File) continue;
        final name = p.basename(entity.path).toLowerCase();
        if (name == 'version_info.dart' || name == 'versioninfo.dart') {
          return entity.path;
        }
      }
    } catch (_) {
      return preferred;
    }

    return preferred;
  }

  Future<String> _findReleaseDirectory(String projectDirectory) async {
    final defaultPath = p.join(
      projectDirectory,
      'build',
      'windows',
      'x64',
      'runner',
      'Release',
    );
    if (Directory(defaultPath).existsSync()) {
      return defaultPath;
    }

    final windowsBuild = Directory(
      p.join(projectDirectory, 'build', 'windows'),
    );
    if (!windowsBuild.existsSync()) {
      return defaultPath;
    }

    try {
      await for (final entity in windowsBuild.list(
        recursive: true,
        followLinks: false,
      )) {
        if (entity is! Directory) continue;
        if (p.basename(entity.path).toLowerCase() == 'release') {
          return entity.path;
        }
      }
    } catch (_) {
      return defaultPath;
    }

    return defaultPath;
  }

  Future<String> _findVersionNotesDirectory(String projectDirectory) async {
    final preferred = p.join(projectDirectory, 'docs', 'version_notes');
    if (Directory(preferred).existsSync()) {
      return preferred;
    }

    final docsDirectory = Directory(p.join(projectDirectory, 'docs'));
    if (docsDirectory.existsSync()) {
      final nested = p.join(docsDirectory.path, 'version_notes');
      if (Directory(nested).existsSync()) {
        return nested;
      }
    }

    final root = Directory(projectDirectory);
    if (!root.existsSync()) {
      return preferred;
    }

    try {
      await for (final entity in root.list(
        recursive: true,
        followLinks: false,
      )) {
        if (entity is! Directory) continue;
        if (p.basename(entity.path).toLowerCase() == 'version_notes') {
          return entity.path;
        }
      }
    } catch (_) {
      return preferred;
    }

    return preferred;
  }

  Future<void> _save() async {
    final form = _formKey.currentState;
    if (form == null || !form.validate()) {
      return;
    }

    setState(() {
      _isSaving = true;
    });

    final config = AppConfig(
      projectDirectory: _projectDirController.text.trim(),
      pemPath: _pemController.text.trim(),
      versionInfoPath: _versionInfoPath.trim(),
      versionNotesDirectory: _versionNotesDirectory.trim(),
      releaseDirectory: _releaseDirectory.trim(),
      installerDirectory: _installerDirController.text.trim(),
      back4appAppId: _back4appAppIdController.text.trim(),
      back4appRestApiKey: _back4appRestApiKeyController.text.trim(),
      back4appFunctionsBaseUrl: _back4appFunctionsBaseUrlController.text.trim(),
      back4appPublishFunction: _back4appPublishFunctionController.text.trim(),
      back4appPublishKeyId: _back4appPublishKeyIdController.text.trim(),
      back4appDefaultInstallerUrl: _normalizeInstallerUrl(
        _back4appDefaultInstallerUrlController.text.trim(),
      ),
      ftpHost: _normalizeHost(_ftpHostController.text.trim()),
      ftpPort: int.tryParse(_ftpPortController.text.trim()) ?? 21,
      ftpUsername: _ftpUsernameController.text.trim(),
      ftpPassword: _ftpPasswordController.text.trim(),
      ftpRemoteDirectory: _normalizeRemoteDir(
        _ftpRemoteDirectoryController.text.trim(),
      ),
      webProjectDirectory: _webProjectDirectory,
      webRemoteDirectory: _webRemoteDirectory,
    );

    await _store.save(config);

    if (!mounted) return;
    setState(() {
      _isSaving = false;
    });

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Configuracoes salvas com sucesso.')),
    );
  }

  String? _requiredValidator(String? value) {
    if (value == null || value.trim().isEmpty) {
      return 'Campo obrigatorio';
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

  String _normalizeHost(String raw) {
    var host = raw.trim();
    host = host.replaceFirst(RegExp(r'^\w+://'), '');
    return host.replaceAll(RegExp(r'/+$'), '');
  }

  String _normalizeRemoteDir(String raw) {
    final parts = raw
        .trim()
        .replaceAll('\\', '/')
        .split('/')
        .map((p) => p.trim())
        .where((p) => p.isNotEmpty)
        .toList();
    if (parts.isEmpty) {
      return 'downloads';
    }
    return parts.last;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Atualizador AutoTok Pro')),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 860),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(24),
                  child: Form(
                    key: _formKey,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Configuracao',
                          style: TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 8),
                        const Text(
                          'Defina os caminhos base para automatizar build, assinatura e instalador.',
                        ),
                        const SizedBox(height: 24),
                        _PathField(
                          label: 'Pasta do projeto AutoTok',
                          controller: _projectDirController,
                          validator: _requiredValidator,
                          onPickPressed: _pickProjectDirectory,
                          buttonLabel: 'Selecionar pasta',
                          readOnly: true,
                        ),
                        const SizedBox(height: 16),
                        _ReadOnlyPath(
                          label: 'VersionInfo (.dart) detectado',
                          value: _versionInfoPath,
                        ),
                        const SizedBox(height: 16),
                        _ReadOnlyPath(
                          label: 'Pasta version_notes detectada',
                          value: _versionNotesDirectory,
                        ),
                        const SizedBox(height: 16),
                        _ReadOnlyPath(
                          label: 'Pasta Release detectada',
                          value: _releaseDirectory,
                        ),
                        const SizedBox(height: 16),
                        _PathField(
                          label: 'Chave de assinatura (.pem)',
                          controller: _pemController,
                          validator: _requiredValidator,
                          onPickPressed: _pickPemFile,
                          buttonLabel: 'Selecionar .pem',
                        ),
                        const SizedBox(height: 16),
                        _PathField(
                          label: 'Pasta do instalador (Inno Setup)',
                          controller: _installerDirController,
                          validator: _requiredValidator,
                          onPickPressed: _pickInstallerDirectory,
                          buttonLabel: 'Selecionar pasta',
                        ),
                        const SizedBox(height: 24),
                        const Text(
                          'Back4App (publicacao de versao)',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 12),
                        _TextOnlyField(
                          label: 'Application ID',
                          controller: _back4appAppIdController,
                        ),
                        const SizedBox(height: 12),
                        _TextOnlyField(
                          label: 'REST API Key',
                          controller: _back4appRestApiKeyController,
                          obscureText: true,
                        ),
                        const SizedBox(height: 12),
                        _TextOnlyField(
                          label: 'Functions Base URL',
                          controller: _back4appFunctionsBaseUrlController,
                        ),
                        const SizedBox(height: 12),
                        _TextOnlyField(
                          label: 'Cloud Function de publicacao',
                          controller: _back4appPublishFunctionController,
                        ),
                        const SizedBox(height: 12),
                        _TextOnlyField(
                          label: 'Key ID de publicacao',
                          controller: _back4appPublishKeyIdController,
                        ),
                        const SizedBox(height: 12),
                        _TextOnlyField(
                          label: 'URL padrao do instalador',
                          controller: _back4appDefaultInstallerUrlController,
                        ),
                        const SizedBox(height: 24),
                        const Text(
                          'FTP Hostinger (upload do instalador)',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 12),
                        _TextOnlyField(
                          label: 'Host FTP',
                          controller: _ftpHostController,
                        ),
                        const SizedBox(height: 12),
                        _TextOnlyField(
                          label: 'Porta FTP',
                          controller: _ftpPortController,
                        ),
                        const SizedBox(height: 12),
                        _TextOnlyField(
                          label: 'Usuario FTP',
                          controller: _ftpUsernameController,
                        ),
                        const SizedBox(height: 12),
                        _TextOnlyField(
                          label: 'Senha FTP',
                          controller: _ftpPasswordController,
                          obscureText: true,
                        ),
                        const SizedBox(height: 12),
                        _TextOnlyField(
                          label: 'Pasta remota FTP',
                          controller: _ftpRemoteDirectoryController,
                        ),
                        const SizedBox(height: 24),
                        Row(
                          children: [
                            FilledButton.icon(
                              onPressed: _isSaving ? null : _save,
                              icon: _isSaving
                                  ? const SizedBox(
                                      width: 16,
                                      height: 16,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : const Icon(Icons.save),
                              label: Text(
                                _isSaving
                                    ? 'Salvando...'
                                    : 'Salvar configuracoes',
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
    );
  }
}

class _PathField extends StatelessWidget {
  const _PathField({
    required this.label,
    required this.controller,
    required this.onPickPressed,
    required this.buttonLabel,
    this.validator,
    this.readOnly = false,
  });

  final String label;
  final TextEditingController controller;
  final Future<void> Function() onPickPressed;
  final String buttonLabel;
  final String? Function(String?)? validator;
  final bool readOnly;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: 8),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: TextFormField(
                controller: controller,
                validator: validator,
                readOnly: readOnly,
              ),
            ),
            const SizedBox(width: 8),
            OutlinedButton(onPressed: onPickPressed, child: Text(buttonLabel)),
          ],
        ),
      ],
    );
  }
}

class _ReadOnlyPath extends StatelessWidget {
  const _ReadOnlyPath({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: 8),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            border: Border.all(
              color: Theme.of(context).colorScheme.outlineVariant,
            ),
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text(
            value.isEmpty ? 'Nao encontrado ainda' : value,
            style: Theme.of(context).textTheme.bodyMedium,
          ),
        ),
      ],
    );
  }
}

class _TextOnlyField extends StatelessWidget {
  const _TextOnlyField({
    required this.label,
    required this.controller,
    this.obscureText = false,
  });

  final String label;
  final TextEditingController controller;
  final bool obscureText;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: 8),
        TextFormField(controller: controller, obscureText: obscureText),
      ],
    );
  }
}
