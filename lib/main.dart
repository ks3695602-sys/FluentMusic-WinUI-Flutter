/*
 *     Copyright (C) 2026 Valeri Gokadze
 *
 *     Musify is free software: you can redistribute it and/or modify
 *     it under the terms of the GNU General Public License as published by
 *     the Free Software Foundation, either version 3 of the License, or
 *     (at your option) any later version.
 *
 *     Musify is distributed in the hope that it will be useful,
 *     but WITHOUT ANY WARRANTY; without even the implied warranty of
 *     MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 *     GNU General Public License for more details.
 *
 *     You should have received a copy of the GNU General Public License
 *     along with this program.  If not, see <https://www.gnu.org/licenses/>.
 *
 *
 *     For more information about Musify, including how to contribute,
 *     please visit: https://github.com/gokadzev/Musify
 */

import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:audio_service/audio_service.dart';
import 'package:dynamic_color/dynamic_color.dart';
import 'package:flutter/cupertino.dart' show CupertinoTheme, CupertinoThemeData;
import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hive_flutter/hive_flutter.dart';
import 'package:just_audio_media_kit/just_audio_media_kit.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:musify/desktop/windows_window.dart';
import 'package:musify/extensions/l10n.dart';
import 'package:musify/localization/app_localizations.dart';
import 'package:musify/mornye_player/l10n/l10n.dart' as mornye_l10n;
import 'package:musify/services/account_service.dart';
import 'package:musify/services/announcements/announcement_service.dart';
import 'package:musify/services/app_info.dart';
import 'package:musify/services/app_messenger.dart';
import 'package:musify/services/updates/update_cadence.dart';
import 'package:musify/services/updates/update_download_service.dart';
import 'package:musify/services/updates/update_installer.dart';
import 'package:musify/services/updates/update_service.dart';
import 'package:musify/widgets/updates/update_prompt.dart';
import 'package:musify/services/ytmusic_auth_service.dart';
import 'package:musify/services/ytmusic_library_store.dart';
import 'package:musify/services/audio_service.dart';
import 'package:musify/services/data_manager.dart';
import 'package:musify/services/desktop_media_artwork.dart';
import 'package:musify/services/io_service.dart';
import 'package:musify/services/linux_media_controls.dart';
import 'package:musify/services/listening_stats_service.dart';
import 'package:musify/services/logger_service.dart';
import 'package:musify/services/lyrics/lyrics_settings.dart';
import 'package:musify/services/playlist_sharing.dart';
import 'package:musify/services/playlists_manager.dart';
import 'package:musify/services/router_service.dart';
import 'package:musify/services/settings_manager.dart';
import 'package:musify/services/sync_service.dart';
import 'package:musify/services/windows_media_controls.dart';
import 'package:musify/theme/app_themes.dart';
import 'package:musify/theme/glass_config_controller.dart';
import 'package:musify/utilities/flutter_toast.dart';
import 'package:musify/utilities/language_utils.dart';
import 'package:musify/utilities/platform_utils.dart';
import 'package:musify/utilities/playlist_utils.dart';
import 'package:musify/utilities/sharing_intent.dart';
import 'package:path_provider/path_provider.dart';
import 'package:receive_sharing_intent/receive_sharing_intent.dart';

late MusifyAudioHandler audioHandler;
LinuxMediaControls? linuxMediaControls;
WindowsMediaControls? windowsMediaControls;
StreamSubscription<String?>? sharingIntentSubscription;
StreamSubscription<Uri?>? appLinksSubscription;

final logger = Logger();
final appLinks = AppLinks();

bool isFdroidBuild = false;

class Musify extends StatefulWidget {
  const Musify({super.key});

  static Future<void> updateAppState(
    BuildContext context, {
    ThemeMode? newThemeMode,
    Locale? newLocale,
    Color? newAccentColor,
    bool? useSystemColor,
  }) async {
    context.findAncestorStateOfType<_MusifyState>()!.changeSettings(
      newThemeMode: newThemeMode,
      newLocale: newLocale,
      newAccentColor: newAccentColor,
      systemColorStatus: useSystemColor,
    );
  }

  @override
  _MusifyState createState() => _MusifyState();
}

