class AppConfig {
  const AppConfig({
    required this.projectDirectory,
    required this.pemPath,
    required this.versionInfoPath,
    required this.versionNotesDirectory,
    required this.releaseDirectory,
    required this.installerDirectory,
    required this.back4appAppId,
    required this.back4appRestApiKey,
    required this.back4appFunctionsBaseUrl,
    required this.back4appPublishFunction,
    required this.back4appPublishKeyId,
    required this.back4appDefaultInstallerUrl,
    required this.ftpHost,
    required this.ftpPort,
    required this.ftpUsername,
    required this.ftpPassword,
    required this.ftpRemoteDirectory,
    required this.webProjectDirectory,
    required this.webRemoteDirectory,
  });

  factory AppConfig.empty() {
    return const AppConfig(
      projectDirectory: '',
      pemPath: '',
      versionInfoPath: '',
      versionNotesDirectory: '',
      releaseDirectory: '',
      installerDirectory: '',
      back4appAppId: '',
      back4appRestApiKey: '',
      back4appFunctionsBaseUrl: 'https://parseapi.back4app.com/functions',
      back4appPublishFunction: 'publicarVersaoSegura',
      back4appPublishKeyId: 'release-admin-1',
      back4appDefaultInstallerUrl:
          'https://autotokpro.com.br/public_html/downloads/AutoTokProSetup.exe',
      ftpHost: 'ftp.autotokpro.com.br',
      ftpPort: 21,
      ftpUsername: 'u240319731.savaris',
      ftpPassword: 'ID0hWCzr!',
      ftpRemoteDirectory: 'downloads',
      webProjectDirectory: '',
      webRemoteDirectory: '',
    );
  }

  final String projectDirectory;
  final String pemPath;
  final String versionInfoPath;
  final String versionNotesDirectory;
  final String releaseDirectory;
  final String installerDirectory;
  final String back4appAppId;
  final String back4appRestApiKey;
  final String back4appFunctionsBaseUrl;
  final String back4appPublishFunction;
  final String back4appPublishKeyId;
  final String back4appDefaultInstallerUrl;
  final String ftpHost;
  final int ftpPort;
  final String ftpUsername;
  final String ftpPassword;
  final String ftpRemoteDirectory;
  final String webProjectDirectory;
  final String webRemoteDirectory;

  AppConfig copyWith({
    String? projectDirectory,
    String? pemPath,
    String? versionInfoPath,
    String? versionNotesDirectory,
    String? releaseDirectory,
    String? installerDirectory,
    String? back4appAppId,
    String? back4appRestApiKey,
    String? back4appFunctionsBaseUrl,
    String? back4appPublishFunction,
    String? back4appPublishKeyId,
    String? back4appDefaultInstallerUrl,
    String? ftpHost,
    int? ftpPort,
    String? ftpUsername,
    String? ftpPassword,
    String? ftpRemoteDirectory,
    String? webProjectDirectory,
    String? webRemoteDirectory,
  }) {
    return AppConfig(
      projectDirectory: projectDirectory ?? this.projectDirectory,
      pemPath: pemPath ?? this.pemPath,
      versionInfoPath: versionInfoPath ?? this.versionInfoPath,
      versionNotesDirectory:
          versionNotesDirectory ?? this.versionNotesDirectory,
      releaseDirectory: releaseDirectory ?? this.releaseDirectory,
      installerDirectory: installerDirectory ?? this.installerDirectory,
      back4appAppId: back4appAppId ?? this.back4appAppId,
      back4appRestApiKey: back4appRestApiKey ?? this.back4appRestApiKey,
      back4appFunctionsBaseUrl:
          back4appFunctionsBaseUrl ?? this.back4appFunctionsBaseUrl,
      back4appPublishFunction:
          back4appPublishFunction ?? this.back4appPublishFunction,
      back4appPublishKeyId: back4appPublishKeyId ?? this.back4appPublishKeyId,
      back4appDefaultInstallerUrl:
          back4appDefaultInstallerUrl ?? this.back4appDefaultInstallerUrl,
      ftpHost: ftpHost ?? this.ftpHost,
      ftpPort: ftpPort ?? this.ftpPort,
      ftpUsername: ftpUsername ?? this.ftpUsername,
      ftpPassword: ftpPassword ?? this.ftpPassword,
      ftpRemoteDirectory: ftpRemoteDirectory ?? this.ftpRemoteDirectory,
      webProjectDirectory: webProjectDirectory ?? this.webProjectDirectory,
      webRemoteDirectory: webRemoteDirectory ?? this.webRemoteDirectory,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'projectDirectory': projectDirectory,
      'pemPath': pemPath,
      'versionInfoPath': versionInfoPath,
      'versionNotesDirectory': versionNotesDirectory,
      'releaseDirectory': releaseDirectory,
      'installerDirectory': installerDirectory,
      'back4appAppId': back4appAppId,
      'back4appRestApiKey': back4appRestApiKey,
      'back4appFunctionsBaseUrl': back4appFunctionsBaseUrl,
      'back4appPublishFunction': back4appPublishFunction,
      'back4appPublishKeyId': back4appPublishKeyId,
      'back4appDefaultInstallerUrl': back4appDefaultInstallerUrl,
      'ftpHost': ftpHost,
      'ftpPort': ftpPort,
      'ftpUsername': ftpUsername,
      'ftpPassword': ftpPassword,
      'ftpRemoteDirectory': ftpRemoteDirectory,
      'webProjectDirectory': webProjectDirectory,
      'webRemoteDirectory': webRemoteDirectory,
    };
  }

  factory AppConfig.fromMap(Map<String, dynamic> map) {
    return AppConfig(
      projectDirectory: map['projectDirectory'] as String? ?? '',
      pemPath: map['pemPath'] as String? ?? '',
      versionInfoPath: map['versionInfoPath'] as String? ?? '',
      versionNotesDirectory: map['versionNotesDirectory'] as String? ?? '',
      releaseDirectory: map['releaseDirectory'] as String? ?? '',
      installerDirectory: map['installerDirectory'] as String? ?? '',
      back4appAppId: map['back4appAppId'] as String? ?? '',
      back4appRestApiKey: map['back4appRestApiKey'] as String? ?? '',
      back4appFunctionsBaseUrl:
          map['back4appFunctionsBaseUrl'] as String? ??
          'https://parseapi.back4app.com/functions',
      back4appPublishFunction:
          map['back4appPublishFunction'] as String? ?? 'publicarVersaoSegura',
      back4appPublishKeyId:
          map['back4appPublishKeyId'] as String? ?? 'release-admin-1',
      back4appDefaultInstallerUrl:
          map['back4appDefaultInstallerUrl'] as String? ??
          'https://autotokpro.com.br/public_html/downloads/AutoTokProSetup.exe',
      ftpHost: map['ftpHost'] as String? ?? 'ftp.autotokpro.com.br',
      ftpPort: map['ftpPort'] as int? ?? 21,
      ftpUsername: map['ftpUsername'] as String? ?? 'u240319731.savaris',
      ftpPassword: map['ftpPassword'] as String? ?? 'ID0hWCzr!',
      ftpRemoteDirectory: map['ftpRemoteDirectory'] as String? ?? 'downloads',
      webProjectDirectory: map['webProjectDirectory'] as String? ?? '',
      webRemoteDirectory: map['webRemoteDirectory'] as String? ?? '',
    );
  }
}
