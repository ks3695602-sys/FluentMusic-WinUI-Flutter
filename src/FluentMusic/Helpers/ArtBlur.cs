using System;
using System.Collections.Concurrent;
using System.Net.Http;
using System.Runtime.InteropServices.WindowsRuntime;
using System.Threading;
using System.Threading.Tasks;
using FluentMusic.Core;
using Microsoft.UI.Xaml.Media.Imaging;
using Windows.Graphics.Imaging;
using Windows.Storage.Streams;

namespace FluentMusic.Helpers;

/// <summary>
/// The Now Playing backdrop: the cover downloaded, squeezed and stretched radially
/// with a gentle twist, then smoothed with a medium Gaussian blur and handed back as a
/// small SoftwareBitmapSource. The distortion pulls the artwork into soft concentric
/// colour bands (much less rotation than a hard vortex), and the blur is kept moderate
/// so those bands stay readable as a living, marbled backdrop instead of a flat wash.
/// Results are cached per artwork URL.
/// </summary>
public static class ArtBlur
{
    private const int Size = 256;
    private const double Sigma = 5.5;

    // The distortion applied before the blur. The radial S-curve first shrinks the
    // cover's heart and stretches it back out toward the rim; a light twirl then turns
    // the rings only a little; finally an angular smear averages closely spaced
    // rotations so the distortion flows like motion blur instead of a hard twist.
    private const double Squeeze = 0.45;
    private const double Twist = 0.75;
    private const double TwistPower = 1.6;
    private const double TwistReach = 0.95;
    private const double Smear = 2.4;
    private const int SmearSamples = 21;
    private const double Saturation = 1.22;

    private static readonly HttpClient Http = new() { Timeout = TimeSpan.FromSeconds(10) };
    private static readonly ConcurrentDictionary<string, byte[]> Cache = new();

    /// <summary>
    /// The distorted, softly blurred cover as an image source, built on the calling
    /// (UI) thread. Null when the artwork is missing or could not be read; cancelled
    /// work returns null.
    /// </summary>
    public static async Task<SoftwareBitmapSource?> BlurredAsync(Artwork? artwork, CancellationToken cancel = default)
    {
        if (artwork is null || cancel.IsCancellationRequested)
        {
            return null;
        }

        var url = artwork.Resized(640);
        var key = url.ToString();
        if (!Cache.TryGetValue(key, out var pixels))
        {
            pixels = await Task.Run(() => DecodeAndBlurAsync(url, cancel), cancel);
            if (pixels is null || cancel.IsCancellationRequested)
            {
                return null;
            }

            Cache[key] = pixels;
        }

        if (cancel.IsCancellationRequested)
        {
            return null;
        }

        using var bitmap = new SoftwareBitmap(BitmapPixelFormat.Bgra8, Size, Size, BitmapAlphaMode.Premultiplied);
        bitmap.CopyFromBuffer(pixels.AsBuffer());
        var source = new SoftwareBitmapSource();
        await source.SetBitmapAsync(bitmap);
        return source;
    }

    private static async Task<byte[]?> DecodeAndBlurAsync(Uri url, CancellationToken cancel)
    {
        try
        {
            if (cancel.IsCancellationRequested) return null;
            var bytes = await Http.GetByteArrayAsync(url, cancel);
            if (cancel.IsCancellationRequested) return null;

            using var stream = new InMemoryRandomAccessStream();
            await stream.WriteAsync(bytes.AsBuffer());
            stream.Seek(0);
            var decoder = await BitmapDecoder.CreateAsync(stream);
            if (cancel.IsCancellationRequested) return null;
            var pixels = (await decoder.GetPixelDataAsync(
                BitmapPixelFormat.Bgra8, BitmapAlphaMode.Ignore,
                new BitmapTransform
                {
                    ScaledWidth = Size,
                    ScaledHeight = Size,
                    InterpolationMode = BitmapInterpolationMode.Fant,
                },
                ExifOrientationMode.IgnoreExifOrientation, ColorManagementMode.DoNotColorManage)).DetachPixelData();
            if (cancel.IsCancellationRequested) return null;

            var swirled = Swirl(pixels, Size);
            if (cancel.IsCancellationRequested) return null;
            return Blur(swirled, Size, Size, Sigma);
        }
        catch (OperationCanceledException)
        {
            return null;
        }
        catch (Exception)
        {
            return null;
        }
    }

