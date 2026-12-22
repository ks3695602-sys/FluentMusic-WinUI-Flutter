using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;
using System.IO.Compression;
using System.Linq;
using System.Net;
using System.Net.Http;
using System.Reflection;
using System.Text.Json;
using System.Text.RegularExpressions;
using System.Threading;
using System.Threading.Tasks;
using FluentMusic.Core;
using Microsoft.UI.Xaml;

namespace FluentMusic.Services;

/// <summary>Where an update is in its short life: checked, offered, downloaded, installing.</summary>
public enum UpdateState
{
    Idle,
    Checking,
    UpToDate,
    Available,
    Downloading,
    Ready,
    Installing,
    Failed,
}

/// <summary>The kinds of file a release can offer; the app picks the one it can install.</summary>
public enum UpdateAssetKind
{
    PortableZip,
    Msi,
    Setup,
}

/// <summary>One downloadable file in a release.</summary>
public sealed record UpdateAsset(UpdateAssetKind Kind, Uri Url, string Name, long Size);

/// <summary>A Windows release, with only the assets this app can install.</summary>
public sealed record UpdateRelease(
    Version Version,
    string Tag,
    string Name,
    string Notes,
    DateTimeOffset PublishedAt,
    IReadOnlyList<UpdateAsset> Assets)
{
    /// <summary>The best file for this copy: a portable archive where its folder can be
    /// written, otherwise the installer, which can replace files in a read-only location.</summary>
    public UpdateAsset? Preferred(bool writable)
    {
        UpdateAsset? Pick(UpdateAssetKind kind) => Assets.FirstOrDefault(asset => asset.Kind == kind);

        return writable
            ? Pick(UpdateAssetKind.PortableZip) ?? Pick(UpdateAssetKind.Setup) ?? Pick(UpdateAssetKind.Msi)
            : Pick(UpdateAssetKind.Msi) ?? Pick(UpdateAssetKind.Setup) ?? Pick(UpdateAssetKind.PortableZip);
    }
}

/// <summary>
/// FluentMusic's own updater, in the spirit of Unigram's: it asks GitHub quietly every
/// two minutes, shows the new build in Settings and in the shell, downloads it with a
/// progress bar, and swaps it in when the listener says install. Portable copies update
/// themselves in place; an installed copy hands over to the MSI.
///
/// Only releases carrying a Windows asset this app recognises are considered, so the
/// Android releases in the same repository never look like an update.
/// </summary>
public sealed class UpdateService
{
    public const string Repository = "ks3695602-sys/FluentMusic-WinUI-Flutter";

    /// <summary>The listener asked for frequent checks; two minutes is often enough to
    /// catch a release while the app is still open, without leaning on GitHub's limit.</summary>
    public static readonly TimeSpan CheckInterval = TimeSpan.FromMinutes(2);

    private const string ReleasesApi = "https://api.github.com/repos/" + Repository + "/releases?per_page=20";

    private static readonly Version AppVersion = ReadAppVersion();
    private static readonly HttpClient ApiHttp = CreateApiClient();
    private static readonly HttpClient DownloadHttp = CreateDownloadClient();

    private readonly SemaphoreSlim _checkGate = new(1, 1);
    private CancellationTokenSource? _loop;
    private List<UpdateRelease>? _cachedReleases;
    private string? _etag;
    private DateTimeOffset _rateLimitedUntil;
    private UpdateAsset? _asset;
    private string? _downloadedFile;
    private string? _stagingDirectory;
    private int _lastReportedPercent = -1;

    /// <summary>The one updater the shell, Settings and the window share.</summary>
    public static UpdateService Current { get; } = new();

    public UpdateState State { get; private set; } = UpdateState.Idle;

    /// <summary>The newer release, once one is found.</summary>
    public UpdateRelease? Latest { get; private set; }

    /// <summary>0 to 1 while the update downloads.</summary>
    public double Progress { get; private set; }

    /// <summary>The line Settings and the shell show; written for a person, not a log.</summary>
    public string Status { get; private set; } = "Automatic checks every 2 minutes.";

    /// <summary>The reason the last check or download failed, when there is one.</summary>
    public string? Error { get; private set; }

    public DateTimeOffset? LastChecked { get; private set; }

    public Version CurrentVersion => AppVersion;

    public bool HasUpdate => Latest is not null
        && State is UpdateState.Available or UpdateState.Downloading or UpdateState.Ready or UpdateState.Installing;

