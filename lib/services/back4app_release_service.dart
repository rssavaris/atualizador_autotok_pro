import 'dart:convert';
import 'dart:io';
import 'dart:math';

import '../models/app_config.dart';
import 'version_signer.dart';

class Back4AppReleaseService {
  Back4AppReleaseService(this._signer);

  final VersionSigner _signer;
  final _random = Random.secure();

  Future<void> publishVersion({
    required AppConfig config,
    required String version,
    required String versionSignature,
    required String installerUrl,
    required String updateNote,
  }) async {
    _validate(config: config, installerUrl: installerUrl);

    final timestamp = DateTime.now().toUtc().millisecondsSinceEpoch ~/ 1000;
    final nonce = _randomNonce(24);
    final payloadToSign = jsonEncode({
      'action': 'publish_version_v1',
      'keyId': config.back4appPublishKeyId,
      'version': version,
      'versionSig': versionSignature,
      'urlInstalador': installerUrl,
      'notaAtualizacao': updateNote,
      'timestamp': timestamp,
      'nonce': nonce,
    });

    final adminSignature = await _signer.signText(
      text: payloadToSign,
      pemPath: config.pemPath,
    );

    final uri = Uri.parse(
      '${config.back4appFunctionsBaseUrl}/${config.back4appPublishFunction}',
    );
    final http = HttpClient();
    try {
      final req = await http.postUrl(uri);
      req.headers.set('Content-Type', 'application/json');
      req.headers.set('X-Parse-Application-Id', config.back4appAppId);
      req.headers.set('X-Parse-REST-API-Key', config.back4appRestApiKey);
      req.add(
        utf8.encode(
          jsonEncode({
            'version': version,
            'versionSig': versionSignature,
            'urlInstalador': installerUrl,
            'notaAtualizacao': updateNote,
            'auth': {
              'timestamp': timestamp,
              'nonce': nonce,
              'payload': payloadToSign,
              'signature': adminSignature,
              'keyId': config.back4appPublishKeyId,
            },
          }),
        ),
      );

      final res = await req.close();
      final body = await utf8.decodeStream(res);
      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw Exception('HTTP ${res.statusCode}: $body');
      }

      if (body.isEmpty) {
        throw Exception('Resposta vazia do Back4App.');
      }

      final decoded = jsonDecode(body);
      if (decoded is Map<String, dynamic> && decoded.containsKey('error')) {
        throw Exception(decoded['error']);
      }
    } finally {
      http.close(force: true);
    }
  }

  void _validate({
    required AppConfig config,
    required String installerUrl,
  }) {
    if (config.back4appAppId.trim().isEmpty) {
      throw Exception('Back4App Application ID nao configurado.');
    }
    if (config.back4appRestApiKey.trim().isEmpty) {
      throw Exception('Back4App REST API Key nao configurado.');
    }
    if (config.back4appFunctionsBaseUrl.trim().isEmpty) {
      throw Exception('Back4App Functions Base URL nao configurado.');
    }
    if (config.back4appPublishFunction.trim().isEmpty) {
      throw Exception('Cloud Function de publicacao nao configurada.');
    }
    if (config.back4appPublishKeyId.trim().isEmpty) {
      throw Exception('Key ID de publicacao nao configurado.');
    }
    if (installerUrl.trim().isEmpty) {
      throw Exception('URL do instalador obrigatoria para publicar.');
    }
    final uri = Uri.tryParse(installerUrl.trim());
    if (uri == null || !uri.hasScheme || uri.scheme != 'https') {
      throw Exception('URL do instalador invalida. Use URL HTTPS completa.');
    }
  }

  String _randomNonce(int length) {
    const chars = 'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';
    final out = StringBuffer();
    for (var i = 0; i < length; i++) {
      out.write(chars[_random.nextInt(chars.length)]);
    }
    return out.toString();
  }
}
