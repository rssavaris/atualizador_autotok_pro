import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:basic_utils/basic_utils.dart';

class VersionSigner {
  Future<String> signVersion({
    required String version,
    required String pemPath,
  }) {
    return signText(
      text: version,
      pemPath: pemPath,
    );
  }

  Future<String> signText({
    required String text,
    required String pemPath,
  }) async {
    final file = File(pemPath);
    if (!await file.exists()) {
      throw Exception('Arquivo .pem nao encontrado: $pemPath');
    }

    final pem = await file.readAsString();

    RSAPrivateKey privateKey;
    try {
      privateKey = CryptoUtils.rsaPrivateKeyFromPem(pem);
    } catch (_) {
      throw Exception('Nao foi possivel ler a chave privada .pem.');
    }

    final signer = Signer('SHA-256/RSA');
    signer.init(true, PrivateKeyParameter<RSAPrivateKey>(privateKey));

    final signature = signer.generateSignature(
      Uint8List.fromList(utf8.encode(text)),
    );

    if (signature is! RSASignature) {
      throw Exception('Falha ao gerar assinatura RSA.');
    }

    return base64Encode(signature.bytes);
  }
}
