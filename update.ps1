#Requires -Version 5.1
<#
    Mises a jour automatiques, appelees par JOUER.cmd avant chaque partie.

    1. Le MOTEUR (bin\larp.exe + ses shaders) depuis les releases officielles
       du projet : github.com/larpcity/larp
       Le zip telecharge est garde dans downloads\ : s il est deja la et que
       son empreinte est bonne, il n est pas retelecharge.

    2. Les SCRIPTS de ce paquet (JOUER.cmd, install.ps1, ce fichier, le
       LISEZ-MOI) depuis l adresse ecrite dans scripts-url.txt, si ce fichier
       existe. Les fichiers recus sont poses dans .scripts-new et c est
       JOUER.cmd qui les installe au demarrage suivant : on ne remplace pas
       un script pendant qu il tourne.

    Rien ne bloque jamais le jeu : toute erreur est signalee puis ignoree.
    Pour tout desactiver : un fichier vide no-update.txt a cote de JOUER.cmd,
    ou LARP_NO_UPDATE=1.
#>
param(
    [string]$Root,
    [switch]$Force
)

$ErrorActionPreference = 'Stop'
if (-not $Root -or $Root -eq '') { $Root = $PSScriptRoot }
$Root = (Resolve-Path $Root).Path.TrimEnd('\')

$REPO    = 'larpcity/larp'
$UA      = 'larp-launcher'
$DELAI_H = 20

$binDir  = Join-Path $Root 'bin'
$exe     = Join-Path $binDir 'larp.exe'
$verFile = Join-Path $binDir 'version.txt'
$chkFile = Join-Path $binDir 'last-check.txt'
$dlDir   = Join-Path $Root 'downloads'
$stage   = Join-Path $Root '.scripts-new'

function Say  ($m) { Write-Host "   $m" -ForegroundColor Gray }

# Demande oui/non avec un delai ; sans console interactive, repond non.
function Confirme ($question, $secondes) {
    try { $null = $Host.UI.RawUI.KeyAvailable } catch { return $false }
    Write-Host ''
    Write-Host "   $question" -ForegroundColor Cyan
    Write-Host "   [O] oui   [N] non      (non dans $secondes s)" -ForegroundColor DarkGray
    $fin = (Get-Date).AddSeconds($secondes)
    while ((Get-Date) -lt $fin) {
        if ($Host.UI.RawUI.KeyAvailable) {
            $k = $Host.UI.RawUI.ReadKey('NoEcho,IncludeKeyDown').Character
            if ($k -eq 'o' -or $k -eq 'O' -or $k -eq 'y' -or $k -eq 'Y') { return $true }
            if ($k -eq 'n' -or $k -eq 'N') { return $false }
        }
        Start-Sleep -Milliseconds 120
    }
    return $false
}
function Ok   ($m) { Write-Host "   [ok]   $m" -ForegroundColor Green }
function Warn ($m) { Write-Host "   [!]    $m" -ForegroundColor Yellow }

# ------------------------------------------------------- 1. le moteur
function Update-Moteur {
    # On lit la liste des versions, pas seulement /releases/latest : cette
    # adresse ignore les pre-versions, et le projet publie souvent en rc.
    # Par defaut on ne prend que les versions stables ; un fichier canal.txt
    # contenant "rc" fait aussi accepter les release candidates.
    $canal = 'stable'
    $canalFile = Join-Path $Root 'canal.txt'
    if (Test-Path $canalFile) { $canal = (Get-Content $canalFile -Raw).Trim().ToLower() }

    $releases = Invoke-RestMethod "https://api.github.com/repos/$REPO/releases?per_page=20" `
                                  -Headers @{ 'User-Agent' = $UA } -TimeoutSec 15

    # Les paquets sont nommes par carte graphique :
    #   ...-windows-UPDATE.zip        NVIDIA   <- le notre
    #   ...-windows-amd-UPDATE.zip    AMD
    #   ...-windows-arc-UPDATE.zip    Intel Arc
    #   ...-linux-UPDATE.zip          Linux
    # Le motif doit donc finir par "-windows-UPDATE.zip" : poser un AMD ou un
    # Arc sur une machine NVIDIA casserait l installation.
    $motif = '*-windows-UPDATE.zip'
    $rel = $releases |
        Where-Object { -not $_.draft } |
        Where-Object { $canal -eq 'rc' -or -not $_.prerelease } |
        Where-Object { $_.assets | Where-Object { $_.name -like $motif } } |
        Sort-Object { [datetime]$_.published_at } -Descending |
        Select-Object -First 1

    if (-not $rel) { Warn 'aucune version Windows publiee trouvee.'; return }

    $tag = [string]$rel.tag_name
    $installe = ''
    if (Test-Path $verFile) { $installe = (Get-Content $verFile -Raw).Trim() }
    if ($tag -eq $installe) { Ok "moteur deja a jour ($tag)"; return }

    $asset = $rel.assets | Where-Object { $_.name -like $motif } | Select-Object -First 1
    if (-not $asset) { Warn "pas de paquet Windows dans $tag."; return }

    if (-not $Force) {
        $q = "Nouvelle version du moteur : $tag (tu as $installe). L installer maintenant ?"
        if (-not (Confirme $q 15)) {
            Say 'ignoree. Les pipelines auraient ete recompiles (ecran noir une fois).'
            Say 'Pour l installer plus tard : lance MAJ.cmd'
            return
        }
    }

    New-Item -ItemType Directory -Force -Path $dlDir | Out-Null
    $zip = Join-Path $dlDir $asset.name

    # deja telecharge et intact ? on le reprend tel quel
    $bon = $false
    if ((Test-Path $zip) -and $asset.digest) {
        $h = 'sha256:' + (Get-FileHash $zip -Algorithm SHA256).Hash.ToLower()
        if ($h -eq $asset.digest) { $bon = $true; Say "paquet $tag deja telecharge, reutilise." }
        else { Remove-Item $zip -Force -ErrorAction SilentlyContinue }
    }
    if (-not $bon) {
        Say ("nouvelle version {0} ({1} Mo). Telechargement..." -f $tag, [math]::Round($asset.size / 1MB, 1))
        $p = $ProgressPreference; $ProgressPreference = 'SilentlyContinue'
        Invoke-WebRequest $asset.browser_download_url -OutFile $zip `
                          -Headers @{ 'User-Agent' = $UA } -TimeoutSec 600
        $ProgressPreference = $p
        if ($asset.digest) {
            $h = 'sha256:' + (Get-FileHash $zip -Algorithm SHA256).Hash.ToLower()
            if ($h -ne $asset.digest) {
                Remove-Item $zip -Force -ErrorAction SilentlyContinue
                Warn 'empreinte incorrecte : mise a jour du moteur abandonnee.'
                return
            }
            Say 'empreinte SHA-256 verifiee.'
        }
    }

    $tmp = Join-Path $env:TEMP ("larp-x-" + [guid]::NewGuid().ToString('N'))
    try {
        Expand-Archive $zip -DestinationPath $tmp -Force
        $src = Get-ChildItem $tmp -Recurse -Filter 'larp.exe' -File | Select-Object -First 1
        if (-not $src) { Warn 'larp.exe absent du paquet : rien de change.'; return }
        Copy-Item $exe "$exe.bak" -Force -ErrorAction SilentlyContinue
        Copy-Item $src.FullName $exe -Force
        $sh = Join-Path $src.DirectoryName 'shader-replace'
        if (Test-Path $sh) { Copy-Item $sh (Join-Path $binDir 'shader-replace') -Recurse -Force }
        Set-Content $verFile $tag -Encoding ascii
        $cache = Join-Path $Root 'cache'
        if (Test-Path $cache) { Remove-Item "$cache\*" -Recurse -Force -ErrorAction SilentlyContinue }
        Ok "moteur mis a jour en $tag"
        Warn 'le moteur a change : ce lancement recompile les pipelines, ecran noir une seule fois.'
        Say  'version precedente gardee dans bin\larp.exe.bak'
    } finally {
        Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
    }

    # on ne garde que le dernier paquet
    Get-ChildItem $dlDir -File -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -ne $asset.name } |
        Remove-Item -Force -ErrorAction SilentlyContinue
}

