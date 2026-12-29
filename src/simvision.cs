// Native Windows.Media.Ocr + colour vision for iRacing's 2026 sim session bar & confirm dialogs (src\simvision.cs).
// Handles both 2-row and 3-row 2026 bars (e.g. "Request new car" pushes Quit from y=126 to y=176 at 1440p),
// distinguishes right-side "Quit" from center "Quit Weekend", detects green "Advance" vs "Next",
// and isolates "Back" / "Next" away from timer digits and session pills.
// C# 5 only (Windows' csc.exe + WinRT .winmd references).
using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Drawing2D;
using System.Drawing.Imaging;
using System.IO;
using System.Runtime.InteropServices;
using System.Threading;
using Windows.Foundation;
using Windows.Globalization;
using Windows.Graphics.Imaging;
using Windows.Media.Ocr;
using Windows.Storage.Streams;
using Point = System.Drawing.Point;

namespace IRDeck
{
    public sealed class OcrWordHit
    {
        public string Text = "";
        public RectangleF Box;
    }

    static class SimVision
    {
        static readonly object ocrGate = new object();
        static OcrEngine ocrEngine;
        static bool ocrInitDone;

        static OcrEngine GetEngine()
        {
            lock (ocrGate)
            {
                if (!ocrInitDone)
                {
                    ocrInitDone = true;
                    try
                    {
                        Language lang = new Language("en-US");
                        if (OcrEngine.IsLanguageSupported(lang)) ocrEngine = OcrEngine.TryCreateFromLanguage(lang);
                    }
                    catch { }
                    if (ocrEngine == null)
                    {
                        try { ocrEngine = OcrEngine.TryCreateFromUserProfileLanguages(); } catch { }
                    }
                }
                return ocrEngine;
            }
        }

        public static Bitmap CaptureArea(Rectangle area)
        {
            Bitmap bmp = new Bitmap(area.Width, area.Height, PixelFormat.Format32bppArgb);
            using (Graphics g = Graphics.FromImage(bmp)) g.CopyFromScreen(area.X, area.Y, 0, 0, area.Size);
            return bmp;
        }

        static Rectangle ClampRoi(Bitmap bmp, Rectangle roi)
        {
            int x0 = Math.Max(0, roi.X);
            int y0 = Math.Max(0, roi.Y);
            int x1 = Math.Min(bmp.Width, roi.Right);
            int y1 = Math.Min(bmp.Height, roi.Bottom);
            if (x1 <= x0 || y1 <= y0) return Rectangle.Empty;
            return new Rectangle(x0, y0, x1 - x0, y1 - y0);
        }

        // 2x bicubic upscale (normalized to 2x of 1440p even for half-res captures) + mild luminance lift (no inversion, preserves coloured buttons).
        static Bitmap PrepareOcrBitmap(Bitmap bmp, Rectangle roi, int mult)
        {
            int w2 = roi.Width * mult, h2 = roi.Height * mult;
            Bitmap up = new Bitmap(w2, h2, PixelFormat.Format32bppArgb);
            using (Graphics g = Graphics.FromImage(up))
            {
                g.InterpolationMode = InterpolationMode.HighQualityBicubic;
                g.PixelOffsetMode = PixelOffsetMode.HighQuality;
                g.SmoothingMode = SmoothingMode.HighQuality;
                g.DrawImage(bmp, new Rectangle(0, 0, w2, h2), roi, GraphicsUnit.Pixel);
            }
            BitmapData d = up.LockBits(new Rectangle(0, 0, w2, h2), ImageLockMode.ReadWrite, PixelFormat.Format32bppArgb);
            try
            {
                int len = Math.Abs(d.Stride) * h2;
                byte[] px = new byte[len];
                Marshal.Copy(d.Scan0, px, 0, len);
                for (int y = 0; y < h2; y++)
                {
                    int row = y * d.Stride;
                    for (int x = 0; x < w2; x++)
                    {
                        int i = row + x * 4;
                        int b = px[i], gr = px[i + 1], r = px[i + 2];
                        // Subtle luminance boost (+8%) to lift muted toolbar labels without blooming thin glyph strokes
                        int nb = (b * 108) / 100; if (nb > 255) nb = 255;
                        int ng = (gr * 108) / 100; if (ng > 255) ng = 255;
                        int nr = (r * 108) / 100; if (nr > 255) nr = 255;
                        px[i] = (byte)nb;
                        px[i + 1] = (byte)ng;
                        px[i + 2] = (byte)nr;
                        px[i + 3] = 255;
                    }
                }
                Marshal.Copy(px, 0, d.Scan0, len);
            }
            finally { up.UnlockBits(d); }
            return up;
        }

