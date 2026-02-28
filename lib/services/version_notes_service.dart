import 'dart:io';

import 'package:path/path.dart' as p;

class VersionNotesService {
  Future<PreparedReleaseNotes?> loadPreparedNotes({
    required String notesDirectory,
    required String currentVersion,
    List<int>? previousVersionParts,
    bool allowPreviousFallback = true,
  }) async {
    final dir = notesDirectory.trim();
    if (dir.isEmpty) {
      return null;
    }

    final candidates = <String>[];
    candidates.add(currentVersion);

    if (allowPreviousFallback) {
      if (previousVersionParts != null && previousVersionParts.length >= 4) {
        candidates.add(previousVersionParts.join('.'));
      } else {
        final fallback = _decrementBuild(currentVersion);
        if (fallback != null) {
          candidates.add(fallback);
        }
      }
    }

    for (final version in candidates) {
      final parsed = await _readVersionFile(dir, version);
      if (parsed != null) {
        return parsed;
      }
    }

    return null;
  }

  Future<PreparedReleaseNotes?> _readVersionFile(
    String notesDirectory,
    String version,
  ) async {
    final file = File(p.join(notesDirectory, '$version.md'));
    if (!await file.exists()) {
      return null;
    }

    final raw = await file.readAsString();
    final lines = raw.split(RegExp(r'\r?\n'));
    final tech = <String>[];
    final user = <String>[];

    var section = '';
    final sectionTechRegex = RegExp(
      r'^\s*(?:-\s*)?(?:##\s*)?tech_changes\s*:\s*$',
      caseSensitive: false,
    );
    final sectionUserRegex = RegExp(
      r'^\s*(?:-\s*)?(?:##\s*)?user_notes\s*:\s*$',
      caseSensitive: false,
    );
    final sectionMarkdownTechRegex = RegExp(
      r'^\s*##\s*tech_changes\s*$',
      caseSensitive: false,
    );
    final sectionMarkdownUserRegex = RegExp(
      r'^\s*##\s*user_notes\s*$',
      caseSensitive: false,
    );
    final topLevelSectionRegex = RegExp(r'^\s*[a-zA-Z_][a-zA-Z0-9_]*\s*:\s*$');
    final bulletRegex = RegExp(r'^\s*-\s+(.+)$');
    final numberedRegex = RegExp(r'^\s*\d+[.)]\s+(.+)$');

    for (final line in lines) {
      if (sectionTechRegex.hasMatch(line) ||
          sectionMarkdownTechRegex.hasMatch(line)) {
        section = 'tech';
        continue;
      }
      if (sectionUserRegex.hasMatch(line) ||
          sectionMarkdownUserRegex.hasMatch(line)) {
        section = 'user';
        continue;
      }

      if (line.trim().isEmpty) {
        continue;
      }

      if (topLevelSectionRegex.hasMatch(line) ||
          line.trimLeft().startsWith('## ')) {
        section = '';
        continue;
      }

      if (section != 'tech' && section != 'user') {
        continue;
      }

      final bulletMatch = bulletRegex.firstMatch(line);
      final numberedMatch = numberedRegex.firstMatch(line);
      final rawItem = bulletMatch?.group(1) ?? numberedMatch?.group(1) ?? line;
      final item = rawItem.trim();
      if (item.isEmpty) {
        continue;
      }

      if (section == 'tech') {
        tech.add(item);
      } else {
        user.add(item);
      }
    }

    return PreparedReleaseNotes(
      sourceVersion: version,
      githubNote: _formatBulletList(tech),
      back4appNote: _formatBulletList(user),
    );
  }

  String _formatBulletList(List<String> items) {
    if (items.isEmpty) {
      return '';
    }
    return items.map((item) => '- $item').join('\n');
  }

  String? _decrementBuild(String version) {
    final parts = version.split('.');
    if (parts.length < 4) {
      return null;
    }
    final parsed = parts.map(int.tryParse).toList();
    if (parsed.any((value) => value == null)) {
      return null;
    }
    final build = parsed[3]!;
    if (build <= 0) {
      return null;
    }
    parsed[3] = build - 1;
    return parsed.cast<int>().join('.');
  }
}

class PreparedReleaseNotes {
  const PreparedReleaseNotes({
    required this.sourceVersion,
    required this.githubNote,
    required this.back4appNote,
  });

  final String sourceVersion;
  final String githubNote;
  final String back4appNote;
}