# ------------------------------------------------------ 2. les scripts
function Update-Scripts {
    $urlFile = Join-Path $Root 'scripts-url.txt'
    if (-not (Test-Path $urlFile)) { return }
    $base = (Get-Content $urlFile -Raw).Trim()
    if ($base -eq '' -or $base -notmatch '^https://') { return }
    if (-not $base.EndsWith('/')) { $base += '/' }

    try {
    $man = Invoke-WebRequest ($base + 'manifest.txt') -Headers @{ 'User-Agent' = $UA } `
    -TimeoutSec 10 -UseBasicParsing
    } catch { return }   # adresse pas encore en ligne : on ne dit rien
    $lignes = ($man.Content -split "`r?`n") | ForEach-Object { $_.Trim() } |
              Where-Object { $_ -ne '' -and -not $_.StartsWith('#') }
    $dispo = 0
    $fichiers = @()
    foreach ($l in $lignes) {
        if ($l -match '^version\s*=\s*(\d+)$') { $dispo = [int]$Matches[1] }
        elseif ($l -match '^[A-Za-z0-9._/-]+$' -and $l -notmatch '\.\.') { $fichiers += $l }
    }
    if ($dispo -le 0 -or $fichiers.Count -eq 0) { return }

    $svFile = Join-Path $Root 'scripts-version.txt'
    $actuel = 0
    if (Test-Path $svFile) { $actuel = [int]((Get-Content $svFile -Raw).Trim()) }
    if ($dispo -le $actuel) { Ok "scripts deja a jour (v$actuel)"; return }

    Say "scripts v$dispo disponibles (tu as v$actuel). Telechargement..."
    $tmp = Join-Path $env:TEMP ("larp-s-" + [guid]::NewGuid().ToString('N'))
    New-Item -ItemType Directory -Force -Path $tmp | Out-Null
    try {
        foreach ($f in $fichiers) {
            $dest = Join-Path $tmp ($f -replace '/', '\')
            New-Item -ItemType Directory -Force -Path (Split-Path $dest) | Out-Null
            Invoke-WebRequest ($base + $f) -OutFile $dest -Headers @{ 'User-Agent' = $UA } -TimeoutSec 60
        }
        Set-Content (Join-Path $tmp 'scripts-version.txt') $dispo -Encoding ascii
        if (Test-Path $stage) { Remove-Item $stage -Recurse -Force }
        Move-Item $tmp $stage -Force
        Ok "scripts v$dispo prets : ils seront installes au prochain demarrage."
    } catch {
        Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue
        throw
    }
}

# --------------------------------------------------- 3. les touches
# Le paquet a longtemps livre un controls.ini dont les touches etaient
# fausses pour GTA 6 (shift sautait au lieu de courir). install.ps1 ne
# corrige rien : il ne tourne qu a la premiere installation, et il garde
# tout controls.ini deja present pour ne pas ecraser des touches choisies
# a la main.
# Ici on ne remplace QUE le fichier encore identique, octet pour octet, a
# un ancien modele livre par le paquet : personne ne l a donc jamais edite.
# Un fichier personnalise ne correspond a aucune de ces empreintes et
# n est pas touche.
$MODELES_PERIMES = @(
    '79BE053DCE8F90331F0FF633683E68FC1F55771111C990DE3759BA4741D639B8',  # v2
    'DFF6ED27FE2D7B668AB5575B3A9D861DC5E49FA1BA172367298DA415FB2FD3B9'   # v1
)

function Update-Touches {
    $ctrl   = Join-Path $Root 'controls.ini'
    $modele = Join-Path $Root 'bin\controls-azerty.ini'
    if (-not (Test-Path $ctrl) -or -not (Test-Path $modele)) { return }

    $h = (Get-FileHash $ctrl -Algorithm SHA256).Hash
    if ($h -eq (Get-FileHash $modele -Algorithm SHA256).Hash) { return }  # deja le bon
    if ($MODELES_PERIMES -notcontains $h) { return }                      # edite a la main : on n y touche pas

    Copy-Item $ctrl "$ctrl.bak" -Force -ErrorAction SilentlyContinue
    Copy-Item $modele $ctrl -Force
    Ok   'touches corrigees : ton controls.ini etait le modele d origine, jamais edite.'
    Say  'dans GTA 6 : ESPACE saute, SHIFT court, CLIC GAUCHE frappe.'
    Say  'ancien fichier garde dans controls.ini.bak'
}

# ------------------------------------------------------------- marche
try {
    if ($env:LARP_NO_UPDATE -eq '1' -or (Test-Path (Join-Path $Root 'no-update.txt'))) { return }
    if (-not (Test-Path $exe)) { return }
    if (Get-Process -Name 'larp' -ErrorAction SilentlyContinue) {
        Say 'le jeu tourne deja : mise a jour reportee.'
        return
    }
    if (-not $Force -and (Test-Path $chkFile)) {
        $last = Get-Date ((Get-Content $chkFile -Raw).Trim()) -ErrorAction SilentlyContinue
        if ($last -and ((Get-Date) - $last).TotalHours -lt $DELAI_H) { return }
    }

    Write-Host ''
    Say 'verification des mises a jour...'
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

    try { Update-Scripts } catch { Warn "scripts : $($_.Exception.Message.Split([char]10)[0])" }
    try { Update-Touches } catch { Warn "touches : $($_.Exception.Message.Split([char]10)[0])" }

    # les releases officielles sont construites pour NVIDIA
    $classKey = 'HKLM:\SYSTEM\CurrentControlSet\Control\Class\{4d36e968-e325-11ce-bfc1-08002be10318}'
    $noms = foreach ($k in (Get-ChildItem $classKey -ErrorAction SilentlyContinue |
                            Where-Object { $_.PSChildName -match '^\d{4}$' })) {
        (Get-ItemProperty $k.PSPath -ErrorAction SilentlyContinue).DriverDesc
    }
    if ($noms -match 'NVIDIA|GeForce') {
        try { Update-Moteur } catch { Warn "moteur : $($_.Exception.Message.Split([char]10)[0])" }
    }

    Set-Content $chkFile (Get-Date -Format 's') -Encoding ascii
} catch {
    Warn "mise a jour impossible ($($_.Exception.Message.Split([char]10)[0])) : on joue avec ce qui est en place."
}