        static T WaitOp<T>(IAsyncOperation<T> op)
        {
            if (op.Status == AsyncStatus.Started)
            {
                using (ManualResetEventSlim ev = new ManualResetEventSlim(false))
                {
                    op.Completed = delegate (IAsyncOperation<T> sender, AsyncStatus status) { ev.Set(); };
                    if (op.Status == AsyncStatus.Started) ev.Wait(4000);
                }
            }
            if (op.Status == AsyncStatus.Completed) return op.GetResults();
            throw new Exception("WinRT op failed: " + op.Status);
        }

        public static List<OcrWordHit> ReadWords(Bitmap bmp, Rectangle roi)
        {
            // Scale factor: 2x on native 1440p captures; 4x on half-res (720p) saved screenshots so small toolbar text is ~24px tall.
            int mult = (bmp != null && bmp.Height > 0 && bmp.Height <= 800) ? 4 : 2;
            return ReadWords(bmp, roi, mult);
        }

        static List<OcrWordHit> ReadWords(Bitmap bmp, Rectangle roi, int mult)
        {
            List<OcrWordHit> hits = new List<OcrWordHit>();
            if (bmp == null) return hits;
            Rectangle r = ClampRoi(bmp, roi);
            if (r.Width < 4 || r.Height < 4) return hits;
            OcrEngine engine = GetEngine();
            if (engine == null) return hits;

            try
            {
                byte[] bytes;
                using (Bitmap up = PrepareOcrBitmap(bmp, r, mult))
                using (MemoryStream ms = new MemoryStream())
                {
                    up.Save(ms, ImageFormat.Png);
                    bytes = ms.ToArray();
                }

                using (InMemoryRandomAccessStream ras = new InMemoryRandomAccessStream())
                {
                    DataWriter dw = new DataWriter(ras.GetOutputStreamAt(0));
                    dw.WriteBytes(bytes);
                    WaitOp<uint>(dw.StoreAsync());
                    dw.DetachStream();
                    ras.Seek(0);

                    BitmapDecoder dec = WaitOp<BitmapDecoder>(BitmapDecoder.CreateAsync(ras));
                    SoftwareBitmap sb = WaitOp<SoftwareBitmap>(dec.GetSoftwareBitmapAsync(BitmapPixelFormat.Bgra8, BitmapAlphaMode.Premultiplied));
                    using (sb)
                    {
                        OcrResult res = WaitOp<OcrResult>(engine.RecognizeAsync(sb));
                        if (res != null && res.Lines != null)
                        {
                            double invMult = 1.0 / mult;
                            for (int li = 0; li < res.Lines.Count; li++)
                            {
                                OcrLine line = res.Lines[li];
                                if (line.Words == null) continue;
                                for (int wi = 0; wi < line.Words.Count; wi++)
                                {
                                    OcrWord w = line.Words[wi];
                                    if (string.IsNullOrEmpty(w.Text)) continue;
                                    OcrWordHit h = new OcrWordHit();
                                    h.Text = w.Text;
                                    h.Box = new RectangleF(
                                        (float)(r.X + w.BoundingRect.X * invMult),
                                        (float)(r.Y + w.BoundingRect.Y * invMult),
                                        (float)(w.BoundingRect.Width * invMult),
                                        (float)(w.BoundingRect.Height * invMult));
                                    hits.Add(h);
                                }
                            }
                        }
                    }
                }
            }
            catch { }
            return hits;
        }

        static string CleanWord(string raw)
        {
            if (string.IsNullOrEmpty(raw)) return "";
            char[] buf = new char[raw.Length];
            int n = 0;
            for (int i = 0; i < raw.Length; i++)
            {
                char c = raw[i];
                if (char.IsLetterOrDigit(c)) buf[n++] = c;
            }
            return new string(buf, 0, n);
        }

        static bool WordMatches(string text, string[] words)
        {
            string clean = CleanWord(text);
            if (clean.Length == 0) return false;
            for (int i = 0; i < words.Length; i++)
            {
                if (string.Equals(clean, words[i], StringComparison.OrdinalIgnoreCase)) return true;
            }
            return false;
        }

