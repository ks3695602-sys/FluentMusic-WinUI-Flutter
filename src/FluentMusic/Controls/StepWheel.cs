using System;
using System.Runtime.CompilerServices;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Input;
using Microsoft.UI.Xaml.Media;

namespace FluentMusic.Controls;

/// <summary>
/// For rows that step with their arrows: the wheel over the element scrolls the page around it
/// instead of moving the row itself. Attach to the row's inner panel (inside its scroll viewer)
/// so the event is caught before the row's own scroll viewer sees it.
///
/// The page is moved with an animated ChangeView toward an accumulated target, so a wheel
/// over the row scrolls exactly as smoothly as the rest of the page instead of stepping in
/// hard 64px jumps.
/// </summary>
public static class StepWheel
{
    private const double WheelStep = 64;
    private const long IdleResetMs = 280;

    private sealed class Target
    {
        public double Offset;
        public long At;
    }

    private static readonly ConditionalWeakTable<ScrollViewer, Target> Targets = new();

    public static readonly DependencyProperty ForwardToPageProperty = DependencyProperty.RegisterAttached(
        "ForwardToPage", typeof(bool), typeof(StepWheel), new PropertyMetadata(false, OnChanged));

    public static bool GetForwardToPage(DependencyObject d) => (bool)d.GetValue(ForwardToPageProperty);

    public static void SetForwardToPage(DependencyObject d, bool value) => d.SetValue(ForwardToPageProperty, value);

    private static void OnChanged(DependencyObject d, DependencyPropertyChangedEventArgs args)
    {
        if (d is not UIElement element)
        {
            return;
        }

        element.PointerWheelChanged -= OnWheel;
        if (args.NewValue is true)
        {
            // Catch the wheel even after an inner scroller has marked it handled: a shelf
            // with its own (vertical-disabled) scroll viewer was swallowing it, so the
            // page stood still whenever the pointer happened to be over a row.
            element.AddHandler(UIElement.PointerWheelChangedEvent, new PointerEventHandler(OnWheel), true);
        }
        else
        {
            element.RemoveHandler(UIElement.PointerWheelChangedEvent, new PointerEventHandler(OnWheel));
        }
    }

    private static void OnWheel(object sender, PointerRoutedEventArgs args)
    {
        if (sender is not UIElement element)
        {
            return;
        }

        var point = args.GetCurrentPoint(element).Properties;
        // A horizontal tilt wheel belongs to the row itself.
        if (point.IsHorizontalMouseWheel || point.MouseWheelDelta == 0)
        {
            return;
        }

        if (FindPageScroller(element) is not { } page)
        {
            return;
        }

        args.Handled = true;
        var now = Environment.TickCount64;
        var state = Targets.GetOrCreateValue(page);
        if (now - state.At > IdleResetMs || state.Offset - page.VerticalOffset > 300)
        {
            state.Offset = page.VerticalOffset;
        }

        var target = Math.Clamp(
            state.Offset - point.MouseWheelDelta / 120.0 * WheelStep,
            0,
            page.ScrollableHeight);
        state.Offset = target;
        state.At = now;
        // Animated, like the page's own wheel scrolling; forcing instant jumps here was
        // what made the page stutter whenever the pointer crossed a shelf.
        page.ChangeView(null, target, null);
    }

    /// <summary>The page scroller: the second scroll viewer above the element (the first is the
    /// row's own).</summary>
    private static ScrollViewer? FindPageScroller(DependencyObject start)
    {
        ScrollViewer? own = null;
        for (var node = VisualTreeHelper.GetParent(start); node is not null; node = VisualTreeHelper.GetParent(node))
        {
            if (node is not ScrollViewer scroller) continue;
            if (own is null)
            {
                own = scroller;
            }
            else
            {
                return scroller;
            }
        }

        return null;
    }
}
