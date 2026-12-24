package com.fluentmusic.app

import android.content.ClipData
import android.content.ComponentName
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.PowerManager
import android.provider.Settings
import androidx.core.content.FileProvider
import androidx.core.view.WindowCompat
import com.ryanheise.audioservice.AudioServiceActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : AudioServiceActivity() {
  override fun onCreate(savedInstanceState: Bundle?) {
    WindowCompat.setDecorFitsSystemWindows(getWindow(), false)

    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
      splashScreen.setOnExitAnimationListener { splashScreenView -> splashScreenView.remove() }
    }

    super.onCreate(savedInstanceState)
  }

  override fun onResume() {
    super.onResume()
    applyHighRefreshRate()
  }

  /**
   * Registers the home-screen icon switcher channel.
   *
   * AudioServiceActivity shares one FlutterEngine with audio_service, so
   * configureFlutterEngine runs on every attach without re-registering plugins.
   */
  override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
    super.configureFlutterEngine(flutterEngine)
    MethodChannel(flutterEngine.dartExecutor.binaryMessenger, APP_ICON_CHANNEL)
      .setMethodCallHandler { call, result ->
        when (call.method) {
          "getIconStyle" -> result.success(enabledIconStyle())
          "setIconStyle" -> {
            val style = call.argument<String>("style")
            if (style == null) {
              result.error("invalid_args", "Missing icon style", null)
            } else {
              result.success(applyIconStyle(style))
            }
          }
          else -> result.notImplemented()
        }
      }
    MethodChannel(flutterEngine.dartExecutor.binaryMessenger, APP_UPDATE_CHANNEL)
      .setMethodCallHandler { call, result ->
        when (call.method) {
          "getUpdateDirectory" -> result.success(updateDirectory().absolutePath)
          "canInstallPackages" -> result.success(canInstallPackages())
          "openInstallPermissionSettings" -> result.success(openInstallPermissionSettings())
          "installApk" -> {
            val path = call.argument<String>("path")
            if (path.isNullOrBlank()) {
              result.error("invalid_args", "Missing APK path", null)
            } else {
              try {
                installApk(path)
                result.success(true)
              } catch (_: SecurityException) {
                result.error(
                  "permission_required",
                  "Allow FluentMusic to install unknown apps, then try again.",
                  null,
                )
              } catch (_: IllegalArgumentException) {
                result.error(
                  "invalid_path",
                  "The downloaded update file is not valid.",
                  null,
                )
              } catch (_: Exception) {
                result.error(
                  "install_failed",
                  "Android could not open the installer.",
                  null,
                )
              }
            }
          }
          else -> result.notImplemented()
        }
      }
  }

  /** App-private folder where the Dart downloader stores update APKs. */
  private fun updateDirectory(): File {
    val dir = File(filesDir, "updates")
    if (!dir.exists()) dir.mkdirs()
    return dir
  }

  /** Whether this app is allowed to launch the package installer. */
  private fun canInstallPackages(): Boolean {
    return Build.VERSION.SDK_INT < Build.VERSION_CODES.O ||
      packageManager.canRequestPackageInstalls()
  }

  /** Opens the "install unknown apps" screen for FluentMusic. */
  private fun openInstallPermissionSettings(): Boolean {
    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return true
    return try {
      startActivity(
        Intent(
          Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
          Uri.parse("package:$packageName"),
        ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
      )
      true
    } catch (_: Exception) {
      try {
        startActivity(
          Intent(Settings.ACTION_SECURITY_SETTINGS)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
        )
        true
      } catch (_: Exception) {
        false
      }
    }
  }

  /**
   * Launches Android's package installer for an APK inside [updateDirectory].
   *
   * The file is exposed through a FileProvider content URI with a temporary
   * read grant, so no external-storage permission is needed.
   */
  private fun installApk(path: String) {
    if (!canInstallPackages()) {
      throw SecurityException("Install permission required")
    }
    val directory = updateDirectory().canonicalFile
    val apk = File(path).canonicalFile
    if (!apk.isFile || !apk.path.startsWith(directory.path + File.separator)) {
      throw IllegalArgumentException("APK is outside the update directory")
    }
    val uri = FileProvider.getUriForFile(this, "$packageName.fileprovider", apk)
    val intent = Intent(Intent.ACTION_VIEW).apply {
      setDataAndType(uri, "application/vnd.android.package-archive")
      clipData = ClipData.newRawUri("update", uri)
      addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_ACTIVITY_NEW_TASK)
    }
    startActivity(intent)
  }

  /** The alias currently exposed to the launcher, falling back to default. */
  private fun enabledIconStyle(): String {
    val pm = packageManager
    val launchIntent = Intent(Intent.ACTION_MAIN)
      .addCategory(Intent.CATEGORY_LAUNCHER)
      .setPackage(packageName)
    val resolved = runCatching {
      pm.queryIntentActivities(launchIntent, 0)
    }.getOrDefault(emptyList())
    for (info in resolved) {
      val name = info.activityInfo?.name ?: continue
      val entry = ICON_ALIASES.entries.firstOrNull { it.value == name }
      if (entry != null) return entry.key
    }

    for ((style, alias) in ICON_ALIASES) {
      val state = runCatching {
        pm.getComponentEnabledSetting(ComponentName(packageName, alias))
      }.getOrDefault(PackageManager.COMPONENT_ENABLED_STATE_DEFAULT)
      if (state == PackageManager.COMPONENT_ENABLED_STATE_ENABLED ||
        (state == PackageManager.COMPONENT_ENABLED_STATE_DEFAULT && alias == DEFAULT_ICON_ALIAS)
      ) {
        return style
      }
    }
    return DEFAULT_ICON_STYLE
  }

  /**
   * Enables the alias for [style] and disables the others.
   *
   * The new alias is enabled before the old ones are disabled so the launcher
   * never sees zero launcher entries; DONT_KILL_APP keeps playback alive.
   */
  private fun applyIconStyle(style: String): Boolean {
    val target = ICON_ALIASES[style] ?: return false
    if (enabledIconStyle() == style) return true

    val pm = packageManager
    return try {
      pm.setComponentEnabledSetting(
        ComponentName(packageName, target),
        PackageManager.COMPONENT_ENABLED_STATE_ENABLED,
        PackageManager.DONT_KILL_APP,
      )
      for ((otherStyle, alias) in ICON_ALIASES) {
        if (otherStyle == style) continue
        pm.setComponentEnabledSetting(
          ComponentName(packageName, alias),
          PackageManager.COMPONENT_ENABLED_STATE_DISABLED,
          PackageManager.DONT_KILL_APP,
        )
      }
      true
    } catch (_: Exception) {
      false
    }
  }

  /**
   * Asks the display for its highest supported refresh rate.
   *
   * This is a request, not a guarantee: OEMs may cap the app, and battery
   * saver keeps the panel at its default rate so playback does not burn the
   * battery. All calls are guarded because some vendor ROMs throw from
   * setFrameRate even on API 30+.
   */
  private fun applyHighRefreshRate() {
    val powerManager = getSystemService(POWER_SERVICE) as? PowerManager
    if (powerManager?.isPowerSaveMode == true) return

    val window = window ?: return
    val currentDisplay = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
      this.display
    } else {
      @Suppress("DEPRECATION")
      windowManager.defaultDisplay
    } ?: return

    // Keep the current resolution and pick the fastest mode that shares it,
    // so asking for a high refresh rate cannot silently change the panel
    // resolution on devices that expose separate modes for both.
    val currentMode = currentDisplay.mode
    val bestMode = currentDisplay.supportedModes
      .filter {
        it.physicalWidth == currentMode.physicalWidth &&
          it.physicalHeight == currentMode.physicalHeight
      }
      .maxByOrNull { it.refreshRate }
      ?: currentDisplay.supportedModes.maxByOrNull { it.refreshRate }
      ?: return
    if (bestMode.refreshRate <= 60f) return

    runCatching {
      window.attributes = window.attributes.apply {
        preferredRefreshRate = bestMode.refreshRate
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
          preferredDisplayModeId = bestMode.modeId
        }
      }
    }
  }

  companion object {
    private const val APP_ICON_CHANNEL = "com.fluentmusic.app/app_icon"
    private const val APP_UPDATE_CHANNEL = "com.fluentmusic.app/app_update"
    private const val DEFAULT_ICON_STYLE = "default-liquid"
    private const val DEFAULT_ICON_ALIAS =
      "com.fluentmusic.app.icons.IconDefaultLiquid"

    /** Mirrors the Windows FluentMusic icon catalogue and the manifest aliases. */
    private val ICON_ALIASES = mapOf(
      "default-flat" to "com.fluentmusic.app.icons.IconDefaultFlat",
      "default-liquid" to "com.fluentmusic.app.icons.IconDefaultLiquid",
      "default-dark" to "com.fluentmusic.app.icons.IconDefaultDark",
      "dark-graphite" to "com.fluentmusic.app.icons.IconDarkGraphite",
      "liquid-glass-dark" to "com.fluentmusic.app.icons.IconLiquidGlassDark",
      "liquid-glass-orb" to "com.fluentmusic.app.icons.IconLiquidGlassOrb",
      "dark-round" to "com.fluentmusic.app.icons.IconDarkRound",
      "clear-glass" to "com.fluentmusic.app.icons.IconClearGlass",
      "monochrome" to "com.fluentmusic.app.icons.IconMonochrome",
      "tinted-purple" to "com.fluentmusic.app.icons.IconTintedPurple",
      "tinted-amber" to "com.fluentmusic.app.icons.IconTintedAmber",
      "tinted-green" to "com.fluentmusic.app.icons.IconTintedGreen",
      "tinted-blue" to "com.fluentmusic.app.icons.IconTintedBlue",
      "neon-purple" to "com.fluentmusic.app.icons.IconNeonPurple",
      "neon-red" to "com.fluentmusic.app.icons.IconNeonRed",
      "neon-green" to "com.fluentmusic.app.icons.IconNeonGreen",
      "neon-amber" to "com.fluentmusic.app.icons.IconNeonAmber",
      "neon-cyan" to "com.fluentmusic.app.icons.IconNeonCyan",
    )
  }
}