        static bool PickWordFromHits(List<OcrWordHit> hits, string[] words, bool rightmost, float minX, float maxX, out RectangleF box, out string matched)
        {
            box = RectangleF.Empty;
            matched = "";
            bool found = false;
            for (int i = 0; i < hits.Count; i++)
            {
                OcrWordHit h = hits[i];
                float midX = h.Box.X + h.Box.Width / 2.0f;
                if (midX < minX || midX > maxX) continue;
                if (!WordMatches(h.Text, words)) continue;
                if (!found || (rightmost ? midX > (box.X + box.Width / 2.0f) : midX < (box.X + box.Width / 2.0f)))
                {
                    box = h.Box;
                    matched = CleanWord(h.Text);
                    found = true;
                }
            }
            return found;
        }

        public static bool FindToolbarWord(Bitmap bmp, Rectangle roi, string[] words, out RectangleF box, out string matched, bool rightmost = false, float minX = -1f, float maxX = float.MaxValue)
        {
            List<OcrWordHit> hits = ReadWords(bmp, roi);
            return PickWordFromHits(hits, words, rightmost, minX, maxX, out box, out matched);
        }

        // Convert sa-relative coordinate (in sa.Width x sa.Height space) to bmp pixel coordinate and back.
        static int ToBmpX(double saRelX, Rectangle sa, Bitmap bmp) { return (int)Math.Round(saRelX * bmp.Width / Math.Max(1.0, sa.Width)); }
        static int ToBmpY(double saRelY, Rectangle sa, Bitmap bmp) { return (int)Math.Round(saRelY * bmp.Height / Math.Max(1.0, sa.Height)); }
        static Point ToScreen(double bmpX, double bmpY, Rectangle sa, Bitmap bmp)
        {
            double sx = sa.Width / Math.Max(1.0, (double)bmp.Width);
            double sy = sa.Height / Math.Max(1.0, (double)bmp.Height);
            return new Point(sa.X + (int)Math.Round(bmpX * sx), sa.Y + (int)Math.Round(bmpY * sy));
        }

        // Locate the top-bar right-end "Quit" button across both 2-row and 3-row 2026 bars.
        // Tier 1: OCR full top bar (y = 0..260 scaled) for rightmost "Quit" strictly right of cx + 400 (never center "Quit Weekend").
        // Tier 2: Anchor on "Settings" or "Garage" on the same toolbar row for exact live rowY, then scan right of it in [rowY-22, rowY+22] for red icon/text.
        public static bool FindQuitTarget(Bitmap bmp, Rectangle sa, out Point target, out string how)
        {
            target = Point.Empty;
            how = "";
            if (bmp == null || sa.Width <= 0 || sa.Height <= 0) return false;
            double scale = sa.Height / 1440.0;
            double cx = sa.Width / 2.0;
            double sx = sa.Width / Math.Max(1.0, (double)bmp.Width);
            double sy = sa.Height / Math.Max(1.0, (double)bmp.Height);

            // Crop right half of the top bar (x >= cx + 350, y = 0..260 scaled): strictly excludes center "Quit Weekend"
            // AND keeps OCR strip narrow so Windows.Media.Ocr never downsamples wide images.
            int rightStartBmpX = ToBmpX(cx + 350 * scale, sa, bmp);
            Rectangle rightBarBmp = ClampRoi(bmp, new Rectangle(rightStartBmpX, 0, bmp.Width - rightStartBmpX, ToBmpY(260 * scale, sa, bmp)));
            List<OcrWordHit> hits = ReadWords(bmp, rightBarBmp);

            // Tier 1: Direct OCR for rightmost "Quit" strictly at x > cx + 400 (excludes center "Quit Weekend")
            float minQuitBmpX = (float)ToBmpX(cx + 400 * scale, sa, bmp);
            RectangleF qBox; string qWord;
            if (PickWordFromHits(hits, new[] { "Quit" }, true, minQuitBmpX, bmp.Width, out qBox, out qWord))
            {
                target = ToScreen(qBox.X + qBox.Width / 2.0, qBox.Y + qBox.Height / 2.0, sa, bmp);
                how = "ocr-quit";
                return true;
            }

            // Tier 2: Anchor on "Settings" or "Garage" on the same toolbar row to lock exact live rowY (126 vs 176),
            // then scan right of the anchor in [rowY - 22, rowY + 22] for red power icon/text (R > 125 && R - max(G,B) > 45).
            float minAnchorBmpX = (float)ToBmpX(cx + 350 * scale, sa, bmp);
            RectangleF aBox; string aWord;
            bool hasAnchor = PickWordFromHits(hits, new[] { "Settings" }, true, minAnchorBmpX, bmp.Width, out aBox, out aWord);
            if (!hasAnchor) hasAnchor = PickWordFromHits(hits, new[] { "Garage" }, true, minAnchorBmpX, bmp.Width, out aBox, out aWord);

            if (hasAnchor)
            {
                double rowY = (aBox.Y + aBox.Height / 2.0) * sy;
                double scanLeftSa = aBox.Right * sx + (string.Equals(aWord, "Garage", StringComparison.OrdinalIgnoreCase) ? 100 * scale : 4 * scale);
                double scanRightSa = Math.Min(sa.Width, scanLeftSa + 280 * scale);
                Rectangle redRoi = ClampRoi(bmp, new Rectangle(
                    ToBmpX(scanLeftSa, sa, bmp),
                    ToBmpY(rowY - 22 * scale, sa, bmp),
                    Math.Max(1, ToBmpX(scanRightSa - scanLeftSa, sa, bmp)),
                    Math.Max(1, ToBmpY(44 * scale, sa, bmp))));

                Point redPt;
                if (ScanRedCluster(bmp, redRoi, sa, out redPt))
                {
                    target = redPt;
                    how = "anchor-" + aWord.ToLowerInvariant() + "-red";
                    return true;
                }
            }

            // Tier 3: Bounded right-end red scan (bottom-most toolbar row) if OCR returned no anchor
            Rectangle fallbackRoi = ClampRoi(bmp, new Rectangle(
                ToBmpX(cx + 680 * scale, sa, bmp),
                ToBmpY(115 * scale, sa, bmp),
                Math.Max(1, ToBmpX(160 * scale, sa, bmp)),
                Math.Max(1, ToBmpY(110 * scale, sa, bmp))));
            Point fbPt;
            if (ScanRedClusterBottomRow(bmp, fallbackRoi, sa, scale, out fbPt))
            {
                target = fbPt;
                how = "fallback-red";
                return true;
            }
            return false;
        }

