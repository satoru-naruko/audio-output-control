# Generates AudioOutputControl/Assets/app.ico (multi-resolution speaker icon)
# and macos/Resources/AppIcon.png (1024px master for the macOS .icns).
# Requires Windows PowerShell (System.Drawing). Run from the repository root:
#   powershell -ExecutionPolicy Bypass -File tools\generate-icon.ps1

$ErrorActionPreference = 'Stop'

$repoRoot = Split-Path -Parent $PSScriptRoot
$outPath = Join-Path $repoRoot 'AudioOutputControl\Assets\app.ico'
$outDir = Split-Path -Parent $outPath
if (-not (Test-Path $outDir)) { New-Item -ItemType Directory -Force $outDir | Out-Null }

Add-Type -AssemblyName System.Drawing

$source = @'
using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.IO;

public static class IconBuilder
{
    // Draws the app icon at the given size: rounded-square indigo gradient
    // background with a white speaker and sound waves.
    public static Bitmap Render(int size)
    {
        var bmp = new Bitmap(size, size, PixelFormat.Format32bppArgb);
        using (var g = Graphics.FromImage(bmp))
        {
            g.SmoothingMode = SmoothingMode.AntiAlias;
            g.PixelOffsetMode = PixelOffsetMode.HighQuality;
            g.Clear(Color.Transparent);

            float s = size;
            float radius = s * 0.22f;
            var rect = new RectangleF(0, 0, s, s);

            using (var path = RoundedRect(rect, radius))
            using (var brush = new LinearGradientBrush(rect,
                Color.FromArgb(255, 76, 110, 245),   // #4C6EF5
                Color.FromArgb(255, 121, 80, 242),   // #7950F2
                LinearGradientMode.ForwardDiagonal))
            {
                g.FillPath(brush, path);
            }

            // Speaker body: box + horn (single polygon), centered left of middle.
            float cx = s * 0.40f, cy = s * 0.50f;
            float boxW = s * 0.14f, boxH = s * 0.24f;
            float hornW = s * 0.16f, hornH = s * 0.52f;
            var speaker = new PointF[]
            {
                new PointF(cx - boxW,        cy - boxH / 2),
                new PointF(cx,               cy - boxH / 2),
                new PointF(cx + hornW,       cy - hornH / 2),
                new PointF(cx + hornW,       cy + hornH / 2),
                new PointF(cx,               cy + boxH / 2),
                new PointF(cx - boxW,        cy + boxH / 2),
            };
            using (var white = new SolidBrush(Color.White))
            using (var pen = new Pen(Color.White, Math.Max(1f, s * 0.045f)))
            {
                pen.LineJoin = LineJoin.Round;
                using (var sp = new GraphicsPath())
                {
                    sp.AddPolygon(speaker);
                    g.FillPath(white, sp);
                    g.DrawPath(pen, sp);
                }

                // Sound waves: two arcs to the right of the speaker.
                using (var wavePen = new Pen(Color.White, Math.Max(1f, s * 0.06f)))
                {
                    wavePen.StartCap = LineCap.Round;
                    wavePen.EndCap = LineCap.Round;
                    float wx = cx + hornW * 0.55f;
                    float r1 = s * 0.16f, r2 = s * 0.27f;
                    g.DrawArc(wavePen, wx - r1, cy - r1, r1 * 2, r1 * 2, -42, 84);
                    g.DrawArc(wavePen, wx - r2, cy - r2, r2 * 2, r2 * 2, -42, 84);
                }
            }
        }
        return bmp;
    }

    private static GraphicsPath RoundedRect(RectangleF r, float radius)
    {
        float d = radius * 2;
        var path = new GraphicsPath();
        path.AddArc(r.X, r.Y, d, d, 180, 90);
        path.AddArc(r.Right - d, r.Y, d, d, 270, 90);
        path.AddArc(r.Right - d, r.Bottom - d, d, d, 0, 90);
        path.AddArc(r.X, r.Bottom - d, d, d, 90, 90);
        path.CloseFigure();
        return path;
    }

