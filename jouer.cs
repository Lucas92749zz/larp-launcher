// jouer.exe - le seul fichier a lancer du paquet Larp.
//
// Disposition attendue :
//     <dossier>\jouer.exe
//     <dossier>\larp\JOUER.cmd   + install.ps1, update.ps1, bin\, data\, ...
//
// jouer.exe ne contient aucune logique de mise a jour : il lance JOUER.cmd,
// qui pose l installation au premier demarrage puis appelle update.ps1 avant
// chaque partie (moteur depuis les releases larp, scripts depuis le depot).
// Tout reste dans le .cmd parce que c est le code deja eprouve ; cet
// executable n existe que pour donner une seule chose a cliquer.
//
// Les scripts resolvent leur racine depuis leur propre emplacement (%~dp0,
// $PSScriptRoot), donc descendre d un cran ne change rien pour eux : data\,
// cache\ et bin\ vivent simplement dans larp\.
//
// Si on deplace jouer.exe hors du dossier, il retrouve l installation grace
// au chemin note dans %LOCALAPPDATA%\larp-launcher\emplacement.txt, ecrit a
// chaque lancement reussi.
//
// Compilation :
//   C:\Windows\Microsoft.NET\Framework64\v4.0.30319\csc.exe ^
//     /nologo /target:exe /platform:anycpu /optimize+ ^
//     /out:jouer.exe jouer.cs
//
// Messages sans accents : la console Windows est en codepage 850/437.

using System;
using System.Diagnostics;
using System.IO;
using System.Reflection;
using System.Text;

internal static class Jouer
{
    private const string SousDossier = "larp";
    private const string Script      = "JOUER.cmd";

    private static int Main(string[] args)
    {
        try { Console.Title = "Larp - GTA 6"; } catch { }

        string ici = DossierDeLExe();
        if (ici == null)
            return Stop("Impossible de trouver mon propre dossier.", null);

        // 1. le cas normal : larp\JOUER.cmd juste a cote
        string racine = Path.Combine(ici, SousDossier);
        bool deplace = false;

        if (!File.Exists(Path.Combine(racine, Script)))
        {
            // 2. jouer.exe a ete deplace : on relit ou etait l installation
            racine = RacineMemorisee();
            deplace = true;

            if (racine == null || !File.Exists(Path.Combine(racine, Script)))
            {
                if (DansLeZip(ici))
                    return Stop(
                        "Ce fichier a ete lance depuis l interieur du .zip,",
                        "ou depuis un dossier temporaire de Windows." + Environment.NewLine +
                        Environment.NewLine +
                        "   A faire :" + Environment.NewLine +
                        "     1. clic droit sur Larp-Partage.zip  ->  \"Extraire tout...\"" + Environment.NewLine +
                        "     2. choisis un dossier normal, par exemple  C:\\Larp" + Environment.NewLine +
                        "        (pas OneDrive, pas le Bureau, pas Program Files)" + Environment.NewLine +
                        "     3. ouvre C:\\Larp et lance jouer.exe depuis la");

                return Stop(
                    "Le dossier \"" + SousDossier + "\" est introuvable.",
                    "jouer.exe doit etre a cote du dossier \"" + SousDossier + "\"." + Environment.NewLine +
                    Environment.NewLine +
                    "   Si tu as deplace jouer.exe tout seul, remets-le a cote" + Environment.NewLine +
                    "   du dossier \"" + SousDossier + "\" et relance-le une fois :" + Environment.NewLine +
                    "   ensuite tu pourras le remettre ou tu veux.");
            }
        }

        if (deplace)
        {
            Console.WriteLine();
            Console.WriteLine("   jouer.exe tourne hors de son dossier.");
            Console.WriteLine("   Installation utilisee : " + racine);
        }
        else
        {
            MemoriserRacine(racine);
        }

        try
        {
            var psi = new ProcessStartInfo("cmd.exe", Arguments(Path.Combine(racine, Script), args))
            {
                UseShellExecute  = false,   // on garde la console : le .cmd y ecrit
                WorkingDirectory = racine
            };
            using (Process p = Process.Start(psi))
            {
                p.WaitForExit();
                return p.ExitCode;
            }
        }
        catch (Exception e)
        {
            return Stop("Le lancement de " + Script + " a echoue.", e.Message);
        }
    }

    private static string DossierDeLExe()
    {
        try
        {
            string d = Path.GetDirectoryName(Assembly.GetExecutingAssembly().Location);
            return string.IsNullOrEmpty(d) ? null : d;
        }
        catch { return null; }
    }

    private static string FichierMemoire()
    {
        string b = Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData);
        return Path.Combine(Path.Combine(b, "larp-launcher"), "emplacement.txt");
    }

    private static void MemoriserRacine(string racine)
    {
        try
        {
            string f = FichierMemoire();
            Directory.CreateDirectory(Path.GetDirectoryName(f));
            File.WriteAllText(f, racine);
        }
        catch { /* pas grave : seul le cas "exe deplace" en patit */ }
    }

    private static string RacineMemorisee()
    {
        try
        {
            string f = FichierMemoire();
            if (!File.Exists(f)) return null;
            string r = File.ReadAllText(f).Trim();
            return r.Length == 0 ? null : r;
        }
        catch { return null; }
    }

    // cmd /c ""chemin"" arg1 : les guillemets doubles exterieurs sont ce qui
    // permet a cmd d accepter un chemin contenant des espaces.
    private static string Arguments(string script, string[] args)
    {
        var sb = new StringBuilder();
        sb.Append("/c \"\"").Append(script).Append('"');
        foreach (string a in args) sb.Append(" \"").Append(a).Append('"');
        sb.Append('"');
        return sb.ToString();
    }

    private static bool DansLeZip(string dossier)
    {
        if (dossier.IndexOf("\\AppData\\Local\\Temp\\", StringComparison.OrdinalIgnoreCase) >= 0)
            return true;
        try
        {
            string tmp = Path.GetTempPath().TrimEnd('\\');
            return tmp.Length > 0 && dossier.StartsWith(tmp, StringComparison.OrdinalIgnoreCase);
        }
        catch { return false; }
    }

    private static int Stop(string titre, string detail)
    {
        Console.WriteLine();
        Console.WriteLine("   " + titre);
        if (!string.IsNullOrEmpty(detail))
        {
            Console.WriteLine();
            Console.WriteLine("   " + detail);
        }
        Console.WriteLine();
        Console.WriteLine("   Appuie sur une touche pour fermer.");
        try { Console.ReadKey(true); } catch { }
        return 1;
    }
}