        static bool ScanRedCluster(Bitmap bmp, Rectangle roi, Rectangle sa, out Point screenPt)
        {
            screenPt = Point.Empty;
            if (roi.Width < 2 || roi.Height < 2) return false;
            double sx = sa.Width / Math.Max(1.0, (double)bmp.Width);
            double sy = sa.Height / Math.Max(1.0, (double)bmp.Height);
            long sumX = 0, sumY = 0; int n = 0;
            for (int y = roi.Y; y < roi.Bottom; y++)
            {
                for (int x = roi.X; x < roi.Right; x++)
                {
                    Color c = bmp.GetPixel(x, y);
                    int mx = Math.Max(c.G, c.B);
                    if (c.R > 125 && c.R - mx > 45) { sumX += x; sumY += y; n++; }
                }
            }
            // Scale pixel count to 1440p equivalent so both 1280x720 and 2560x1440 work consistently
            double eqPixels = n * sx * sy;
            if (n >= 6 && eqPixels >= 24)
            {
                screenPt = ToScreen((double)sumX / n, (double)sumY / n, sa, bmp);
                return true;
            }
            return false;
        }

        static bool ScanRedClusterBottomRow(Bitmap bmp, Rectangle roi, Rectangle sa, double scale, out Point screenPt)
        {
            screenPt = Point.Empty;
            if (roi.Width < 2 || roi.Height < 2) return false;
            // Find the lowest y row that has red pixels (ignores car preview thumbnail above the toolbar)
            int maxRedY = -1;
            for (int y = roi.Bottom - 1; y >= roi.Y; y--)
            {
                int rowRed = 0;
                for (int x = roi.X; x < roi.Right; x++)
                {
                    Color c = bmp.GetPixel(x, y);
                    if (c.R > 125 && c.R - Math.Max(c.G, c.B) > 45) rowRed++;
                }
                if (rowRed >= 2) { maxRedY = y; break; }
            }
            if (maxRedY < 0) return false;
            int bandH = Math.Max(6, ToBmpY(28 * scale, sa, bmp));
            Rectangle band = ClampRoi(bmp, new Rectangle(roi.X, maxRedY - bandH, roi.Width, bandH + 4));
            return ScanRedCluster(bmp, band, sa, out screenPt);
        }

