import 'dart:io';

class VersionFileService {
  static final RegExp _versionRegex = RegExp(
    r"static const String version\s*=\s*'([^']+)';",
  );

  static final RegExp _signatureRegex = RegExp(
    r"static const String signature\s*=\s*'[^']*';",
    multiLine: true,
  );

  Future<List<int>?> readVersionParts(String filePath) async {
    final file = File(filePath);
    if (!await file.exists()) {
      return null;
    }

    final content = await file.readAsString();
    final match = _versionRegex.firstMatch(content);
    if (match == null) {
      return null;
    }

    final rawVersion = match.group(1)!;
    final parts = rawVersion.split('.');
    if (parts.length < 4) {
      return null;
    }

    final parsed = <int>[];
    for (var i = 0; i < 4; i++) {
      final value = int.tryParse(parts[i]);
      if (value == null) {
        return null;
      }
      parsed.add(value);
    }

    return parsed;
  }

  Future<void> updateVersionAndSignature({
    required String filePath,
    required String version,
    required String signature,
  }) async {
    final file = File(filePath);
    if (!await file.exists()) {
      throw Exception('Arquivo version_info.dart nao encontrado: $filePath');
    }

    final content = await file.readAsString();
    if (!_versionRegex.hasMatch(content)) {
      throw Exception('Campo "version" nao encontrado em version_info.dart');
    }
    if (!_signatureRegex.hasMatch(content)) {
      throw Exception('Campo "signature" nao encontrado em version_info.dart');
    }

    var updated = content.replaceFirst(
      _versionRegex,
      "static const String version = '$version';",
    );

    updated = updated.replaceFirst(
      _signatureRegex,
      "static const String signature = '$signature';",
    );

    await file.writeAsString(updated);
  }
}