    /// <summary>Raised whenever the state, status or download progress changes.</summary>
    public event Action? Changed;

    /// <summary>Begins the quiet two-minute loop. Safe to call more than once.</summary>
    public void Start()
    {
        if (_loop is not null)
        {
            return;
        }

        _loop = new CancellationTokenSource();
        _ = LoopAsync(_loop.Token);
    }

    /// <summary>Stops the loop as the app closes; a download already running is left to finish
    /// only when it can, and an install owns the process from then on.</summary>
    public void Stop()
    {
        try
        {
            _loop?.Cancel();
        }
        catch (ObjectDisposedException)
        {
            // Already gone.
        }
    }

    private async Task LoopAsync(CancellationToken cancellation)
    {
        try
        {
            // Let the window, the sidecar and the first page settle before asking GitHub.
            await Task.Delay(TimeSpan.FromSeconds(8), cancellation);
        }
        catch (OperationCanceledException)
        {
            return;
        }

        while (!cancellation.IsCancellationRequested)
        {
            if (Settings.Current.ChecksForUpdates
                && State is not (UpdateState.Downloading or UpdateState.Ready or UpdateState.Installing))
            {
                await CheckAsync(manual: false, cancellation);
            }

            try
            {
                await Task.Delay(CheckInterval, cancellation);
            }
            catch (OperationCanceledException)
            {
                return;
            }
        }
    }

    /// <summary>Asks GitHub for the newest Windows release. A manual check reports a failure;
    /// the quiet loop keeps the last answer and tries again next time.</summary>
    public async Task CheckAsync(bool manual, CancellationToken cancellation = default)
    {
        if (!await _checkGate.WaitAsync(0, cancellation))
        {
            return;
        }

        try
        {
            if (State is UpdateState.Downloading or UpdateState.Ready or UpdateState.Installing)
            {
                return;
            }

            SetState(UpdateState.Checking, "Checking for updates…", error: null);

            if (DateTimeOffset.UtcNow < _rateLimitedUntil)
            {
                var wait = _rateLimitedUntil - DateTimeOffset.UtcNow;
                SetState(Latest is null ? UpdateState.Idle : UpdateState.Available,
                    $"GitHub asked us to wait {Math.Max(1, (int)wait.TotalMinutes)} min before checking again.",
                    error: null);
                return;
            }

            List<UpdateRelease> releases;
            try
            {
                releases = await FetchReleasesAsync(cancellation);
            }
            catch (OperationCanceledException) when (cancellation.IsCancellationRequested)
            {
                return;
            }
            catch (Exception error)
            {
                LastChecked = DateTimeOffset.Now;
                if (manual)
                {
                    SetState(UpdateState.Failed, "Couldn't check for updates.", error.Message);
                }
                else
                {
                    SetState(Latest is null ? UpdateState.Idle : UpdateState.Available,
                        "Couldn't check for updates — trying again shortly.", error.Message);
                }

                return;
            }

            LastChecked = DateTimeOffset.Now;
            var newest = releases
                .Where(release => release.Version > AppVersion)
                .OrderByDescending(release => release.Version)
                .FirstOrDefault();

            if (newest is null)
            {
                Latest = null;
                SetState(UpdateState.UpToDate, "You're on the latest version.", error: null);
                return;
            }

            Latest = newest;
            SetState(UpdateState.Available, $"FluentMusic {newest.Version} is available.", error: null);
        }
        finally
        {
            _checkGate.Release();
        }
    }

    /// <summary>Downloads the newest release, then prepares it for installation. A portable
    /// copy unpacks the archive in the update folder; an installed copy keeps the MSI.</summary>
    public async Task<bool> DownloadAsync(CancellationToken cancellation = default)
    {
        if (Latest is not { } release || State is UpdateState.Downloading or UpdateState.Installing)
        {
            return false;
        }

        var writable = CanWriteAppDirectory();
        var asset = release.Preferred(writable);
        if (asset is null)
        {
            SetState(UpdateState.Available, "This release has no Windows file to install.", "No .zip, .msi or setup.exe asset was found.");
            return false;
        }

        var directory = Path.Combine(
            Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData),
            "FluentMusic",
            "Updates",
            release.Version.ToString(3));
        Directory.CreateDirectory(directory);

        var file = Path.Combine(directory, asset.Name);
        var part = file + ".part";
        try
        {
            if (File.Exists(part))
            {
                File.Delete(part);
            }
        }
        catch (Exception)
        {
            // A stale part file only makes this attempt slower, never wrong.
        }

