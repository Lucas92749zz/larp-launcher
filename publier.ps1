#Requires -Version 5.1
<#
    Publie les scripts du paquet vers ce depot.
    Copie les fichiers listes dans manifest.txt depuis ..\Larp-Partage\larp,
    (les scripts vivent dans le sous-dossier larp\ ; seul jouer.exe est a la racine)
    augmente le numero de version, commit et pousse.
#>
param([string]$Source = (Join-Path (Split-Path $PSScriptRoot) 'Larp-Partage\larp'), [string]$Message)

$ErrorActionPreference = 'Stop'
$repo = $PSScriptRoot
if (-not (Test-Path $Source)) { throw "source introuvable : $Source" }

$man = Join-Path $repo 'manifest.txt'
$txt = Get-Content $man -Raw
if ($txt -notmatch '(?m)^version\s*=\s*(\d+)\r?$') { throw 'pas de ligne version dans manifest.txt' }
$ancienne = [int]$Matches[1]
$nouvelle = $ancienne + 1

$fichiers = ($txt -split "`r?`n") | ForEach-Object { $_.Trim() } |
            Where-Object { $_ -ne '' -and -not $_.StartsWith('#') -and $_ -notmatch '^version\s*=' }

$changes = @()
foreach ($f in $fichiers) {
    $src = Join-Path $Source ($f -replace '/', '\')
    $dst = Join-Path $repo   ($f -replace '/', '\')
    if (-not (Test-Path $src)) { Write-Warning "absent de la source : $f"; continue }
    $avant = ''
    if (Test-Path $dst) { $avant = (Get-FileHash $dst -Algorithm SHA256).Hash }
    New-Item -ItemType Directory -Force -Path (Split-Path $dst) | Out-Null
    Copy-Item $src $dst -Force
    if ((Get-FileHash $dst -Algorithm SHA256).Hash -ne $avant) { $changes += $f }
}

if ($changes.Count -eq 0) { Write-Host 'aucun script modifie : rien a publier.' -ForegroundColor Yellow; return }

$txt = $txt -replace '(?m)^version\s*=\s*\d+\r?$', "version = $nouvelle"
Set-Content $man $txt -Encoding ascii -NoNewline

Write-Host "v$ancienne -> v$nouvelle" -ForegroundColor Cyan
foreach ($c in $changes) { Write-Host "   $c" -ForegroundColor Gray }

if (-not $Message) { $Message = "scripts v$nouvelle : " + ($changes -join ', ') }
git -C $repo add -A
git -C $repo commit -m $Message
git -C $repo push
Write-Host 'publie.' -ForegroundColor Green