    // Packs bitmaps into a .ico file. Sizes < 256 are stored as classic
    // 32bpp DIBs (broadest compatibility, incl. NotifyIcon); 256 as PNG.
    public static void WriteIco(string path, int[] sizes)
    {
        var images = new List<byte[]>();
        foreach (int size in sizes)
        {
            using (var bmp = Render(size))
            {
                images.Add(size >= 256 ? EncodePng(bmp) : EncodeDib(bmp));
            }
        }

        using (var fs = new FileStream(path, FileMode.Create))
        using (var w = new BinaryWriter(fs))
        {
            w.Write((ushort)0); w.Write((ushort)1); w.Write((ushort)sizes.Length);
            int offset = 6 + 16 * sizes.Length;
            for (int i = 0; i < sizes.Length; i++)
            {
                int size = sizes[i];
                w.Write((byte)(size >= 256 ? 0 : size));
                w.Write((byte)(size >= 256 ? 0 : size));
                w.Write((byte)0);   // colors in palette
                w.Write((byte)0);   // reserved
                w.Write((ushort)1); // planes
                w.Write((ushort)32);
                w.Write(images[i].Length);
                w.Write(offset);
                offset += images[i].Length;
            }
            foreach (var img in images) w.Write(img);
        }
    }

    // macOS icon master: the artwork drawn at `artSize` and centered on a
    // transparent `canvas` (Apple's icon grid leaves a margin around the shape).
    public static void WritePaddedPng(string path, int canvas, int artSize)
    {
        using (var art = Render(artSize))
        using (var bmp = new Bitmap(canvas, canvas, PixelFormat.Format32bppArgb))
        {
            using (var g = Graphics.FromImage(bmp))
            {
                g.Clear(Color.Transparent);
                int offset = (canvas - artSize) / 2;
                g.DrawImageUnscaled(art, offset, offset);
            }
            bmp.Save(path, ImageFormat.Png);
        }
    }

    private static byte[] EncodePng(Bitmap bmp)
    {
        using (var ms = new MemoryStream())
        {
            bmp.Save(ms, ImageFormat.Png);
            return ms.ToArray();
        }
    }

    private static byte[] EncodeDib(Bitmap bmp)
    {
        int w = bmp.Width, h = bmp.Height;
        int maskStride = ((w + 31) / 32) * 4;
        using (var ms = new MemoryStream())
        using (var bw = new BinaryWriter(ms))
        {
            bw.Write(40); bw.Write(w); bw.Write(h * 2);
            bw.Write((ushort)1); bw.Write((ushort)32);
            bw.Write(0); bw.Write(w * h * 4 + maskStride * h);
            bw.Write(0); bw.Write(0); bw.Write(0); bw.Write(0);

            // XOR image, bottom-up BGRA
            for (int y = h - 1; y >= 0; y--)
                for (int x = 0; x < w; x++)
                    bw.Write(bmp.GetPixel(x, y).ToArgb());

            // AND mask (all zero: alpha channel drives transparency)
            var maskRow = new byte[maskStride];
            for (int y = 0; y < h; y++) bw.Write(maskRow);

            return ms.ToArray();
        }
    }
}
'@
Add-Type -TypeDefinition $source -ReferencedAssemblies System.Drawing

[IconBuilder]::WriteIco($outPath, @(16, 24, 32, 48, 64, 256))
Write-Host "Icon written to $outPath"

$macPngPath = Join-Path $repoRoot 'macos\Resources\AppIcon.png'
$macDir = Split-Path -Parent $macPngPath
if (-not (Test-Path $macDir)) { New-Item -ItemType Directory -Force $macDir | Out-Null }
[IconBuilder]::WritePaddedPng($macPngPath, 1024, 824)
Write-Host "macOS icon master written to $macPngPath"