        // Locate "Advance" (2026 green center-bottom button) OR "Next" (Row 2 right).
        public static bool FindAdvanceOrNext(Bitmap bmp, Rectangle sa, out Point target, out string how)
        {
            target = Point.Empty;
            how = "";
            if (bmp == null || sa.Width <= 0 || sa.Height <= 0) return false;
            double scale = sa.Height / 1440.0;
            double cx = sa.Width / 2.0;
            double sx = sa.Width / Math.Max(1.0, (double)bmp.Width);
            double sy = sa.Height / Math.Max(1.0, (double)bmp.Height);

            // 1. Check center-bottom toolbar strip for 2026 green "Advance" (G - max(R,B) > 35, eq n >= 40 OR OCR "Advance")
            Rectangle advRoi = ClampRoi(bmp, new Rectangle(
                ToBmpX(cx - 240 * scale, sa, bmp),
                ToBmpY(115 * scale, sa, bmp),
                Math.Max(1, ToBmpX(480 * scale, sa, bmp)),
                Math.Max(1, ToBmpY(125 * scale, sa, bmp))));
            if (advRoi.Width >= 4 && advRoi.Height >= 4)
            {
                long gsx = 0, gsy = 0; int gn = 0;
                for (int y = advRoi.Y; y < advRoi.Bottom; y++)
                {
                    for (int x = advRoi.X; x < advRoi.Right; x++)
                    {
                        Color c = bmp.GetPixel(x, y);
                        int mx = Math.Max(c.R, c.B);
                        if (c.G > 80 && c.G - mx > 35) { gsx += x; gsy += y; gn++; }
                    }
                }
                if (gn >= 10 && gn * sx * sy >= 40)
                {
                    target = ToScreen((double)gsx / gn, (double)gsy / gn, sa, bmp);
                    how = "green-advance";
                    return true;
                }
                RectangleF aBox; string aWord;
                if (FindToolbarWord(bmp, advRoi, new[] { "Advance" }, out aBox, out aWord, false))
                {
                    target = ToScreen(aBox.X + aBox.Width / 2.0, aBox.Y + aBox.Height / 2.0, sa, bmp);
                    how = "ocr-advance";
                    return true;
                }
            }

            // 2. Otherwise OCR Row 2 right band for "Next"
            Rectangle nextOcrRoi = ClampRoi(bmp, new Rectangle(
                ToBmpX(cx + 150 * scale, sa, bmp),
                ToBmpY(72 * scale, sa, bmp),
                Math.Max(1, ToBmpX(230 * scale, sa, bmp)),
                Math.Max(1, ToBmpY(58 * scale, sa, bmp))));
            RectangleF nBox; string nWord;
            if (FindToolbarWord(bmp, nextOcrRoi, new[] { "Next" }, out nBox, out nWord, true))
            {
                target = ToScreen(nBox.X + nBox.Width / 2.0, nBox.Y + nBox.Height / 2.0, sa, bmp);
                how = "ocr-next";
                return true;
            }

            // 3. Fallback: isolated 2026 dx = +260 band (strictly right of timer digits)
            Rectangle nextBand = ClampRoi(bmp, new Rectangle(
                ToBmpX(cx + 215 * scale, sa, bmp),
                ToBmpY(84 * scale, sa, bmp),
                Math.Max(1, ToBmpX(100 * scale, sa, bmp)),
                Math.Max(1, ToBmpY(32 * scale, sa, bmp))));
            Point cPt;
            if (BrightWhiteCentroid(bmp, nextBand, sa, out cPt))
            {
                target = cPt;
                how = "band-next";
                return true;
            }

            target = new Point(sa.X + (int)Math.Round(cx + 260 * scale), sa.Y + (int)Math.Round(99 * scale));
            how = "fixed-next";
            return true;
        }