class _MusifyState extends State<Musify> with WidgetsBindingObserver {
  bool _keyboardVisible = false;
  Timer? _updateTimer;
  DateTime? _lastUpdateAttemptAt;
  bool _updateCheckInFlight = false;
  AppLifecycleState _lifecycleState = AppLifecycleState.resumed;

  void changeSettings({
    ThemeMode? newThemeMode,
    Locale? newLocale,
    Color? newAccentColor,
    bool? systemColorStatus,
  }) {
    setState(() {
      if (newThemeMode != null) {
        themeMode = newThemeMode;
        brightness = getBrightnessFromThemeMode(newThemeMode);
      }
      if (newLocale != null) {
        languageSetting = newLocale;
      }
      if (newAccentColor != null) {
        if (systemColorStatus != null &&
            useSystemColor.value != systemColorStatus) {
          useSystemColor.value = systemColorStatus;
          addOrUpdateData<bool>(
            'settings',
            'useSystemColor',
            systemColorStatus,
          );
        }
        primaryColorSetting = newAccentColor;
      }
    });
  }

  @override
  void initState() {
    super.initState();

    WidgetsBinding.instance.addObserver(this);

    if (isMobilePlatform) {
      unawaited(_setImmersiveSystemUi());
    }

    offlineMode.addListener(_onOfflineModeChanged);

    if (isMobilePlatform) {
      sharingIntentSubscription = ReceiveSharingIntent.getTextStream().listen(
        (String? value) async {
          await consumeYoutubeSharedTextIntent(
            value,
            audioHandler: audioHandler,
            onError: (error, stackTrace) {
              logger.log(
                'Error while playing shared song:',
                error: error,
                stackTrace: stackTrace,
              );
            },
          );
        },
        onError: (err) {
          logger.log('getTextStream error:', error: err);
        },
      );
    }

    try {
      LicenseRegistry.addLicense(() async* {
        final license = await rootBundle.loadString(
          'assets/licenses/paytone.txt',
        );
        yield LicenseEntryWithLineBreaks(['paytoneOne'], license);
      });
    } catch (e, stackTrace) {
      logger.log(
        'License Registration Error',
        error: e,
        stackTrace: stackTrace,
      );
    }

    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      unawaited(
        UpdateDownloadService.instance.reconcileDownloadedUpdate(
          currentVersion: AppInfo.version,
        ),
      );
      if (!isFdroidBuild) _startAutoUpdateChecks();
    });
  }

  /// Starts the 2-minute update timer and runs an immediate open/resume check.
  void _startAutoUpdateChecks({bool checkImmediately = true}) {
    _updateTimer?.cancel();
    if (isFdroidBuild) return;
    // Kick off the open check before arming the timer so `_lastUpdateAttemptAt`
    // is recorded first; otherwise the first tick can land a fraction of a
    // second short of the 2-minute throttle and skip a cycle.
    if (checkImmediately) {
      unawaited(_maybeCheckForUpdates(onOpen: true));
    }
    _updateTimer = Timer.periodic(kUpdateCheckInterval, (_) {
      unawaited(_maybeCheckForUpdates());
    });
  }

  void _stopAutoUpdateChecks() {
    _updateTimer?.cancel();
    _updateTimer = null;
  }

  Future<void> _maybeCheckForUpdates({bool onOpen = false}) async {
    if (_updateCheckInFlight) return;
    final allowed = onOpen
        ? shouldRunOpenUpdateCheck(
            autoChecksEnabled: UpdateService.instance.autoChecksEnabled,
            offline: offlineMode.value,
            fdroidBuild: isFdroidBuild,
            appResumed: _lifecycleState == AppLifecycleState.resumed,
            lastAttemptAt: _lastUpdateAttemptAt,
          )
        : shouldRunAutoUpdateCheck(
            autoChecksEnabled: UpdateService.instance.autoChecksEnabled,
            offline: offlineMode.value,
            fdroidBuild: isFdroidBuild,
            appResumed: _lifecycleState == AppLifecycleState.resumed,
            lastAttemptAt: _lastUpdateAttemptAt,
          );
    if (!allowed) return;

    _updateCheckInFlight = true;
    _lastUpdateAttemptAt = DateTime.now();
    try {
      // The timer already enforces the cadence; bypass the short result cache
      // so a check finishing just after a timer tick does not skip the next
      // cycle. Conditional ETag requests keep this cheap.
      final result = await UpdateService.instance.checkForUpdates(force: true);
      if (!mounted || !result.updateAvailable) return;
      if (!UpdateService.instance.shouldPrompt(result)) return;
      await UpdatePrompt.show(NavigationManager().context, result);
    } catch (_) {
      // Background checks stay silent; the Updates settings page reports
      // failures when the user asks for them explicitly.
    } finally {
      _updateCheckInFlight = false;
    }
  }

  Future<void> _setImmersiveSystemUi() async {
    if (!isMobilePlatform || _keyboardVisible) return;
    try {
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    } catch (error, stackTrace) {
      logger.log(
        'Could not enable immersive system UI',
        error: error,
        stackTrace: stackTrace,
      );
    }
  }

  void _updateKeyboardVisibility() {
    final visible = MediaQuery.viewInsetsOf(context).bottom > 0;
    if (visible == _keyboardVisible) return;
    _keyboardVisible = visible;
    if (!isMobilePlatform) return;
    unawaited(
      SystemChrome.setEnabledSystemUIMode(
        visible ? SystemUiMode.edgeToEdge : SystemUiMode.immersiveSticky,
      ),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    _lifecycleState = state;
    if (state == AppLifecycleState.resumed) {
      if (isMobilePlatform) unawaited(_setImmersiveSystemUi());
      // Opening or returning to the app always runs a fresh check right away,
      // not just when the next 2-minute timer tick happens to be due.
      if (!isFdroidBuild) {
        if (_updateTimer == null) {
          _startAutoUpdateChecks();
        } else {
          unawaited(_maybeCheckForUpdates(onOpen: true));
        }
      }
      unawaited(_resumePendingUpdateInstall());
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      _stopAutoUpdateChecks();
    }
    // Persist listening stats when the app leaves the foreground. This is the
    // reliable moment to snapshot and flush: unlike widget dispose, these
    // callbacks are delivered before the OS suspends or terminates the process.
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached) {
      listeningStatsService.recordListeningSessionProgress(
        wasPlaying: audioHandler.audioPlayer.playing,
      );
      unawaited(listeningStatsService.flush());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _stopAutoUpdateChecks();
    offlineMode.removeListener(_onOfflineModeChanged);

    unawaited(linuxMediaControls?.dispose());
    unawaited(windowsMediaControls?.dispose());
    Hive.close();
    unawaited(sharingIntentSubscription?.cancel());
    unawaited(appLinksSubscription?.cancel());
    super.dispose();
  }

  void _onOfflineModeChanged() {
    // Force rebuild when offline mode changes
    setState(() {});
    if (!offlineMode.value &&
        !isFdroidBuild &&
        _lifecycleState == AppLifecycleState.resumed) {
      // Coming back online should not wait for the next periodic tick.
      if (_updateTimer == null) {
        _startAutoUpdateChecks();
      } else {
        unawaited(_maybeCheckForUpdates(onOpen: true));
      }
    }
  }

  Future<void> _resumePendingUpdateInstall() async {
    if (!isAndroidPlatform) return;
    try {
      final result = await UpdateInstaller.instance.resumePendingInstall();
      if (result == null || !mounted) return;
      if (result.launched) {
        _showUpdateToast('Opening Android installer…');
      } else if (result.message != null && result.message!.isNotEmpty) {
        _showUpdateToast(result.message!);
      }
    } catch (_) {
      // Continuing an install after a permission screen is best-effort.
    }
  }

  void _showUpdateToast(String message) {
    try {
      showToast(NavigationManager().context, message);
    } catch (_) {
      // The navigator may not be ready during early lifecycle transitions.
    }
  }

  @override
  void didChangePlatformBrightness() {
    super.didChangePlatformBrightness();
    if (themeMode == ThemeMode.system) {
      setState(() {
        brightness = PlatformDispatcher.instance.platformBrightness;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    _updateKeyboardVisibility();
    return DynamicColorBuilder(
      builder: (lightColorScheme, darkColorScheme) {
        final lightScheme = getThemeColorScheme(
          lightColorScheme,
          Brightness.light,
        );
        final darkScheme = getThemeColorScheme(
          darkColorScheme,
          Brightness.dark,
        );

        final isDark = themeMode == ThemeMode.system
            ? (brightness == Brightness.dark)
            : (themeMode == ThemeMode.dark);

        if (isWindowsDesktop) {
          unawaited(applyDesktopWindowMaterial(dark: isDark));
        }

        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: SystemUiOverlayStyle(
            // True edge-to-edge: both bars stay transparent and the page
            // background/artwork draws behind them. Contrast enforcement is
            // what paints the solid white/black strip behind the gesture
            // handle on HyperOS/Android 14+, so it must stay off.
            statusBarColor: Colors.transparent,
            systemStatusBarContrastEnforced: false,
            systemNavigationBarColor: Colors.transparent,
            systemNavigationBarDividerColor: Colors.transparent,
            systemNavigationBarContrastEnforced: false,
            statusBarBrightness: isDark ? Brightness.light : Brightness.dark,
            statusBarIconBrightness: isDark
                ? Brightness.light
                : Brightness.dark,
            systemNavigationBarIconBrightness: isDark
                ? Brightness.light
                : Brightness.dark,
          ),
          child: MaterialApp.router(
            title: 'FluentMusic',
            scaffoldMessengerKey: appScaffoldMessengerKey,
            // GlassTheme.brightnessOf reads the Cupertino pin before it falls
            // back to the OS. Pinning here (instead of overriding GlassTheme
            // above the whole app) keeps every page's glass variant aligned
            // with the Material theme, while local dark overrides still work.
            builder: (context, child) => CupertinoTheme(
              data: CupertinoThemeData(
                brightness: isDark ? Brightness.dark : Brightness.light,
                primaryColor: (isDark ? darkScheme : lightScheme).primary,
              ),
              child: Material(type: MaterialType.transparency, child: child!),
            ),
            themeMode: themeMode,
            theme: getAppTheme(lightScheme),
            darkTheme: getAppTheme(darkScheme),
            localizationsDelegates: [
              AppLocalizations.delegate,
              mornye_l10n.AppLocalizations.delegate,
              ...GlobalMaterialLocalizations.delegates,
            ],
            supportedLocales: appSupportedLocales,
            locale: languageSetting,
            routerConfig: NavigationManager.router,
          ),
        );
      },
    );
  }
}

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await AppInfo.load();
  try {
    await LiquidGlassWidgets.initialize(warmUpMode: GlassWarmUpMode.always);
    debugPrint('[LiquidGlass] Shader pipeline initialized successfully.');
  } catch (e, stack) {
    debugPrint('[LiquidGlass] Initialization failed: $e\n$stack');
    FlutterError.reportError(
      FlutterErrorDetails(
        exception: e,
        stack: stack,
        library: 'liquid_glass_widgets',
        context: ErrorDescription('while initializing LiquidGlassWidgets'),
      ),
    );
  }

  try {
    await initialisation().timeout(
      const Duration(seconds: 4),
      onTimeout: () {
        debugPrint(
          'FluentMusic initialisation() timed out after 4 seconds; launching fallback UI.',
        );
      },
    );
  } catch (e, stack) {
    debugPrint('FluentMusic initialisation() exception: $e\n$stack');
  }

  // Ensure audioHandler is initialized even if initialization timed out or failed
  try {
    audioHandler;
  } catch (_) {
    try {
      audioHandler = MusifyAudioHandler();
    } catch (e) {
      debugPrint('Fallback audioHandler initialization error: $e');
    }
  }

  // Ensure applicationDirPath is initialized even if initialization timed out
  try {
    applicationDirPath;
  } catch (_) {
    try {
      applicationDirPath = (await getApplicationDocumentsDirectory()).path;
      await FilePaths.ensureDirectoriesExist();
    } catch (e) {
      debugPrint('Fallback applicationDirPath initialization error: $e');
    }
  }

  // Keep the global glass theme in sync with the Glass Lab tuner.
  glassConfigController.addListener(updateLiquidGlassTheme);

  try {
    await initializeDesktopWindow(dark: brightness == Brightness.dark);
  } catch (error, stackTrace) {
    debugPrint('[Desktop] Window setup failed: $error');
    debugPrintStack(stackTrace: stackTrace);
  }

  runApp(
    ProviderScope(
      child: GlassConfigScope(
        controller: glassConfigController,
        child: ValueListenableBuilder<GlassThemeData>(
          valueListenable: liquidGlassThemeNotifier,
          builder: (context, glassTheme, _) {
            return LiquidGlassWidgets.wrap(
              brightnessResolver: Theme.maybeBrightnessOf,
              theme: glassTheme,
              // The Glass Lab quality selector is authoritative. Runtime frame
              // probes and reduce-transparency used to silently demote premium
              // mid-session, which made the dock/pill look inconsistent.
              adaptiveQuality: false,
              respectSystemAccessibility: false,
              child: const Musify(),
            );
          },
        ),
      ),
    ),
  );
}

Future<void> initialisation() async {
  try {
    await Hive.initFlutter();

    await Future.wait([
      Hive.openBox('settings'),
      Hive.openBox('user'),
      Hive.openBox('userNoBackup'),
      Hive.openBox('cache'),
    ]);

    // Hive is finally open: load the optional provider token from encrypted
    // storage and migrate older plain-box values before the UI starts.
    // Paxsenix removed — no init function needed; settings load on demand.

    // Pick up the persisted Glass Lab values and push them into the global
    // theme before the first frame is built.
    glassConfigController.reloadFromStorage();
    updateLiquidGlassTheme();

    // Restore any finished in-app update APK so Updates can offer Install.
    UpdateDownloadService.instance.refreshDownloaded();

    // Restore the optional account session. Missing or corrupt data simply
    // means "guest mode", which is always fully usable.
    accountService.restoreFromStorage();

    // Restore the YouTube Music session (profile only; playback stays
    // anonymous and flag-gated).
    unawaited(
      ytMusicAuthService.load().then((_) async {
        if (!ytMusicAuthService.isConnected) return;
        await restoreYtMusicLibrary();
        await autoSyncYtMusicLibrary();
      }),
    );

    // Local-first sync: media starts instantly, and if the user has a cloud
    // account the library reconciles quietly after the first frame.
    SchedulerBinding.instance.addPostFrameCallback((_) {
      unawaited(syncService.autoSyncOnLaunch());
    });

    if (isMobilePlatform) {
      audioHandler = await AudioService.init(
        builder: MusifyAudioHandler.new,
        config: const AudioServiceConfig(
          androidNotificationChannelId: 'com.fluentmusic.app',
          androidNotificationChannelName: 'FluentMusic',
          androidNotificationIcon: 'drawable/ic_launcher_foreground',
          androidShowNotificationBadge: true,
          androidStopForegroundOnPause: false,
          // Handed to Android Auto on the browsable root. Without the search
          // flag the car never offers a search box, and without the content
          // style keys it falls back to an undifferentiated list of everything.
          androidBrowsableRootExtras: {
            AndroidContentStyle.supportedKey: true,
            AndroidContentStyle.browsableHintKey:
                AndroidContentStyle.gridItemHintValue,
            AndroidContentStyle.playableHintKey:
                AndroidContentStyle.listItemHintValue,
            'android.media.browse.SEARCH_SUPPORTED': true,
          },
        ),
      );
    } else {
      // Use the desktop audio backend without mobile service plugins.
      JustAudioMediaKit.title = 'FluentMusic';
      JustAudioMediaKit.ensureInitialized();
      audioHandler = MusifyAudioHandler();
    }

    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.windows) {
      final artwork = DesktopMediaArtwork();
      final controls = WindowsMediaControls(
        canGoNext: () => audioHandler.canSkipToNext,
        canGoPrevious: () => audioHandler.hasPrevious,
        navigationChanges: Listenable.merge([
          repeatNotifier,
          playNextSongAutomatically,
          offlineMode,
        ]),
        resolveArtwork: artwork.resolve,
        onError: (error, stackTrace) => logger.log(
          'Windows media controls error',
          error: error,
          stackTrace: stackTrace,
        ),
      );
      try {
        await controls.start(audioHandler);
        windowsMediaControls = controls;
      } catch (error, stackTrace) {
        logger.log(
          'Could not initialize Windows media controls',
          error: error,
          stackTrace: stackTrace,
        );
      }
    }

    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.linux) {
      final artwork = DesktopMediaArtwork();
      final controls = LinuxMediaControls(
        handler: audioHandler,
        skipToNext: () => audioHandler.skipToNext(
          playWhenReady: audioHandler.shouldContinuePlayback,
        ),
        skipToPrevious: () => audioHandler.skipToPrevious(
          playWhenReady: audioHandler.shouldContinuePlayback,
        ),
        resolveArtwork: artwork.resolve,
        volume: () => audioHandler.volume,
        volumeStream: audioHandler.volumeStream,
        setVolume: audioHandler.setVolume,
        canGoNext: () => audioHandler.canSkipToNext,
        navigationChanges: Listenable.merge([
          repeatNotifier,
          playNextSongAutomatically,
          offlineMode,
        ]),
        canGoPrevious: () => audioHandler.hasPrevious,
        raise: () =>
            const MethodChannel('musify/window').invokeMethod<void>('raise'),
        position: () => audioHandler.currentPositionData.position,
        onError: (error, stackTrace) => logger.log(
          'Linux media controls error',
          error: error,
          stackTrace: stackTrace,
        ),
      );
      try {
        await controls.start();
        linuxMediaControls = controls;
      } catch (error, stackTrace) {
        logger.log(
          'Could not initialize Linux media controls',
          error: error,
          stackTrace: stackTrace,
        );
      }
    }

    // Init router
    NavigationManager.instance;

    try {
      // Listen to incoming links while app is running
      appLinksSubscription = appLinks.uriLinkStream.listen(
        handleIncomingLink,
        onError: (err) {
          logger.log('URI link error:', error: err);
        },
      );
    } on PlatformException {
      logger.log('Failed to get initial uri');
    }

    if (!offlineMode.value) {
      unawaited(fetchAnnouncementOnly());
    }
  } catch (e, stackTrace) {
    logger.log('Initialization Error', error: e, stackTrace: stackTrace);
  }

  applicationDirPath = (await getApplicationDocumentsDirectory()).path;
  await FilePaths.ensureDirectoriesExist();
}

