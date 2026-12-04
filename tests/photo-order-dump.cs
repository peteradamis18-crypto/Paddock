// Prints the gallery order for the folder given on the command line (one file name per line). Used by photo-order-test.ps1.
// With a second argument (the picture shown last) it prints "start=<n> found=<bool>" instead: where the gallery goes on (W9-C).
using System;
using System.Collections.Generic;
using System.IO;
using IRDash;
static class P
{
    static void Main(string[] a)
    {
        string dir = a[0], mine = Path.Combine(dir, "mine");
        List<string> files = new List<string>();
        foreach (string f in Directory.GetFiles(dir)) if (f.EndsWith(".jpg")) files.Add(f);
        if (Directory.Exists(mine)) files.AddRange(Directory.GetFiles(mine));
        List<string> order = GalOrder.Order(files, mine);
        if (a.Length > 1)
        {
            List<string> names = new List<string>();
            foreach (string f in order) names.Add(Path.GetFileName(f));
            bool found; int s = GalOrder.StartAfter(names, a[1] == "-" ? "" : a[1], out found);
            Console.WriteLine("start=" + s + " found=" + found);
            return;
        }
        foreach (string f in order) Console.WriteLine(Path.GetFileName(f));
    }
}