    /// <summary>
    /// Reshapes the square cover before it is blurred. Each destination pixel is pulled
    /// back to where it came from: first a radial squeeze that shrinks the middle of the
    /// artwork and stretches it back out toward the corners, then a light twirl that
    /// eases off with distance from the centre, and finally a short smear along the arc
    /// that averages a few nearby rotations so the bands flow into one another.
    /// </summary>
    private static float[] Swirl(byte[] source, int size)
    {
        var offsets = new double[SmearSamples];
        var weights = new double[SmearSamples];
        double weightSum = 0;
        for (var i = 0; i < SmearSamples; i++)
        {
            var t = i / (double)(SmearSamples - 1) - 0.5;
            offsets[i] = t;
            weights[i] = Math.Exp(-(t / 0.32) * (t / 0.32)) + 0.08;
            weightSum += weights[i];
        }

        var result = new float[size * size * 3];
        const double corner = 1.4142135623730951;
        for (var y = 0; y < size; y++)
        {
            for (var x = 0; x < size; x++)
            {
                // Destination pixel in [-1, 1], with the corners at radius 1.
                var px = (x + 0.5) / size * 2 - 1;
                var py = (y + 0.5) / size * 2 - 1;
                var r0 = Math.Sqrt(px * px + py * py) / corner;

                // Shrink then stretch: the S-shaped radial map has a steeper slope at
                // the centre (content shrinks) and a shallower slope at the rim
                // (content stretches), like a soft lens breathing over the cover.
                var t = Math.Clamp(r0, 0, 1);
                var mapped = (1 + Squeeze) * t - 3 * Squeeze * t * t + 2 * Squeeze * t * t * t;
                var factor = r0 > 1e-6 ? mapped / r0 : 1 + Squeeze;
                var u = px * factor;
                var v = py * factor;

                // A gentle twirl, strongest at the centre and gone by the corners.
                var falloff = Math.Clamp(1 - r0 / TwistReach, 0, 1);
                var angle = Twist * Math.Pow(falloff, TwistPower);
                var cos = Math.Cos(angle);
                var sin = Math.Sin(angle);
                var twirledU = u * cos - v * sin;
                var twirledV = u * sin + v * cos;

                // Smear along the arc so the rings read as flowing motion.
                var radius = Math.Sqrt(twirledU * twirledU + twirledV * twirledV);
                var theta = Math.Atan2(twirledV, twirledU);
                var spread = Smear * Math.Clamp(1 - 0.5 * r0, 0.12, 1);

                double b = 0, g = 0, r = 0;
                for (var i = 0; i < SmearSamples; i++)
                {
                    var a = theta + offsets[i] * spread;
                    var sx = (Math.Cos(a) * radius * 0.5 + 0.5) * (size - 1);
                    var sy = (Math.Sin(a) * radius * 0.5 + 0.5) * (size - 1);
                    Sample(source, size, sx, sy, out var sb, out var sg, out var sr);
                    var w = weights[i];
                    b += sb * w;
                    g += sg * w;
                    r += sr * w;
                }

                var target = (y * size + x) * 3;
                result[target] = (float)(b / weightSum);
                result[target + 1] = (float)(g / weightSum);
                result[target + 2] = (float)(r / weightSum);
            }
        }

        return result;
    }

