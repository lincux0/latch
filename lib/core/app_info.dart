class AppInfo {
  static const String name = 'Latch';
  static const String tagline = '主机 · VPS 运维与 CLI Agent 控制台';
  static const String developer = 'zavier';
  static const String githubUrl = 'https://github.com/lincux0/latch';
  static const String updateManifestUrl = 'https://latchapp.top/version.json';
  static const String iconAsset = 'assets/branding/app_icon.png';
  static const String version = String.fromEnvironment(
    'APP_VERSION',
    defaultValue: '1.2.7',
  );
}