        _asset = asset;
        _downloadedFile = null;
        _stagingDirectory = null;
        Progress = 0;
        _lastReportedPercent = -1;
        SetState(UpdateState.Downloading, $"Downloading FluentMusic {release.Version}…", error: null);

        try
        {
            using var response = await DownloadHttp.GetAsync(asset.Url, HttpCompletionOption.ResponseHeadersRead, cancellation);
            response.EnsureSuccessStatusCode();
            var total = response.Content.Headers.ContentLength ?? asset.Size;

            await using (var source = await response.Content.ReadAsStreamAsync(cancellation))
            await using (var target = new FileStream(part, FileMode.Create, FileAccess.Write, FileShare.None,
                             81920, useAsync: true))
            {
                var buffer = new byte[81920];
                long read = 0;
                int count;
                while ((count = await source.ReadAsync(buffer.AsMemory(), cancellation)) > 0)
                {
                    await target.WriteAsync(buffer.AsMemory(0, count), cancellation);
                    read += count;
                    Progress = total > 0 ? Math.Clamp((double)read / total, 0, 0.999) : 0;
                    ReportProgress();
                }
            }

            if (asset.Size > 0 && new FileInfo(part).Length != asset.Size)
            {
                throw new IOException("The download was incomplete.");
            }

            if (File.Exists(file))
            {
                File.Delete(file);
            }

            File.Move(part, file);
            _downloadedFile = file;

            if (asset.Kind == UpdateAssetKind.PortableZip)
            {
                var staging = Path.Combine(directory, "staging");
                if (Directory.Exists(staging))
                {
                    Directory.Delete(staging, recursive: true);
                }

                Directory.CreateDirectory(staging);
                ZipFile.ExtractToDirectory(file, staging, overwriteFiles: true);
                if (!File.Exists(Path.Combine(staging, "FluentMusic.exe")))
                {
                    throw new InvalidDataException("The update archive did not contain FluentMusic.exe.");
                }

                _stagingDirectory = staging;
            }

            Progress = 1;
            SetState(UpdateState.Ready, $"FluentMusic {release.Version} is ready to install.", error: null);
            return true;
        }
        catch (OperationCanceledException)
        {
            SetState(UpdateState.Available, "The download was cancelled.", error: null);
            return false;
        }
        catch (Exception error)
        {
            try
            {
                if (File.Exists(part))
                {
                    File.Delete(part);
                }
            }
            catch (Exception)
            {
                // Nothing else to do with a partial file.
            }

            SetState(UpdateState.Available, "The update couldn't be downloaded.", error.Message);
            return false;
        }
    }

    /// <summary>
    /// Closes FluentMusic and lets the downloaded build take its place. The portable
    /// archive is copied by a tiny hidden script after this process exits, then the app
    /// starts again; the MSI path asks Windows Installer to do the same.
    /// </summary>
    public bool InstallAndRestart()
    {
        if (Latest is not { } release || State != UpdateState.Ready || _asset is null)
        {
            return false;
        }

        if (_asset.Kind == UpdateAssetKind.PortableZip)
        {
            if (_stagingDirectory is null || !File.Exists(Path.Combine(_stagingDirectory, "FluentMusic.exe")))
            {
                SetState(UpdateState.Available, "The downloaded update is incomplete.", "Download it again.");
                return false;
            }

            var exe = Environment.ProcessPath;
            if (string.IsNullOrEmpty(exe) || !File.Exists(exe))
            {
                SetState(UpdateState.Ready, "FluentMusic couldn't find its own folder.", exe);
                return false;
            }

            var appDirectory = Path.GetDirectoryName(exe);
            if (string.IsNullOrEmpty(appDirectory))
            {
                SetState(UpdateState.Ready, "FluentMusic couldn't find its own folder.", exe);
                return false;
            }

            var script = WriteZipSwapScript(_stagingDirectory, appDirectory, exe);
            SetState(UpdateState.Installing, "Restarting to finish the update…", error: null);
            PotSidecar.Stop();
            Process.Start(new ProcessStartInfo("cmd.exe", $"/d /c \"{script}\"")
            {
                CreateNoWindow = true,
                UseShellExecute = false,
                WindowStyle = ProcessWindowStyle.Hidden,
            });
            Application.Current.Exit();
            return true;
        }

        if (_downloadedFile is null)
        {
            return false;
        }

        SetState(UpdateState.Installing, "The installer will finish the update…", error: null);
        PotSidecar.Stop();
        var info = _asset.Kind == UpdateAssetKind.Msi
            ? new ProcessStartInfo("msiexec.exe", $"/i \"{_downloadedFile}\" /qb /norestart")
            : new ProcessStartInfo(_downloadedFile);
        info.UseShellExecute = true;
        info.Verb = "runas";

        try
        {
            Process.Start(info);
        }
        catch (Exception error)
        {
            SetState(UpdateState.Ready, "The installer couldn't start.", error.Message);
            return false;
        }

        Application.Current.Exit();
        return true;
    }

    /// <summary>Opens the release page, for a listener who wants to read before updating.</summary>
    public void OpenReleasePage()
    {
        var url = Latest is { } release
            ? $"https://github.com/{Repository}/releases/tag/{Uri.EscapeDataString(release.Tag)}"
            : $"https://github.com/{Repository}/releases";
        try
        {
            Process.Start(new ProcessStartInfo(url) { UseShellExecute = true });
        }
        catch (Exception)
        {
            // No browser: the same address is in the About card.
        }
    }

    private async Task<List<UpdateRelease>> FetchReleasesAsync(CancellationToken cancellation)
    {
        using var request = new HttpRequestMessage(HttpMethod.Get, ReleasesApi);
        request.Headers.TryAddWithoutValidation("Accept", "application/vnd.github+json");
        request.Headers.TryAddWithoutValidation("X-GitHub-Api-Version", "2022-11-28");
        if (!string.IsNullOrWhiteSpace(_etag))
        {
            request.Headers.TryAddWithoutValidation("If-None-Match", _etag);
        }

        using var response = await ApiHttp.SendAsync(request, HttpCompletionOption.ResponseHeadersRead, cancellation);
        if (response.StatusCode == HttpStatusCode.NotModified && _cachedReleases is not null)
        {
            return _cachedReleases;
        }

        if ((int)response.StatusCode is 403 or 429)
        {
            var reset = response.Headers.TryGetValues("X-RateLimit-Reset", out var values)
                && long.TryParse(values.FirstOrDefault(), out var seconds)
                    ? DateTimeOffset.FromUnixTimeSeconds(seconds)
                    : DateTimeOffset.UtcNow.AddMinutes(10);
            _rateLimitedUntil = reset;
            throw new InvalidOperationException("GitHub's request limit was reached.");
        }

        response.EnsureSuccessStatusCode();
        _etag = response.Headers.ETag?.Tag;

        await using var stream = await response.Content.ReadAsStreamAsync(cancellation);
        using var document = await JsonDocument.ParseAsync(stream, cancellationToken: cancellation);
        var releases = ParseReleases(document.RootElement);
        _cachedReleases = releases;
        return releases;
    }

    private static List<UpdateRelease> ParseReleases(JsonElement root)
    {
        var releases = new List<UpdateRelease>();
        if (root.ValueKind != JsonValueKind.Array)
        {
            return releases;
        }

        foreach (var item in root.EnumerateArray())
        {
            if (item.TryGetProperty("draft", out var draft) && draft.ValueKind == JsonValueKind.True)
            {
                continue;
            }

            var tag = GetString(item, "tag_name") ?? "";
            var name = GetString(item, "name") ?? tag;
            var version = ParseVersion(tag) ?? ParseVersion(name);
            if (version is null)
            {
                continue;
            }

            var assets = new List<UpdateAsset>();
            if (item.TryGetProperty("assets", out var assetsElement) && assetsElement.ValueKind == JsonValueKind.Array)
            {
                foreach (var asset in assetsElement.EnumerateArray())
                {
                    var assetName = GetString(asset, "name");
                    var url = GetString(asset, "browser_download_url");
                    if (string.IsNullOrWhiteSpace(assetName) || string.IsNullOrWhiteSpace(url))
                    {
                        continue;
                    }

                    if (KindOf(assetName) is not { } kind)
                    {
                        continue;
                    }

                    var size = asset.TryGetProperty("size", out var sizeElement)
                        && sizeElement.TryGetInt64(out var bytes)
                            ? bytes
                            : 0;
                    assets.Add(new UpdateAsset(kind, new Uri(url), assetName, size));
                }
            }

            if (assets.Count == 0)
            {
                continue;
            }

            var published = item.TryGetProperty("published_at", out var publishedElement)
                && publishedElement.TryGetDateTimeOffset(out var date)
                    ? date
                    : DateTimeOffset.MinValue;
            var notes = GetString(item, "body") ?? "";
            releases.Add(new UpdateRelease(
                Normalize(version),
                tag,
                name,
                notes,
                published,
                assets));
        }

        return releases;
    }

    private static UpdateAssetKind? KindOf(string name)
    {
        var lower = name.ToLowerInvariant();
        if (lower.EndsWith(".msi", StringComparison.Ordinal))
        {
            return UpdateAssetKind.Msi;
        }

        if (lower.EndsWith(".exe", StringComparison.Ordinal)
            && lower.Contains("setup", StringComparison.Ordinal))
        {
            return UpdateAssetKind.Setup;
        }

        // The Windows build's portable archive; the Flutter app's windows zip is not this app.
        if (lower.EndsWith("-portable.zip", StringComparison.Ordinal))
        {
            return UpdateAssetKind.PortableZip;
        }

        return null;
    }

    private static Version? ParseVersion(string? text)
    {
        if (string.IsNullOrWhiteSpace(text))
        {
            return null;
        }

        var match = Regex.Match(text, @"(\d+)\.(\d+)(?:\.(\d+))?(?:\.(\d+))?", RegexOptions.CultureInvariant);
        if (!match.Success
            || !int.TryParse(match.Groups[1].Value, out var major)
            || !int.TryParse(match.Groups[2].Value, out var minor))
        {
            return null;
        }

        var build = match.Groups[3].Success && int.TryParse(match.Groups[3].Value, out var patch) ? patch : 0;
        return new Version(major, minor, build);
    }

    private static Version Normalize(Version version) =>
        new(version.Major, version.Minor, Math.Max(0, version.Build));

    private static Version ReadAppVersion()
    {
        var version = Assembly.GetExecutingAssembly().GetName().Version ?? new Version(0, 1, 0);
        return Normalize(version);
    }

    private static string? GetString(JsonElement element, string property) =>
        element.TryGetProperty(property, out var value) && value.ValueKind == JsonValueKind.String
            ? value.GetString()
            : null;

    private static HttpClient CreateApiClient()
    {
        var client = new HttpClient { Timeout = TimeSpan.FromSeconds(25) };
        client.DefaultRequestHeaders.TryAddWithoutValidation("User-Agent", $"FluentMusic/{AppVersion}");
        return client;
    }

    private static HttpClient CreateDownloadClient()
    {
        var handler = new SocketsHttpHandler
        {
            AutomaticDecompression = DecompressionMethods.All,
            AllowAutoRedirect = true,
        };
        return new HttpClient(handler) { Timeout = TimeSpan.FromMinutes(30) };
    }

    private static bool CanWriteAppDirectory()
    {
        try
        {
            var probe = Path.Combine(AppContext.BaseDirectory, $".fm-update-{Guid.NewGuid():N}.tmp");
            using (File.Create(probe, 1, FileOptions.DeleteOnClose))
            {
                // DeleteOnClose leaves nothing behind on a writable folder.
            }

            return true;
        }
        catch (Exception)
        {
            return false;
        }
    }

    private static string WriteZipSwapScript(string staging, string appDirectory, string exe)
    {
        var script = Path.Combine(Path.GetTempPath(), $"FluentMusic-update-{Environment.ProcessId}.cmd");
        var log = Path.Combine(Path.GetTempPath(), "FluentMusic-update.log");
        var lines = new[]
        {
            "@echo off",
            "setlocal",
            ":wait",
            $"tasklist /FI \"PID eq {Environment.ProcessId}\" /NH 2>nul | find \"{Environment.ProcessId}\" >nul",
            "if not errorlevel 1 (",
            "  >nul timeout /t 1 /nobreak",
            "  goto wait",
            ")",
            ">nul timeout /t 2 /nobreak",
            $"robocopy \"{staging}\" \"{appDirectory}\" /E /IS /R:5 /W:2 /NFL /NDL /NJH /NJS /NP >>\"{log}\" 2>&1",
            $"start \"\" \"{exe}\"",
            "del \"%~f0\"",
        };
        File.WriteAllText(script, string.Join("\r\n", lines) + "\r\n");
        return script;
    }

    private void ReportProgress()
    {
        var percent = (int)(Progress * 100);
        if (percent == _lastReportedPercent)
        {
            return;
        }

        _lastReportedPercent = percent;
        Changed?.Invoke();
    }

    private void SetState(UpdateState state, string status, string? error)
    {
        State = state;
        Status = status;
        Error = error;
        Changed?.Invoke();
    }
}
