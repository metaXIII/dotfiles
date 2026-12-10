# Windows

## Application automatique (recommandée)

Depuis la racine du dépôt dans PowerShell :

```pwsh
# Chaîne install.ps1 (Winget, Scoop, Windows Terminal, PowerShell, Oh My Posh) puis scoop.ps1 (JDK, Maven, Gradle, Python)
.\Windows\apply.ps1

# Même chose + installation de WSL (FedoraLinux-45 par défaut)
.\Windows\apply.ps1 -InstallWSL
```

## Ordre manuel des commandes

Si vous préférez lancer les scripts un par un depuis `Windows/install/` :

1. **Logiciels & profil PowerShell** :
   ```pwsh
   ./install.ps1
   ```
2. **Runtimes dev via Scoop** *(dans un nouveau shell si Scoop vient d'être installé)* :
   ```pwsh
   ./scoop.ps1
   ```
3. **Installation de WSL** :
   ```pwsh
   wsl --install -d FedoraLinux-45
   ```
4. **Configuration dans WSL** : clonez ce dépôt dans la distribution WSL puis lancez `./apply.sh`.

## Étapes manuelles restantes

- Voir [`install/readme.md`](./install/readme.md) (fonctionnalités Windows Hyper-V / WSL, désactivation des alias Python)
- Configurer le code PIN Windows
- Installer les drivers constructeur + Nvidia App, VS Code, Romstation, VMware Workstation
