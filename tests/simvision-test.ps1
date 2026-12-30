# Golden-PNG offline test for SimVision (src\simvision.cs):
# Verifies Windows.Media.Ocr + colour targeting directly against frozen golden 2026 iRacing bar fixtures in tests\fixtures\simvision\:
#   - fail-quitmain.png (3-row bar with "Request new car" + green "Advance to Qualifying" + right-end "Quit")
#   - last-restartrace-bar.png (grey "TOWING... 53" bar + center red "Quit Weekend" trap + right-end "Quit" + "Back" + "Next")
#   - skip-bar.png (2560x1440 Practice bar + green "Advance to Qualifying" + "Back" + right-end "Quit")
#   - ontrack-nobar.png (negative test: on-track screenshot with no top bar -> FindQuitTarget must return false)
# Pure offline test — safe to run even while iRacing is running (never touches live apps or windows).
$ErrorActionPreference = 'Stop'
$root  = Split-Path -Parent $PSScriptRoot
$fw    = "$env:WINDIR\Microsoft.NET\Framework64\v4.0.30319"
$winmd = "$env:WINDIR\System32\WinMetadata"
$csc   = "$fw\csc.exe"
$tmp   = Join-Path $env:TEMP ('simvision-test-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Force $tmp | Out-Null

$harness = @'
using System;
using System.Collections.Generic;
using System.Drawing;
using System.Drawing.Imaging;
using System.IO;
using IRDeck;

static class SimVisionRunner
{
    static int pass, fail;
    static void Check(string name, bool ok, string detail)
    {
        if (ok) { pass++; Console.WriteLine("  ok   " + name + " (" + detail + ")"); }
        else    { fail++; Console.WriteLine("  FAIL " + name + " -> " + detail); }
    }

    static bool InBox(Point p, int x0, int x1, int y0, int y1)
    {
        return p.X >= x0 && p.X <= x1 && p.Y >= y0 && p.Y <= y1;
    }

    static int Main(string[] args)
    {
        string root = args[0];
        string fixtures = Path.Combine(root, @"tests\fixtures\simvision");
        Rectangle sa1440 = new Rectangle(0, 0, 2560, 1440);

        // 1. fail-quitmain.png (3-row bar: Quit at bottom-right, Back at Row 2 left, green Advance at center-bottom)
        using (Bitmap bmp = (Bitmap)Image.FromFile(Path.Combine(fixtures, "fail-quitmain.png")))
        {
            Point q, b, n; string qh, bh, nh;
            bool qOk = SimVision.FindQuitTarget(bmp, sa1440, out q, out qh);
            Check("fail-quitmain Quit inside [2020..2068, 168..182]",
                qOk && InBox(q, 2020, 2068, 168, 182),
                "pt=" + q.X + "," + q.Y + " how=" + qh);

            bool bOk = SimVision.FindBackTarget(bmp, sa1440, out b, out bh);
            Check("fail-quitmain Back inside [992..1080, 94..106]",
                bOk && InBox(b, 992, 1080, 94, 106),
                "pt=" + b.X + "," + b.Y + " how=" + bh);

            bool nOk = SimVision.FindAdvanceOrNext(bmp, sa1440, out n, out nh);
            Check("fail-quitmain Advance on green button [1190..1370, 166..190]",
                nOk && InBox(n, 1190, 1370, 166, 190) && nh.Contains("advance"),
                "pt=" + n.X + "," + n.Y + " how=" + nh);
        }

        // 2. last-restartrace-bar.png (TOWING bar + center "Quit Weekend" trap + right Quit + Back + Next)
        using (Bitmap bmp = (Bitmap)Image.FromFile(Path.Combine(fixtures, "last-restartrace-bar.png")))
        {
            Point q, b, n; string qh, bh, nh;
            bool qOk = SimVision.FindQuitTarget(bmp, sa1440, out q, out qh);
            Check("last-restartrace-bar Quit ignores 'Quit Weekend' and lands inside [2020..2068, 168..182]",
                qOk && InBox(q, 2020, 2068, 168, 182),
                "pt=" + q.X + "," + q.Y + " how=" + qh);

            bool bOk = SimVision.FindBackTarget(bmp, sa1440, out b, out bh);
            Check("last-restartrace-bar Back inside [992..1080, 94..106]",
                bOk && InBox(b, 992, 1080, 94, 106),
                "pt=" + b.X + "," + b.Y + " how=" + bh);

            bool nOk = SimVision.FindAdvanceOrNext(bmp, sa1440, out n, out nh);
            Check("last-restartrace-bar Next inside [1495..1585, 90..112] (excludes timer digits)",
                nOk && InBox(n, 1495, 1585, 90, 112) && nh.Contains("next"),
                "pt=" + n.X + "," + n.Y + " how=" + nh);
        }

        // 3. skip-bar.png (Golden Practice bar + green Advance + Back + right Quit)
        using (Bitmap bmp = (Bitmap)Image.FromFile(Path.Combine(fixtures, "skip-bar.png")))
        {
            Point q, b, n; string qh, bh, nh;
            bool qOk = SimVision.FindQuitTarget(bmp, sa1440, out q, out qh);
            Check("skip-bar Quit inside [2020..2068, 168..182]",
                qOk && InBox(q, 2020, 2068, 168, 182),
                "pt=" + q.X + "," + q.Y + " how=" + qh);

            bool bOk = SimVision.FindBackTarget(bmp, sa1440, out b, out bh);
            Check("skip-bar Back inside [992..1080, 94..106]",
                bOk && InBox(b, 992, 1080, 94, 106),
                "pt=" + b.X + "," + b.Y + " how=" + bh);

            bool nOk = SimVision.FindAdvanceOrNext(bmp, sa1440, out n, out nh);
            Check("skip-bar Advance on green button [1190..1370, 166..190]",
                nOk && InBox(n, 1190, 1370, 166, 190) && nh.Contains("advance"),
                "pt=" + n.X + "," + n.Y + " how=" + nh);
        }

        // 4. Synthetic confirmation dialog OCR verification ("Yes, Quit")
        using (Bitmap dlg = new Bitmap(2560, 1440, PixelFormat.Format32bppArgb))
        using (Graphics g = Graphics.FromImage(dlg))
        {
            g.Clear(Color.FromArgb(20, 22, 26));
            g.FillRectangle(new SolidBrush(Color.FromArgb(32, 35, 42)), 980, 580, 600, 260);
            using (Font fTitle = new Font("Segoe UI", 22, FontStyle.Bold))
            using (Font fBtn = new Font("Segoe UI", 16, FontStyle.Bold))
            {
                g.DrawString("Quit Session?", fTitle, Brushes.White, 1020, 610);
                g.FillRectangle(new SolidBrush(Color.FromArgb(190, 42, 42)), 1380, 760, 160, 48);
                g.DrawString("Yes, Quit", fBtn, Brushes.White, 1405, 770);
                g.DrawString("Cancel", fBtn, Brushes.LightGray, 1260, 770);
            }
            Point cPt; string matched;
            bool cOk = SimVision.VerifyConfirmDialog(dlg, sa1440, out cPt, out matched);
            Check("VerifyConfirmDialog finds 'Yes'/'Quit' button [1380..1540, 760..808]",
                cOk && InBox(cPt, 1380, 1540, 760, 808) && (matched.Equals("Yes", StringComparison.OrdinalIgnoreCase) || matched.Equals("Quit", StringComparison.OrdinalIgnoreCase)),
                "pt=" + cPt.X + "," + cPt.Y + " word=" + matched);
        }

        // 5. Synthetic native-1440p 2-row bar (y=126) proving Tier 1 OCR "Quit" + Tier 2 anchor "Settings"+red both work
        using (Bitmap bar2 = new Bitmap(2560, 1440, PixelFormat.Format32bppArgb))
        using (Graphics g = Graphics.FromImage(bar2))
        {
            g.Clear(Color.FromArgb(26, 28, 34));
            using (Font f = new Font("Segoe UI", 14, FontStyle.Regular))
            {
                // Center trap "Quit Weekend" at x=1220, y=116
                g.DrawString("Quit Weekend", f, new SolidBrush(Color.FromArgb(210, 70, 70)), 1220, 116);
                // Right-end toolbar row at y=126
                g.DrawString("Garage", f, Brushes.LightGray, 1790, 116);
                g.DrawString("Settings", f, Brushes.LightGray, 1900, 116);
                g.DrawString("Quit", f, new SolidBrush(Color.FromArgb(215, 72, 72)), 2030, 116);
                // Back at Row 2 left
                g.DrawString("Back", f, Brushes.White, 1015, 90);
            }
            Point q2, b2; string qh2, bh2;
            bool q2Ok = SimVision.FindQuitTarget(bar2, sa1440, out q2, out qh2);
            Check("Native 1440p 2-row bar Tier 1 OCR Quit lands at [2020..2085, 112..140] (not 'Quit Weekend')",
                q2Ok && InBox(q2, 2020, 2085, 112, 140) && qh2 == "ocr-quit",
                "pt=" + q2.X + "," + q2.Y + " how=" + qh2);

            bool b2Ok = SimVision.FindBackTarget(bar2, sa1440, out b2, out bh2);
            Check("Native 1440p Back Tier 1 OCR lands at [992..1080, 88..112]",
                b2Ok && InBox(b2, 992, 1080, 88, 112) && bh2 == "ocr-back",
                "pt=" + b2.X + "," + b2.Y + " how=" + bh2);
        }

        // 6. Synthetic native-1440p muted-icon-only Quit (no "Quit" text) proving Tier 2 "Settings" anchor + red power icon scan
        using (Bitmap barMute = new Bitmap(2560, 1440, PixelFormat.Format32bppArgb))
        using (Graphics g = Graphics.FromImage(barMute))
        {
            g.Clear(Color.FromArgb(26, 28, 34));
            using (Font f = new Font("Segoe UI", 14, FontStyle.Regular))
            {
                g.DrawString("Garage", f, Brushes.LightGray, 1790, 164);
                g.DrawString("Settings", f, Brushes.LightGray, 1900, 164);
                // Muted red power icon circle only (no readable "Quit" letters) at x=2040, y=176
                g.DrawEllipse(new Pen(Color.FromArgb(165, 52, 52), 3), 2032, 168, 16, 16);
                g.DrawLine(new Pen(Color.FromArgb(165, 52, 52), 3), 2040, 165, 2040, 175);
            }
            Point qm; string qhm;
            bool qmOk = SimVision.FindQuitTarget(barMute, sa1440, out qm, out qhm);
            Check("Native 1440p muted Quit triggers Tier 2 anchor-settings-red inside [2020..2068, 166..186]",
                qmOk && InBox(qm, 2020, 2068, 166, 186) && qhm == "anchor-settings-red",
                "pt=" + qm.X + "," + qm.Y + " how=" + qhm);
        }

        // 7. Negative test: on-track no-bar screenshot (car on asphalt, no top bar) must return false for Quit
        using (Bitmap nobar = (Bitmap)Image.FromFile(Path.Combine(fixtures, "ontrack-nobar.png")))
        {
            Point qn; string qhn;
            bool qnOk = SimVision.FindQuitTarget(nobar, sa1440, out qn, out qhn);
            Check("ontrack-nobar FindQuitTarget returns false (never clicks asphalt when bar absent)",
                !qnOk,
                "ok=" + qnOk + " pt=" + qn.X + "," + qn.Y + " how=" + qhn);
        }

        Console.WriteLine(string.Format("SimVision tests: {0} passed, {1} failed", pass, fail));
        return fail == 0 ? 0 : 1;
    }
}
'@

Set-Content -Path (Join-Path $tmp 'Harness.cs') -Value $harness -Encoding UTF8
$exe = Join-Path $tmp 'simvision-test.exe'
$refs = @(
    '-r:System.dll', '-r:System.Core.dll', '-r:System.Drawing.dll',
    "-r:$fw\System.Runtime.dll", "-r:$fw\System.Runtime.WindowsRuntime.dll",
    "-r:$winmd\Windows.Foundation.winmd", "-r:$winmd\Windows.Globalization.winmd",
    "-r:$winmd\Windows.Graphics.winmd", "-r:$winmd\Windows.Media.winmd", "-r:$winmd\Windows.Storage.winmd"
)
& $csc -nologo -target:exe -optimize+ "-out:$exe" @refs (Join-Path $tmp 'Harness.cs') (Join-Path $root 'src\simvision.cs')
if ($LASTEXITCODE -ne 0) { Write-Host 'FAIL: simvision-test compile failed'; exit 1 }
& $exe $root
$rc = $LASTEXITCODE
Remove-Item -Recurse -Force $tmp -ErrorAction SilentlyContinue
exit $rc
