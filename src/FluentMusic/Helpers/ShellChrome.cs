using FluentMusic.Core;
using Microsoft.UI.Composition.SystemBackdrops;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Media;

namespace FluentMusic.Helpers;

/// <summary>
/// The shell's own chrome: the theme the listener chose and the material the window
/// is drawn over. The Now Playing page is always dark, the way it is on the Mac.
/// </summary>
public static class ShellChrome
{
    /// <summary>Applies the theme and the window material to the shell window.</summary>
    public static void ApplyTheme()
    {
        if (App.Shell?.Content is not FrameworkElement content)
        {
            return;
        }

        content.RequestedTheme = App.Settings.Theme switch
        {
            Theme.Light => ElementTheme.Light,
            Theme.Dark => ElementTheme.Dark,
            _ => ElementTheme.Default,
        };

        ApplyMaterial();
    }

    /// <summary>Puts the chosen backdrop material (Mica, Mica Alt, Acrylic, or Mica with an Acrylic sidebar) on the shell window.</summary>
    public static void ApplyMaterial(Window? window = null)
    {
        var shell = window ?? App.Shell;
        if (shell is null)
        {
            return;
        }

        shell.SystemBackdrop = App.Settings.WindowMaterial switch
        {
            WindowMaterial.MicaAlt => new MicaBackdrop { Kind = MicaKind.BaseAlt },
            WindowMaterial.Acrylic => new DesktopAcrylicBackdrop(),
            // Mica + Acrylic: the window stays Mica; the sidebar gets its own Acrylic layer.
            WindowMaterial.MicaAcrylic => new MicaBackdrop { Kind = MicaKind.Base },
            _ => new MicaBackdrop { Kind = MicaKind.Base },
        };

        if (shell is MainWindow main)
        {
            main.ApplySidebarMaterial();
        }
    }
}
