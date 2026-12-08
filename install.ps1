#Requires -Version 5.1
<#
    Installeur Larp.

    Prepare le dossier runtime a cote de ce script : demande le dossier du jeu,
    detecte la carte graphique, genere les lanceurs, applique le correctif du
    shader heap NVIDIA et active DLSS si un modele est deja present sur la
    machine. Ne telecharge rien et ne contient aucun fichier du jeu.

    Usage normal : double-cliquer INSTALLER.cmd (qui demande l'elevation).
    Parametres utiles pour un test : -GameDir <chemin> -Root <dossier>
    -SkipNvProfile -SkipDlss -NoPrompt
#>
param(
    [string]$GameDir,
    [string]$Root,
    [switch]$SkipNvProfile,
    [switch]$SkipDlss,
    [switch]$NoPrompt
)

$ErrorActionPreference = 'Stop'
if (-not $Root -or $Root -eq '') { $Root = $PSScriptRoot }
$Root = (Resolve-Path $Root).Path

$script:Warnings = @()

function Write-Step  ($m) { Write-Host ''; Write-Host "== $m" -ForegroundColor Cyan }
function Write-Ok    ($m) { Write-Host "   [ok]   $m" -ForegroundColor Green }
function Write-Info  ($m) { Write-Host "   $m" -ForegroundColor Gray }
function Write-Warn2 ($m) { Write-Host "   [!]    $m" -ForegroundColor Yellow; $script:Warnings += $m }
function Fail ($m) { Write-Host ''; Write-Host "   [STOP] $m" -ForegroundColor Red; exit 1 }

# ---------------------------------------------------------------- en-tete
Write-Host ''
Write-Host '  Larp - installation' -ForegroundColor White
Write-Host '  Compatibilite Xbox Series sur Windows. Aucun fichier de jeu fourni.' -ForegroundColor DarkGray

# ------------------------------------------------- 1. systeme et contenu
Write-Step 'Verification du systeme et du paquet'

if (-not [Environment]::Is64BitOperatingSystem) { Fail 'Windows 64 bits est requis.' }
$build = [int](Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion').CurrentBuildNumber
if ($build -lt 19041) { Write-Warn2 "Windows build $build : Windows 10 2004 (19041) ou plus recent est attendu." }
else { Write-Ok "Windows build $build" }

$exe = Join-Path $Root 'bin\larp.exe'
$shaderDir = Join-Path $Root 'bin\shader-replace'
$d3d12 = Join-Path $Root 'bin\D3D12\D3D12Core.dll'
if (-not (Test-Path $exe))      { Fail "bin\larp.exe manque : paquet incomplet." }
if (-not (Test-Path $shaderDir)){ Fail "bin\shader-replace manque : paquet incomplet." }
$shaderCount = (Get-ChildItem $shaderDir -File -ErrorAction SilentlyContinue | Measure-Object).Count
if ($shaderCount -lt 1)         { Fail "bin\shader-replace est vide : paquet incomplet." }
if (-not (Test-Path $d3d12))    { Fail "bin\D3D12\D3D12Core.dll manque : sans lui le jeu plante sur 0x887E0003." }
Write-Ok "larp.exe, $shaderCount shaders de remplacement, runtime D3D12 $((Get-Item $d3d12).VersionInfo.FileVersion)"

$admin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)

if ($Root -match 'OneDrive') {
    Write-Warn2 'ce dossier est dans OneDrive : la synchronisation va recopier en ligne le cache de pipelines (plusieurs Go) et peut bloquer des fichiers en pleine partie. Deplace tout le dossier Larp ailleurs, par exemple C:\Larp, puis relance jouer.exe.'
}

# ------------------------------------------------------ 2. dossier du jeu
Write-Step 'Dossier du jeu'

function Test-GameDir ($d) {
    if (-not $d) { return $false }
    if (-not (Test-Path $d)) { return $false }
    return (Test-Path (Join-Path $d 'game_scarlett_master.exe'))
}

function Select-GameDir {
    Add-Type -AssemblyName System.Windows.Forms
    $dlg = New-Object System.Windows.Forms.FolderBrowserDialog
    $dlg.Description = "Selectionne le dossier de GTA 6 : celui qui contient game_scarlett_master.exe et les fichiers .rpf"
    $dlg.ShowNewFolderButton = $false
    if ($dlg.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) { return $dlg.SelectedPath }
    return $null
}

# Beaucoup de releases mettent le jeu dans un sous-dossier : on descend le
# chercher au lieu de refuser le dossier choisi.
function Resolve-GameDir ($d) {
    if (-not $d) { return $null }
    if (Test-GameDir $d) { return $d }
    if (-not (Test-Path -LiteralPath $d)) { return $null }
    Write-Info 'exe pas a la racine : recherche dans les sous-dossiers...'
    $hits = @(Get-ChildItem $d -Recurse -Depth 4 -Filter 'game_scarlett_master.exe' -File -ErrorAction SilentlyContinue)
    if ($hits.Count -gt 0) {
        # Plusieurs homonymes sont possibles : on garde le dossier qui ressemble
        # vraiment au jeu, c'est-a-dire celui qui a le plus d'archives .rpf.
        $scored = foreach ($h in $hits) {
            [pscustomobject]@{
                Dir  = $h.DirectoryName
                Rpf  = (Get-ChildItem $h.DirectoryName -Filter *.rpf -File -ErrorAction SilentlyContinue | Measure-Object).Count
                Size = $h.Length
            }
        }
        $best = $scored | Sort-Object Rpf, Size -Descending | Select-Object -First 1
        if ($hits.Count -gt 1) {
            Write-Info "$($hits.Count) fichiers game_scarlett_master.exe trouves :"
            foreach ($s in $scored) { Write-Info ("  {0} archives .rpf - {1}" -f $s.Rpf, $s.Dir) }
        }
        if ($best.Rpf -eq 0) {
            Write-Warn2 "le dossier trouve ($($best.Dir)) n a aucune archive .rpf : ce n est probablement pas le jeu."
            return $null
        }
        Write-Ok "trouve dans le sous-dossier : $($best.Dir)"
        return $best.Dir
    }
    $packed = (Get-ChildItem $d -Recurse -Depth 3 -Include '*.rar', '*.zip', '*.7z', '*.iso', '*.part*' -File -ErrorAction SilentlyContinue |
               Measure-Object).Count
    if ($packed -gt 0) {
        Write-Warn2 "$packed archive(s) .rar/.zip/.iso ici : le jeu n est pas encore decompresse. Extrais-le d abord, puis relance."
    }
    return $null
}

$resolved = Resolve-GameDir $GameDir
if ($resolved) { $GameDir = $resolved }
else {
    if ($GameDir) { Write-Warn2 "game_scarlett_master.exe introuvable dans : $GameDir (ni dans ses sous-dossiers)" }
    else { Write-Info 'Aucun chemin memorise : choisis le dossier du jeu.' }
    if ($NoPrompt) { Fail 'Aucun dossier de jeu valide (-GameDir).' }
    for ($i = 1; $i -le 3; $i++) {
        Write-Info 'Une fenetre de selection de dossier va s ouvrir.'
        Write-Info 'Choisis le dossier du jeu, ou le dossier qui le contient.'
        $picked = Select-GameDir
        if (-not $picked) { Fail 'Selection annulee.' }
        $resolved = Resolve-GameDir $picked
        if ($resolved) { $GameDir = $resolved; break }
        Write-Warn2 "game_scarlett_master.exe n est ni dans $picked ni dans ses sous-dossiers."
        if ($i -eq 3) { Fail 'Dossier du jeu toujours introuvable apres 3 essais. Verifie que le jeu est bien decompresse.' }
    }
}

if ($GameDir -match 'OneDrive') {
    Write-Warn2 'le jeu est dans OneDrive : la synchronisation peut bloquer des fichiers et saturer ton espace en ligne. Deplace-le hors de OneDrive si tu as des soucis.'
}
$GameDir = (Resolve-Path $GameDir).Path.TrimEnd('\')
Write-Ok "jeu : $GameDir"

$rpf = (Get-ChildItem $GameDir -Filter *.rpf -File -ErrorAction SilentlyContinue | Measure-Object).Count
if ($rpf -lt 5) { Write-Warn2 "seulement $rpf fichiers .rpf trouves : le dump est peut-etre incomplet." }
else { Write-Ok "$rpf archives .rpf" }

$ttdb = Join-Path $GameDir 'data\ttdb\graphics\ttdb_graphics.ttpf'
if (-not (Test-Path $ttdb)) {
    Write-Warn2 'data\ttdb\graphics\ttdb_graphics.ttpf manque : le jeu plantera apres l ecran titre (exit -2147483645). Certains repacks oublient le sous-dossier graphics.'
} elseif ((Get-Item $ttdb).Length -ne 34411776) {
    Write-Warn2 "ttdb_graphics.ttpf fait $((Get-Item $ttdb).Length) octets au lieu de 34411776 : fichier tronque."
} else { Write-Ok 'ttdb_graphics.ttpf present et a la bonne taille' }

# ------------------------------------------------- 3. carte graphique
Write-Step 'Carte graphique'

$adapters = @()
$classKey = 'HKLM:\SYSTEM\CurrentControlSet\Control\Class\{4d36e968-e325-11ce-bfc1-08002be10318}'
foreach ($k in (Get-ChildItem $classKey -ErrorAction SilentlyContinue | Where-Object { $_.PSChildName -match '^\d{4}$' })) {
    $p = Get-ItemProperty $k.PSPath -ErrorAction SilentlyContinue
    if (-not $p.DriverDesc) { continue }
    $mem = 0
    if ($p.'HardwareInformation.qwMemorySize') { $mem = [double]$p.'HardwareInformation.qwMemorySize' }
    $adapters += [pscustomobject]@{ Name = $p.DriverDesc; VramGB = [math]::Round($mem / 1GB, 1) }
}
foreach ($a in $adapters) { Write-Info ("{0,-42} {1} Go" -f $a.Name, $a.VramGB) }

$gpu = $adapters | Sort-Object VramGB -Descending | Select-Object -First 1
if (-not $gpu) { Write-Warn2 'aucune carte detectee dans le registre ; reglages par defaut 8 Go.'; $gpu = [pscustomobject]@{ Name = 'inconnue'; VramGB = 8 } }
$vram = $gpu.VramGB
$isNvidia = $gpu.Name -match 'NVIDIA|GeForce|RTX|GTX'
$dualGpu = ($adapters | Where-Object { $_.Name -match 'Intel|Radeon\(TM\) Graphics|Vega' } | Measure-Object).Count -gt 0 -and $adapters.Count -gt 1
if ($gpu.Name -match 'GTX (9|10|16)\d\d|GT \d{3}\b') {
    Write-Warn2 "$($gpu.Name) n a pas de ray tracing materiel ni Shader Model 6.6 : Larp ne peut pas la faire tourner."
}
Write-Ok "carte retenue : $($gpu.Name) ($vram Go)"

# budget et modele de console d apres la VRAM
if     ($vram -ge 15.5) { $console = 'series-x'; $budget = 0 }
elseif ($vram -ge 11.5) { $console = 'series-s'; $budget = 0 }
elseif ($vram -ge 7.5)  { $console = 'series-s'; $budget = 2500 }
else                  { $console = 'series-s'; $budget = 1500 }
$budgetTxt = 'defaut'
if ($budget -gt 0) { $budgetTxt = "$budget MB" }
Write-Ok "lanceur par defaut : $console, budget de streaming $budgetTxt"

# ------------------------------------------------------------- 4. DLSS
Write-Step 'DLSS'
$dlssDir = Join-Path $Root 'bin\dlss'
$dlssFound = $null
if ($SkipDlss) { Write-Info 'ignore (-SkipDlss)' }
elseif (Test-Path (Join-Path $dlssDir 'nvngx_dlss.dll')) {
    $dlssFound = Join-Path $dlssDir 'nvngx_dlss.dll'
    Write-Ok "deja present : $((Get-Item $dlssFound).VersionInfo.FileVersion)"
}
elseif (-not $isNvidia) { Write-Info 'carte non NVIDIA : DLSS sans objet.' }
else {
    Write-Info 'recherche d un nvngx_dlss.dll deja installe par un autre jeu...'
    $roots = @(
        (Join-Path $env:ProgramFiles 'Epic Games'),
        (Join-Path ${env:ProgramFiles(x86)} 'Steam\steamapps\common'),
        (Join-Path $env:ProgramFiles 'Steam\steamapps\common'),
        (Join-Path $env:ProgramFiles 'Rockstar Games'),
        (Join-Path ${env:ProgramFiles(x86)} 'GOG Galaxy\Games'),
        (Join-Path $env:ProgramFiles 'Battle.net'),
        (Join-Path $env:ProgramFiles 'Ubisoft\Ubisoft Game Launcher\games')
    ) | Where-Object { Test-Path $_ }
    $hits = @()
    foreach ($r in $roots) {
        $hits += Get-ChildItem $r -Recurse -Depth 9 -Filter 'nvngx_dlss.dll' -File -ErrorAction SilentlyContinue
    }
    if ($hits.Count -gt 0) {
        $best = $hits | Sort-Object { [version]($_.VersionInfo.FileVersion -replace ',', '.') } -Descending | Select-Object -First 1
        New-Item -ItemType Directory -Force -Path $dlssDir | Out-Null
        Copy-Item $best.FullName $dlssDir -Force
        $sibling = Join-Path $best.DirectoryName 'nvngx_dlssd.dll'
        if (Test-Path $sibling) { Copy-Item $sibling $dlssDir -Force }
        $dlssFound = Join-Path $dlssDir 'nvngx_dlss.dll'
        Write-Ok "copie depuis $($best.DirectoryName) (version $($best.VersionInfo.FileVersion))"
    } else {
        Write-Info 'aucun modele DLSS trouve : le jeu tournera avec son propre upscaler.'
        Write-Info 'Pour l activer plus tard : copier nvngx_dlss.dll d un jeu DLSS dans bin\dlss, puis relancer cet installeur.'
    }
}
if (-not (Test-Path (Join-Path $Root 'bin\fsr\amd_fidelityfx_loader_dx12.dll'))) {
    Write-Info 'FSR non fourni (runtime AMD proprietaire absent du paquet).'
}

# -------------------------------------------------------- 5. lanceurs
Write-Step 'Lanceurs'

foreach ($d in 'mods', 'mfg', 'logs') { New-Item -ItemType Directory -Force -Path (Join-Path $Root $d) | Out-Null }
$oemcp = [int](Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\Nls\CodePage').OEMCP
$oem = [Text.Encoding]::GetEncoding($oemcp)
[IO.File]::WriteAllText((Join-Path $Root 'game-dir.txt'), "$GameDir`r`n", $oem)

function New-Launcher {
    param([string]$File, [string]$Console, [int]$Budget, [switch]$Diag)

    $b = ''
    if ($Budget -gt 0) { $b = " --stream-budget $Budget" }
    $lines = New-Object System.Collections.Generic.List[string]
    $lines.Add('@echo off')
    $lines.Add('setlocal')
    $lines.Add('set "LARP_ROOT=%~dp0"')
    $lines.Add("set `"LARP_GAME_DIR=$GameDir`"")
    $lines.Add('if not exist "%LARP_GAME_DIR%\game_scarlett_master.exe" (')
    $lines.Add('  echo Jeu introuvable: "%LARP_GAME_DIR%"')
    $lines.Add('  echo Relance JOUER.cmd pour redonner le chemin.')
    $lines.Add('  pause')
    $lines.Add('  exit /b 1')
    $lines.Add(')')
    $lines.Add('set "LARP_CACHE_DIR=%LARP_ROOT%cache"')
    $lines.Add('set "LARP_DATA_DIR=%LARP_ROOT%data"')
    $lines.Add('set "LARP_SHADER_REPLACE=%LARP_ROOT%bin\shader-replace"')
    $lines.Add('set "LARP_SDL_PATH=%LARP_ROOT%bin"')
    $lines.Add('if exist "%LARP_ROOT%bin\dlss\nvngx_dlss.dll" set "LARP_DLSS_PATH=%LARP_ROOT%bin\dlss"')
    $lines.Add('if exist "%LARP_ROOT%bin\fsr" set "LARP_FSR_PATH=%LARP_ROOT%bin\fsr"')
    $lines.Add('set "LARP_PRELOAD_THREADS=max"')
    $lines.Add('set "LARP_DISPLAY_MODE=borderless"')
    $lines.Add('echo.')
    $lines.Add('echo Au PREMIER lancement l ecran reste noir 10 a 20 minutes:')
    $lines.Add('echo le layer compile les pipelines graphiques. Clavier, souris et')
    $lines.Add('echo manette sont bloques jusqu a la fin. Ne ferme pas la fenetre.')
    $lines.Add('echo Les lancements suivants prennent moins d une minute.')
    $lines.Add('echo.')
    if ($Diag) {
        $lines.Add('echo [diag] toute la sortie va dans logs\play.log')
        $lines.Add('if not exist "%LARP_ROOT%logs" mkdir "%LARP_ROOT%logs"')
        $lines.Add("`"%LARP_ROOT%bin\larp.exe`" run `"%LARP_GAME_DIR%\game_scarlett_master.exe`" --execute --console $Console$b %* > `"%LARP_ROOT%logs\play.log`" 2>&1")
    } else {
        $lines.Add("`"%LARP_ROOT%bin\larp.exe`" run `"%LARP_GAME_DIR%\game_scarlett_master.exe`" --execute --console $Console$b %*")
    }
    $lines.Add('set "RC=%errorlevel%"')
    $lines.Add('echo.')
    $lines.Add('echo [larp] code de sortie: %RC%')
    $lines.Add('if not "%RC%"=="0" echo Plante ? Lance diag-series-s.cmd puis envoie logs\play.log et data\7952987A\crashes.log')
    $lines.Add('pause')

    [IO.File]::WriteAllText((Join-Path $Root $File), (($lines -join "`r`n") + "`r`n"), $oem)
    Write-Ok $File
}

$sBudget = 0
$xBudget = 0
if ($vram -lt 11.5) { $sBudget = $budget }
if ($vram -lt 15.5) { $xBudget = 3000 }
New-Launcher -File 'play.cmd'            -Console $console   -Budget $budget
New-Launcher -File 'series-s.cmd'        -Console 'series-s' -Budget $sBudget
New-Launcher -File 'series-x.cmd'        -Console 'series-x' -Budget $xBudget
New-Launcher -File 'diag-series-s.cmd'   -Console 'series-s' -Budget $sBudget -Diag

# --------------------------------------- 5b. profil d image par defaut
Write-Step 'Reglages d image'
$dataDir = Join-Path $Root 'data\7952987A'
$ini     = Join-Path $dataDir 'settings.ini'
$model   = Join-Path $Root 'bin\settings-default.ini'
if (-not (Test-Path $model)) {
    Write-Info 'profil de reference absent du paquet : le jeu partira sur ses propres reglages.'
} elseif (Test-Path $ini) {
    Write-Ok 'settings.ini deja la : tes reglages sont conserves.'
} else {
    $sw = 0; $sh = 0
    try {
        $m = Get-CimInstance Win32_VideoController -ErrorAction Stop |
             Where-Object { $_.CurrentHorizontalResolution -gt 0 } |
             Sort-Object CurrentHorizontalResolution -Descending | Select-Object -First 1
        if ($m) { $sw = [int]$m.CurrentHorizontalResolution; $sh = [int]$m.CurrentVerticalResolution }
    } catch { }
    if ($sw -le 0) {
        Add-Type -AssemblyName System.Windows.Forms
        $b = [System.Windows.Forms.Screen]::PrimaryScreen.Bounds; $sw = $b.Width; $sh = $b.Height
    }
    $res = 'default'
    if     ($sw -ge 3840 -and $vram -ge 15.5) { $res = '3840x2160' }
    elseif ($sw -ge 2560)                     { $res = '2560x1440' }
    elseif ($sw -ge 1920)                     { $res = '1920x1080' }
    $up = 'off'
    if ($dlssFound) { $up = 'dlss' }
    $txt = Get-Content $model -Raw
    $txt = $txt -replace '(?m)^resolution\s*=.*$',    "resolution = $res"
    $txt = $txt -replace '(?m)^upscaler\s*=.*$',      "upscaler = $up"
    $txt = $txt -replace '(?m)^upscaler_mode\s*=.*$', 'upscaler_mode = quality'
    New-Item -ItemType Directory -Force -Path $dataDir | Out-Null
    [IO.File]::WriteAllText($ini, $txt, (New-Object Text.UTF8Encoding $false))
    Write-Ok "ecran $sw x $sh -> sortie $res, upscaler $up (qualite)"
    Write-Info 'modifiable en jeu avec F10 : tes changements sont gardes.'
}

# ------------------------------------------------ 5c. clavier AZERTY
Write-Step 'Clavier'
$ctrl  = Join-Path $Root 'controls.ini'
$azsrc = Join-Path $Root 'bin\controls-azerty.ini'
$klids = @()
try { $klids = (Get-ItemProperty 'HKCU:\Keyboard Layout\Preload' -ErrorAction Stop).PSObject.Properties |
                Where-Object { $_.Name -match '^\d+$' } | ForEach-Object { [string]$_.Value } } catch { }
$azerty = @($klids | Where-Object { $_ -match '040c$|080c$|0813$' }).Count -gt 0
if (Test-Path $ctrl) {
    Write-Ok 'controls.ini deja la : tes touches sont conservees.'
} elseif (-not $azerty) {
    Write-Info "disposition QWERTY : touches par defaut (ZQSD non necessaire)."
} elseif (-not (Test-Path $azsrc)) {
    Write-Warn2 'clavier AZERTY detecte mais bin\controls-azerty.ini manque du paquet.'
} else {
    Copy-Item $azsrc $ctrl -Force
    Write-Ok 'clavier AZERTY detecte : touches ZQSD activees (controls.ini).'
    Write-Info 'viser = W, se mettre a couvert = A, le reste ne bouge pas.'
}

# ------------------------------------------- 6. preference GPU Windows
Write-Step 'Preference GPU de Windows'
try {
    $k = 'HKCU:\Software\Microsoft\DirectX\UserGpuPreferences'
    if (-not (Test-Path $k)) { New-Item -Path $k -Force | Out-Null }
    New-ItemProperty -Path $k -Name $exe -Value 'GpuPreference=2;' -PropertyType String -Force | Out-Null
    Write-Ok 'larp.exe force sur la carte dediee (Hautes performances)'
    if ($dualGpu) { Write-Info 'PC a double GPU detecte : ce reglage evite le plantage WaterTarget (exit -1073740791).' }
} catch { Write-Warn2 "preference GPU non ecrite : $($_.Exception.Message)" }

# ------------------------------------------- 7. shader heap NVIDIA
Write-Step 'Shader heap NVIDIA'
if (-not $isNvidia) { Write-Info 'carte non NVIDIA : rien a faire.' }
elseif ($SkipNvProfile) { Write-Info 'ignore (-SkipNvProfile)' }
elseif (-not $admin) {
    Write-Warn2 'pas administrateur : correctif non applique. Relance INSTALLER.cmd et accepte l elevation, sinon le jeu plantera en exit -2005270523 apres l ecran de chargement.'
} else {
    $mb = 1024
    if ($vram -ge 11.5) { $mb = 2048 }
    try {
        $out = & $exe nv-profile --mb $mb
        foreach ($l in $out) { Write-Info $l }
        $check = & $exe nv-profile
        if ($check -match "$mb MiB") { Write-Ok "shader heap a $mb MiB" } else { Write-Warn2 "verification : $check" }
    } catch { Write-Warn2 "nv-profile a echoue : $($_.Exception.Message)" }
}

# ------------------------------------------------------------ resume
Write-Host ''
Write-Host '  ----------------------------------------------------------' -ForegroundColor DarkGray
if ($script:Warnings.Count -eq 0) {
    Write-Host '  Installation terminee, rien a signaler.' -ForegroundColor Green
} else {
    Write-Host "  Installation terminee avec $($script:Warnings.Count) avertissement(s) :" -ForegroundColor Yellow
    foreach ($w in $script:Warnings) { Write-Host "   - $w" -ForegroundColor Yellow }
}
Write-Host ''
Write-Host '  Installation terminee : le jeu va se lancer.' -ForegroundColor White
Write-Info "console $console, budget $budgetTxt, DLSS $(if ($dlssFound) { 'actif' } else { 'absent' })"
Write-Info 'Reglages en jeu : touche F10 (resolution, upscaler, luminosite).'
Write-Info 'Souris : clic gauche dans la fenetre une fois la compilation finie.'
Write-Info 'Les prochaines fois, JOUER.cmd lance directement le jeu.'
Write-Host ''
