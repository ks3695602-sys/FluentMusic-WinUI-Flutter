using System;
using FluentMusic.Helpers;
using FluentMusic.Interop;
using FluentMusic.Pages;
using Microsoft.UI.Windowing;
using Microsoft.UI.Xaml;
using Windows.Graphics;
using WinRT.Interop;

namespace FluentMusic;

/// <summary>
/// The floating player as Windows knows it: a borderless, always-on-top card with no OS
/// title bar or caption buttons. Its own tiny back and minimize buttons sit on the card,
/// and the whole surface is dragged with the native move loop. It is a second window, not
/// a restyle of the main one, so the library stays open behind it.
/// </summary>
public sealed class MiniPlayerWindow : Window
{
    private const int WidthDip = 264;
    private const int HeightDip = 473;
    private const int RadiusDip = 24;

    private readonly MiniPlayerPage _page;
    private readonly nint _hwnd;
    private OverlappedPresenter? _presenter;
    private string? _appliedIcon;

    public MiniPlayerWindow()
    {
        Title = "FluentMusic";

        _page = new MiniPlayerPage();
        Content = _page;

        _hwnd = WindowNative.GetWindowHandle(this);
        var appWindow = AppWindow;
        ApplyIcon();

        _presenter = OverlappedPresenter.Create();
        _presenter.SetBorderAndTitleBar(false, false);
        _presenter.IsAlwaysOnTop = true;
        _presenter.IsResizable = false;
        _presenter.IsMaximizable = false;
        _presenter.IsMinimizable = true;
        appWindow.SetPresenter(_presenter);

        ResizeCard();
        PlaceCard();

        _page.RestoreRequested += OnRestoreRequested;
        _page.MinimizeRequested += OnMinimizeRequested;
        _page.QueueRequested += OnQueueRequested;
        _page.DragRequested += OnDragRequested;
        Closed += (_, _) =>
        {
            _page.RestoreRequested -= OnRestoreRequested;
            _page.MinimizeRequested -= OnMinimizeRequested;
            _page.QueueRequested -= OnQueueRequested;
            _page.DragRequested -= OnDragRequested;
            _page.Detach();
        };
    }

    /// <summary>Puts the listener's mini player icon on this window; safe to call whenever
    /// the setting changes while the overlay is open.</summary>
    public void ApplyIcon()
    {
        var style = AppIcons.Resolve(App.Settings.AppIconMiniPlayer);
        if (string.Equals(_appliedIcon, style.Id, StringComparison.Ordinal))
        {
            return;
        }

        _appliedIcon = style.Id;
        AppWindow.SetIcon(style.IcoPath);
    }

    private void ResizeCard()
    {
        var scale = Math.Max(1.0, Win32.GetDpiForWindow(_hwnd) / 96.0);
        var width = (int)Math.Round(WidthDip * scale);
        var height = (int)Math.Round(HeightDip * scale);
        try
        {
            AppWindow.Resize(new SizeInt32(width, height));
            // Clip the borderless window to the card's own rounded corners.
            Win32.RoundWindowRegion(_hwnd, width, height, (int)Math.Round(RadiusDip * scale));
        }
        catch (Exception)
        {
            // The card still shows at the system's size if the shell refuses the size.
        }
    }

    private void PlaceCard()
    {
        try
        {
            var area = DisplayArea.GetFromWindowId(AppWindow.Id, DisplayAreaFallback.Primary);
            var work = area.WorkArea;
            var scale = Math.Max(1.0, Win32.GetDpiForWindow(_hwnd) / 96.0);
            var width = (int)Math.Round(WidthDip * scale);
            var height = (int)Math.Round(HeightDip * scale);
            var x = work.X + Math.Max(0, work.Width - width - 24);
            var y = work.Y + Math.Max(0, work.Height - height - 24);
            AppWindow.Move(new PointInt32(x, y));
        }
        catch (Exception)
        {
            // Windows' own placement is fine when the work area cannot be read.
        }
    }

    /// <summary>Leave the floating player and bring the library forward.</summary>
    private void OnRestoreRequested()
    {
        Close();
        App.Shell?.ShowFromTray();
    }

    private void OnMinimizeRequested() => _presenter?.Minimize();

    private void OnQueueRequested()
    {
        App.Shell?.ShowFromTray();
        App.Shell?.ShowNowPlaying("queue");
    }

    private void OnDragRequested() => Win32.BeginWindowDrag(_hwnd);
}
