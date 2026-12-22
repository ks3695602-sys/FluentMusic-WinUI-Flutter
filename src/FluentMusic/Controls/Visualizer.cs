using System;
using Microsoft.UI;
using Microsoft.UI.Dispatching;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media;
using Windows.UI;

namespace FluentMusic.Controls;

/// <summary>A compact five-bar playback visualizer. It follows the play state and stops
/// still when paused; the motion is decorative rather than an audio FFT, so it costs almost
/// nothing and stays smooth on every machine.</summary>
public sealed class Visualizer : UserControl
{
    private readonly Border[] _bars = new Border[5];
    private readonly DispatcherQueueTimer _timer;
    private bool _active;
    private double _phase;

    public Visualizer()
    {
        Width = 28;
        Height = 18;
        IsHitTestVisible = false;
        VerticalAlignment = VerticalAlignment.Center;

        var row = new StackPanel
        {
            Orientation = Orientation.Horizontal,
            Spacing = 2,
            HorizontalAlignment = HorizontalAlignment.Center,
            VerticalAlignment = VerticalAlignment.Center,
        };
        for (var i = 0; i < _bars.Length; i++)
        {
            var bar = new Border
            {
                Width = 3,
                Height = 4,
                CornerRadius = new CornerRadius(1.5),
                VerticalAlignment = VerticalAlignment.Bottom,
                Opacity = 0.82,
            };
            _bars[i] = bar;
            row.Children.Add(bar);
        }

        Content = row;

        _timer = DispatcherQueue.GetForCurrentThread().CreateTimer();
        _timer.Interval = TimeSpan.FromMilliseconds(40);
        _timer.IsRepeating = true;
        _timer.Tick += OnTick;

        Loaded += (_, _) =>
        {
            ApplyBrush();
            if (_active)
            {
                _timer.Start();
            }
        };
        Unloaded += (_, _) => _timer.Stop();
        ActualThemeChanged += (_, _) => ApplyBrush();
    }

    public void SetActive(bool active)
    {
        if (_active == active)
        {
            return;
        }

        _active = active;
        if (active)
        {
            _timer.Start();
        }
        else
        {
            _timer.Stop();
            Reset();
        }
    }

    private void ApplyBrush()
    {
        var color = ActualTheme == ElementTheme.Light ? Color.FromArgb(255, 32, 32, 36) : Colors.White;
        var brush = new SolidColorBrush(color);
        foreach (var bar in _bars)
        {
            bar.Background = brush;
        }
    }

    private void Reset()
    {
        foreach (var bar in _bars)
        {
            bar.Height = 4;
        }
    }

    private void OnTick(object? sender, object args)
    {
        if (!_active)
        {
            return;
        }

        _phase += 0.24;
        for (var i = 0; i < _bars.Length; i++)
        {
            var wave = Math.Sin(_phase * (1.0 + i * 0.17) + i * 1.35);
            var second = Math.Sin(_phase * 0.61 + i * 2.1) * 0.35;
            var normalized = Math.Clamp((wave + second + 1.35) / 2.35, 0.08, 1);
            _bars[i].Height = 4 + normalized * 13;
        }
    }
}