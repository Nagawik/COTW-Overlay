using System;
using System.Diagnostics;
using System.IO;
using System.Reflection;
using System.Threading;

class Lanceur
{
    [STAThread]
    static void Main()
    {
        bool nouveau;
        Mutex m = new Mutex(true, "COTW_Overlay_Lanceur", out nouveau);
        if (!nouveau) return;

        string dossier = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "COTWOverlay");
        Directory.CreateDirectory(dossier);

        Assembly a = Assembly.GetExecutingAssembly();
        foreach (string nom in a.GetManifestResourceNames())
        {
            string rel = nom.Replace('/', Path.DirectorySeparatorChar);
            string cible = Path.Combine(dossier, rel);
            string rep = Path.GetDirectoryName(cible);
            if (!Directory.Exists(rep)) Directory.CreateDirectory(rep);
            using (Stream s = a.GetManifestResourceStream(nom))
            using (FileStream f = new FileStream(cible, FileMode.Create, FileAccess.Write))
            {
                s.CopyTo(f);
            }
        }

        Process p1 = Demarrer(dossier, "potentiel.ps1");
        Process p2 = Demarrer(dossier, "suivi.ps1");

        // on reste ouvert tant que l'overlay tourne : le mutex bloque ainsi un deuxieme lancement
        p1.WaitForExit();
        p2.WaitForExit();
        GC.KeepAlive(m);
    }

    static Process Demarrer(string dossier, string script)
    {
        ProcessStartInfo p = new ProcessStartInfo();
        p.FileName = "powershell.exe";
        p.Arguments = "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File \"" + Path.Combine(dossier, script) + "\"";
        p.WorkingDirectory = dossier;
        p.UseShellExecute = false;
        p.CreateNoWindow = true;
        return Process.Start(p);
    }
}
