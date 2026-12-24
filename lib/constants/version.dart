/// Build-time fallback values. Keep in sync with `pubspec.yaml`.
///
/// Runtime values are read through `AppInfo` (package_info_plus); these
/// constants keep the UI correct in unit tests and during early boot before
/// the platform channel answers.
const appVersion = '1.5.10';
const appBuildNumber = '24';

/// Combined Windows + Android repository.
const appRepoOwner = 'ks3695602-sys';
const appRepoName = 'FluentMusic-WinUI-Flutter';
const appRepoUrl = 'https://github.com/$appRepoOwner/$appRepoName';
const appReleasesUrl = '$appRepoUrl/releases';
