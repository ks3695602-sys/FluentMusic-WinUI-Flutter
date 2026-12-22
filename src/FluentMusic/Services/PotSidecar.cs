using System;
using System.Collections.Generic;
using System.Diagnostics;
using System.IO;

namespace FluentMusic.Services;

/// <summary>
/// Runs the bundled stream sidecar beside the app: a WebPO token minter and a signed-in
/// resolver, both on loopback, using the node.exe and node_modules shipped in PotSidecar.
///
/// YouTube refuses anonymous /player calls on flagged networks; the app's own signed-in
/// cookies plus a freshly minted PO token make it answer again. The sidecar only lives as
/// long as the app: its stdin pipe closes when the app exits or crashes, and the scripts
/// then exit on their own.
/// </summary>
internal static class PotSidecar
{
    private static readonly object Gate = new();
    private static Process? _tokenServer;
    private static Process? _resolver;
    private static bool _started;

    public static void EnsureStarted()
    {
        lock (Gate)
        {
            if (_started) return;
            _started = true;
            try
            {
                var folder = Path.Combine(AppContext.BaseDirectory, "PotSidecar");
                var node = Path.Combine(folder, "node.exe");
                if (!File.Exists(node) || !File.Exists(Path.Combine(folder, "resolve.mjs"))) return;

                Start(node, folder, "token-server.mjs", new Dictionary<string, string>
                {
                    ["HOST"] = "127.0.0.1",
                    ["PORT"] = "18080",
                    ["WORKERS"] = "2",
                    ["PREWARM"] = "false",
                    ["FM_EXIT_ON_STDIN_EOF"] = "1",
                }, ref _tokenServer);
                Start(node, folder, "resolve.mjs", new Dictionary<string, string>
                {
                    ["RESOLVE_HOST"] = "127.0.0.1",
                    ["RESOLVE_PORT"] = "18081",
                    ["POT_URL"] = "http://127.0.0.1:18080",
                    ["FM_EXIT_ON_STDIN_EOF"] = "1",
                }, ref _resolver);
            }
            catch (Exception error)
            {
                App.WriteError("PotSidecar", error);
            }
        }
    }

    private static void Start(string node, string folder, string script,
        Dictionary<string, string> environment, ref Process? slot)
    {
        var info = new ProcessStartInfo(node, script)
        {
            WorkingDirectory = folder,
            UseShellExecute = false,
            CreateNoWindow = true,
            RedirectStandardInput = true,
            RedirectStandardOutput = true,
            RedirectStandardError = true,
        };
        foreach (var (key, value) in environment) info.Environment[key] = value;

        var process = new Process { StartInfo = info, EnableRaisingEvents = true };
        // Drain both pipes: an unread pipe fills up and blocks the sidecar's logging.
        process.OutputDataReceived += (_, _) => { };
        process.ErrorDataReceived += (_, _) => { };
        if (!process.Start()) return;
        process.BeginOutputReadLine();
        process.BeginErrorReadLine();
        slot = process;
    }

    public static void Stop()
    {
        lock (Gate)
        {
            foreach (var process in new[] { _resolver, _tokenServer })
            {
                if (process is null) continue;
                try
                {
                    if (!process.HasExited) process.Kill(entireProcessTree: true);
                }
                catch (Exception)
                {
                    // Already gone.
                }
                try
                {
                    process.Dispose();
                }
                catch (Exception)
                {
                    // Nothing to release.
                }
            }
            _resolver = null;
            _tokenServer = null;
            _started = false;
        }
    }
}