        // Locate "Back" (Row 2 left, excluding "PRACTICE"/"RACE" pill).
        public static bool FindBackTarget(Bitmap bmp, Rectangle sa, out Point target, out string how)
        {
            target = Point.Empty;
            how = "";
            if (bmp == null || sa.Width <= 0 || sa.Height <= 0) return false;
            double scale = sa.Height / 1440.0;
            double cx = sa.Width / 2.0;

            // 1. OCR Row 2 left band for "Back"
            Rectangle backOcrRoi = ClampRoi(bmp, new Rectangle(
                ToBmpX(cx - 380 * scale, sa, bmp),
                ToBmpY(72 * scale, sa, bmp),
                Math.Max(1, ToBmpX(220 * scale, sa, bmp)),
                Math.Max(1, ToBmpY(58 * scale, sa, bmp))));
            RectangleF bBox; string bWord;
            if (FindToolbarWord(bmp, backOcrRoi, new[] { "Back" }, out bBox, out bWord, false))
            {
                target = ToScreen(bBox.X + bBox.Width / 2.0, bBox.Y + bBox.Height / 2.0, sa, bmp);
                how = "ocr-back";
                return true;
            }

            // 2. Fallback: isolated 2026 dx = -248 band (strictly left of PRACTICE / RACE pill)
            Rectangle backBand = ClampRoi(bmp, new Rectangle(
                ToBmpX(cx - 295 * scale, sa, bmp),
                ToBmpY(84 * scale, sa, bmp),
                Math.Max(1, ToBmpX(92 * scale, sa, bmp)),
                Math.Max(1, ToBmpY(32 * scale, sa, bmp))));
            Point cPt;
            if (BrightWhiteCentroid(bmp, backBand, sa, out cPt))
            {
                target = cPt;
                how = "band-back";
                return true;
            }

            target = new Point(sa.X + (int)Math.Round(cx - 248 * scale), sa.Y + (int)Math.Round(99 * scale));
            how = "fixed-back";
            return true;
        }

        static bool BrightWhiteCentroid(Bitmap bmp, Rectangle roi, Rectangle sa, out Point screenPt)
        {
            screenPt = Point.Empty;
            if (roi.Width < 2 || roi.Height < 2) return false;
            double sx = sa.Width / Math.Max(1.0, (double)bmp.Width);
            double sy = sa.Height / Math.Max(1.0, (double)bmp.Height);
            long sumX = 0, sumY = 0; int n = 0;
            for (int y = roi.Y; y < roi.Bottom; y++)
            {
                for (int x = roi.X; x < roi.Right; x++)
                {
                    Color c = bmp.GetPixel(x, y);
                    int hi = Math.Max(c.R, Math.Max(c.G, c.B)), lo = Math.Min(c.R, Math.Min(c.G, c.B));
                    if (lo > 170 && hi - lo < 38) { sumX += x; sumY += y; n++; }
                }
            }
            double eqPixels = n * sx * sy;
            if (n >= 6 && eqPixels >= 18 && eqPixels <= 2200)
            {
                screenPt = ToScreen((double)sumX / n, (double)sumY / n, sa, bmp);
                return true;
            }
            return false;
        }

        // OCR-verify a center confirmation dialog ("Yes", "Quit", "Confirm").
        public static bool VerifyConfirmDialog(Bitmap bmp, Rectangle sa, out Point btnTarget, out string matched)
        {
            btnTarget = Point.Empty;
            matched = "";
            if (bmp == null || sa.Width <= 0 || sa.Height <= 0) return false;
            double scale = sa.Height / 1440.0;
            double cx = sa.Width / 2.0, cy = sa.Height / 2.0;
            Rectangle dlgRoi = ClampRoi(bmp, new Rectangle(
                ToBmpX(cx - 330 * scale, sa, bmp),
                ToBmpY(cy - 140 * scale, sa, bmp),
                Math.Max(1, ToBmpX(660 * scale, sa, bmp)),
                Math.Max(1, ToBmpY(360 * scale, sa, bmp))));
            List<OcrWordHit> hits = ReadWords(bmp, dlgRoi);
            // Look for "Yes" or "Quit" in the lower half of the dialog (the confirm button row, not the title)
            float lowerMinY = (float)ToBmpY(cy - 10 * scale, sa, bmp);
            List<OcrWordHit> lowerHits = new List<OcrWordHit>();
            for (int i = 0; i < hits.Count; i++)
            {
                if (hits[i].Box.Y + hits[i].Box.Height / 2.0f >= lowerMinY) lowerHits.Add(hits[i]);
            }
            RectangleF box;
            if (PickWordFromHits(lowerHits, new[] { "Yes", "Quit" }, true, -1f, float.MaxValue, out box, out matched))
            {
                btnTarget = ToScreen(box.X + box.Width / 2.0, box.Y + box.Height / 2.0, sa, bmp);
                return true;
            }
            return false;
        }
    }
}
