// jouer.exe - point d entree unique du paquet Larp.
//
// Ne contient aucune logique de mise a jour : il lance JOUER.cmd, qui pose
// l installation au premier demarrage puis appelle update.ps1 avant chaque
// partie (moteur depuis les releases larp, scripts depuis le depot).
// Tout est garde dans le .cmd parce que c est le code deja eprouve ; cet
// executable n existe que pour donner une seule chose a cliquer.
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
    private const string Script = "JOUER.cmd";

    private static int Main(string[] args)
    {
        try { Console.Title = "Larp - GTA 6"; }
        catch { /* pas de console attachee : sans importance */ }

        string dossier;
        try
        {
            dossier = Path.GetDirectoryName(Assembly.GetExecutingAssembly().Location);
        }
        catch (Exception e)
        {
            return Stop("Impossible de trouver mon propre dossier.", e.Message);
        }

        if (string.IsNullOrEmpty(dossier))
            return Stop("Impossible de trouver mon propre dossier.", null);

        // Lance depuis l interieur du .zip ? Windows n en sort qu une partie,
        // dans un dossier temporaire qui sera efface : rien ne peut s y installer.
        if (DansLeZip(dossier))
            return Stop(
                "Ce fichier a ete lance depuis l interieur du .zip,",
                "ou depuis un dossier temporaire de Windows." + Environment.NewLine +
                Environment.NewLine +
                "   A faire :" + Environment.NewLine +
                "     1. clic droit sur Larp-Partage.zip  ->  \"Extraire tout...\"" + Environment.NewLine +
                "     2. choisis un dossier normal, par exemple  C:\\Larp" + Environment.NewLine +
                "        (pas OneDrive, pas le Bureau, pas Program Files)" + Environment.NewLine +
                "     3. ouvre C:\\Larp et lance jouer.exe depuis la");

        string script = Path.Combine(dossier, Script);
        if (!File.Exists(script))
            return Stop(
                Script + " est introuvable a cote de jouer.exe.",
                "Le paquet est incomplet : reextrais l archive en entier," + Environment.NewLine +
                "   sans deplacer jouer.exe hors de son dossier.");

        try
        {
            var psi = new ProcessStartInfo("cmd.exe", Arguments(script, args))
            {
                UseShellExecute = false,   // on garde la console : le .cmd y ecrit
                WorkingDirectory = dossier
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

    // cmd /c ""chemin"" arg1 arg2 : les guillemets doubles exterieurs sont ce
    // qui permet a cmd d accepter un chemin contenant des espaces.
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
            return tmp.Length > 0 &&
                   dossier.StartsWith(tmp, StringComparison.OrdinalIgnoreCase);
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
        try { Console.ReadKey(true); } catch { /* sans console : on sort */ }
        return 1;
    }
}
