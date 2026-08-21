import 'dart:async';
import 'dart:convert';
import 'dart:io';

import '../models/app_config.dart';

/// Atualiza VersaoMobile no MongoDB via SSH + mongosh.
class MobileAtlasService {
  static const _mongoUri =
      'mongodb://parseApp:c7c5a2cb5787cc2ea9e0089577145692d40b4613@127.0.0.1:27017/autotokpro?authSource=autotokpro';

  Future<void> publishVersion({
    required AppConfig config,
    required String version,
    required String apkUrl,
    required String updateNote,
    required void Function(String) onLog,
  }) async {
    _validate(config);

    final sshPath = await _resolveSshPath();
    if (sshPath == null) {
      throw Exception('ssh nao encontrado. Instale Git for Windows ou OpenSSH.');
    }

    // Escapa caracteres especiais para JS/shell
    final safeVersion = version.replaceAll('"', '').replaceAll("'", '');
    final safeUrl = apkUrl.replaceAll('"', '').replaceAll("'", '');
    // Teto de 2000 chars: a nota vai como ARGUMENTO do ssh e o CreateProcess
    // do Windows corta a linha em ~32k — nota gigante derruba o comando (visto
    // no fluxo git em 21/08/2026). Nota de update pro cliente é curta mesmo.
    final notaLimitada = updateNote.length > 2000
        ? updateNote.substring(0, 2000)
        : updateNote;
    final safeNote = notaLimitada
        .replaceAll('\\', '\\\\')
        .replaceAll('"', '\\"')
        .replaceAll("'", "\\'")
        .replaceAll('\n', '\\n');

    // _id segue padrao: mobile_v1_4_0_2
    final docId = 'mobile_v${safeVersion.replaceAll('.', '_')}';

    // JS com duas operacoes:
    // 1. Desativa todos os docs ativos
    // 2. Upsert com _id correto, _created_at so no insert
    final evalJs =
        'db.VersaoMobile.updateMany({ativo:true},{\$set:{ativo:false}});'
        'db.VersaoMobile.updateOne('
        '{_id:"$docId"},'
        '{\$set:{versao:"$safeVersion",urlInstalador:"$safeUrl",notaAtualizacao:"$safeNote",ativo:true,required:false,_updated_at:new Date()},'
        '\$setOnInsert:{_id:"$docId",_created_at:new Date()}},'
        '{upsert:true}'
        ')';

    // Monta comando remoto: mongosh 'URI' --eval 'JS'
    final remoteCmd = "mongosh '$_mongoUri' --eval '$evalJs'";

    onLog('Atualizando VersaoMobile no MongoDB...');
    onLog('  Versao: $version');
    onLog('  URL   : $apkUrl');
    onLog('[ssh] executando mongosh no servidor...');

    final args = [
      '-i', config.sshKeyPath,
      '-o', 'StrictHostKeyChecking=no',
      '-o', 'BatchMode=yes',
      '${config.sshUsername}@${config.sshHost}',
      remoteCmd,
    ];

    final process = await Process.start(sshPath, args, runInShell: false);

    final stdoutBuffer = StringBuffer();
    final stderrBuffer = StringBuffer();

    process.stdout
        .transform(SystemEncoding().decoder)
        .transform(const LineSplitter())
        .listen((line) {
      stdoutBuffer.writeln(line);
      onLog('[mongosh] $line');
    });
    process.stderr
        .transform(SystemEncoding().decoder)
        .transform(const LineSplitter())
        .listen((line) {
      stderrBuffer.writeln(line);
      onLog('[mongosh] $line');
    });

    final exitCode = await process.exitCode.timeout(
      const Duration(minutes: 2),
      onTimeout: () {
        process.kill(ProcessSignal.sigterm);
        throw TimeoutException('Timeout ao executar mongosh.');
      },
    );

    if (exitCode != 0) {
      final err = stderrBuffer.toString().trim();
      throw Exception(
        err.isEmpty
            ? 'mongosh falhou com codigo $exitCode.'
            : 'mongosh falhou: $err',
      );
    }

    // Verifica sucesso: acknowledged deve ser true
    final output = stdoutBuffer.toString();
    if (output.contains('acknowledged: false')) {
      throw Exception('MongoDB nao confirmou a operacao (acknowledged: false).');
    }

    onLog('VersaoMobile atualizado com sucesso.');
  }

  void _validate(AppConfig config) {
    if (config.sshHost.trim().isEmpty) {
      throw Exception('SSH host nao configurado.');
    }
    if (config.sshKeyPath.trim().isEmpty) {
      throw Exception('Chave SSH nao configurada.');
    }
  }

  Future<String?> _resolveSshPath() async {
    final candidates = [
      r'C:\Windows\System32\OpenSSH\ssh.exe',
      r'C:\Windows\SysWOW64\OpenSSH\ssh.exe',
      r'C:\Program Files\Git\usr\bin\ssh.exe',
      r'C:\Program Files\Git\bin\ssh.exe',
    ];
    for (final c in candidates) {
      if (await File(c).exists()) return c;
    }
    try {
      final result = await Process.run('where', ['ssh'], runInShell: true);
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
}
