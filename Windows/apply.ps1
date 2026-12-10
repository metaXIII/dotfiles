<#
.SYNOPSIS
    Orchestrateur Windows pour chaîner install.ps1, scoop.ps1 et (optionnellement) l'installation WSL.

.EXAMPLE
    .\Windows\apply.ps1
    .\Windows\apply.ps1 -InstallWSL
    .\Windows\apply.ps1 -SkipScoop
#>

[CmdletBinding()]
param(
    [switch]$SkipInstall,
    [switch]$SkipScoop,
    [switch]$InstallWSL,
    [string]$WslDistro = "FedoraLinux-45"
)

$ErrorActionPreference = "Stop"
[console]::InputEncoding  = [System.Text.Encoding]::UTF8
[console]::OutputEncoding = [System.Text.Encoding]::UTF8

$ScriptDir  = Split-Path -Parent $MyInvocation.MyCommand.Path
$InstallDir = Join-Path $ScriptDir "install"

Write-Host "==============================================================================" -ForegroundColor Cyan
Write-Host "PLAY [dotfiles-windows] — Déploiement Windows" -ForegroundColor Cyan
Write-Host "==============================================================================" -ForegroundColor Cyan

# 1. Winget + Scoop + Windows Terminal + PowerShell profile + Oh My Posh
if (-not $SkipInstall) {
    Write-Host "`nTASK [install] — Logiciels Winget, Scoop, Windows Terminal & PowerShell" -ForegroundColor Yellow
    & (Join-Path $InstallDir "install.ps1")
    Write-Host "  [OK] install.ps1 terminé." -ForegroundColor Green
}
else {
    Write-Host "`nTASK [install] — Ignorée (-SkipInstall)" -ForegroundColor Blue
}

# 2. Paquets Scoop (Java, Maven, Gradle, Python)
if (-not $SkipScoop) {
    Write-Host "`nTASK [scoop] — Runtimes dev via Scoop (JDK, Maven, Gradle, Python)" -ForegroundColor Yellow
    # Rafraîchir le PATH pour trouver scoop si installé à l'étape 1
    $scoopShims = Join-Path $env:USERPROFILE "scoop\shims"
    if ((Test-Path $scoopShims) -and ($env:Path -notlike "*$scoopShims*")) {
        $env:Path = "$scoopShims;$env:Path"
    }
    if (Get-Command scoop -ErrorAction SilentlyContinue) {
        & (Join-Path $InstallDir "scoop.ps1")
        Write-Host "  [OK] scoop.ps1 terminé." -ForegroundColor Green
    }
    else {
        Write-Warning "Scoop introuvable dans le PATH. Rouvrez PowerShell puis relancez '.\Windows\apply.ps1 -SkipInstall'."
    }
}
else {
    Write-Host "`nTASK [scoop] — Ignorée (-SkipScoop)" -ForegroundColor Blue
}

# 3. Optionnel : Installation de WSL
if ($InstallWSL) {
    Write-Host "`nTASK [wsl] — Installation de la distribution WSL ($WslDistro)" -ForegroundColor Yellow
    wsl --install -d $WslDistro
    Write-Host "  [OK] Commande WSL exécutée (redémarrage parfois requis)." -ForegroundColor Green
}

Write-Host "`n==============================================================================" -ForegroundColor Cyan
Write-Host "RECAP — Étapes manuelles restantes (voir Windows/install/readme.md) :" -ForegroundColor Cyan
Write-Host "  • Activer les fonctionnalités Windows : Hyper-V, Plateforme hyperviseur, Plateforme ordinateur virtuel, WSL"
Write-Host "  • Désactiver les alias d'exécution Python dans Paramètres Windows"
Write-Host "  • Installer manuellement : Nvidia App, VS Code, Romstation, VMware Workstation"
Write-Host "  • Dans WSL, cloner ce repo puis lancer './apply.sh' (détection auto du profil wsl)"
Write-Host "==============================================================================" -ForegroundColor Cyan