void handleIncomingLink(Uri? uri) async {
  if (uri == null ||
      (uri.scheme != 'fluentmusic' && uri.scheme != 'musify') ||
      uri.host != 'playlist')
    return;

  if (uri.pathSegments.length < 2 || uri.pathSegments[0] != 'custom') return;

  try {
    final encodedPlaylist = uri.pathSegments[1];
    final playlist = await PlaylistSharingService.decodeAndExpandPlaylist(
      encodedPlaylist,
    );

    if (playlist == null) {
      _showPlaylistError();
      return;
    }

    // Ensure the incoming playlist has a unique id so it can be removed later
    if (playlist['ytid'] == null || playlist['ytid'].toString().isEmpty) {
      playlist['ytid'] = PlaylistUtils.generateCustomPlaylistId();
    }

    // Check for duplicate by title and song ytids
    final incomingYtids = (playlist['list'] as List<dynamic>)
        .map((s) => s['ytid'].toString())
        .toList();

    final isDuplicate = PlaylistUtils.playlistExists(
      playlist,
      incomingYtids,
      userCustomPlaylists.value,
    );

    if (isDuplicate) {
      showToast(
        NavigationManager().context,
        ContextX(NavigationManager().context).l10n!.playlistAlreadyExists,
      );
    } else {
      userCustomPlaylists.value = [...userCustomPlaylists.value, playlist];
      unawaited(
        addOrUpdateData<List>(
          'user',
          'customPlaylists',
          userCustomPlaylists.value,
        ),
      );
      showToast(
        NavigationManager().context,
        '${ContextX(NavigationManager().context).l10n!.addedSuccess}!',
      );
    }
  } catch (e) {
    _showPlaylistError();
  }
}

void _showPlaylistError() {
  showToast(
    NavigationManager().context,
    ContextX(NavigationManager().context).l10n!.failedToLoadPlaylist,
  );
}