    /// <summary>Bilinear tap into the BGRA cover, clamped to its edges.</summary>
    private static void Sample(byte[] source, int size, double x, double y, out float b, out float g, out float r)
    {
        x = Math.Clamp(x, 0, size - 1);
        y = Math.Clamp(y, 0, size - 1);
        var x0 = (int)x;
        var y0 = (int)y;
        var x1 = Math.Min(x0 + 1, size - 1);
        var y1 = Math.Min(y0 + 1, size - 1);
        var tx = x - x0;
        var ty = y - y0;

        var topLeft = (y0 * size + x0) * 4;
        var topRight = (y0 * size + x1) * 4;
        var bottomLeft = (y1 * size + x0) * 4;
        var bottomRight = (y1 * size + x1) * 4;
        var w00 = (float)((1 - tx) * (1 - ty));
        var w10 = (float)(tx * (1 - ty));
        var w01 = (float)((1 - tx) * ty);
        var w11 = (float)(tx * ty);

        b = source[topLeft] * w00 + source[topRight] * w10 + source[bottomLeft] * w01 + source[bottomRight] * w11;
        g = source[topLeft + 1] * w00 + source[topRight + 1] * w10 + source[bottomLeft + 1] * w01 + source[bottomRight + 1] * w11;
        r = source[topLeft + 2] * w00 + source[topRight + 2] * w10 + source[bottomLeft + 2] * w01 + source[bottomRight + 2] * w11;
    }

    /// <summary>Separable Gaussian blur with clamped edges, then a slight saturation lift.</summary>
    private static byte[] Blur(float[] source, int width, int height, double sigma)
    {
        var radius = (int)Math.Ceiling(sigma * 3);
        var kernel = new float[radius * 2 + 1];
        double sum = 0;
        for (var i = -radius; i <= radius; i++)
        {
            var weight = Math.Exp(-(i * i) / (2 * sigma * sigma));
            kernel[i + radius] = (float)weight;
            sum += weight;
        }

        for (var i = 0; i < kernel.Length; i++)
        {
            kernel[i] = (float)(kernel[i] / sum);
        }

        var horizontal = new float[source.Length];
        for (var y = 0; y < height; y++)
        {
            for (var x = 0; x < width; x++)
            {
                float b = 0, g = 0, r = 0;
                for (var k = -radius; k <= radius; k++)
                {
                    var sx = Math.Clamp(x + k, 0, width - 1);
                    var offset = (y * width + sx) * 3;
                    var w = kernel[k + radius];
                    b += source[offset] * w;
                    g += source[offset + 1] * w;
                    r += source[offset + 2] * w;
                }

                var target = (y * width + x) * 3;
                horizontal[target] = b;
                horizontal[target + 1] = g;
                horizontal[target + 2] = r;
            }
        }

        var result = new byte[source.Length / 3 * 4];
        for (var y = 0; y < height; y++)
        {
            for (var x = 0; x < width; x++)
            {
                float b = 0, g = 0, r = 0;
                for (var k = -radius; k <= radius; k++)
                {
                    var sy = Math.Clamp(y + k, 0, height - 1);
                    var offset = (sy * width + x) * 3;
                    var w = kernel[k + radius];
                    b += horizontal[offset] * w;
                    g += horizontal[offset + 1] * w;
                    r += horizontal[offset + 2] * w;
                }

                // A little extra saturation keeps the colours alive under the scrim.
                var lum = 0.2126 * r + 0.7152 * g + 0.0722 * b;
                r = (float)(lum + (r - lum) * Saturation);
                g = (float)(lum + (g - lum) * Saturation);
                b = (float)(lum + (b - lum) * Saturation);

                var target = (y * width + x) * 4;
                result[target] = Clamp(b);
                result[target + 1] = Clamp(g);
                result[target + 2] = Clamp(r);
                result[target + 3] = 255;
            }
        }

        return result;
    }

    private static byte Clamp(float value) => (byte)Math.Clamp((int)MathF.Round(value), 0, 255);
}
