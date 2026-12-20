# Dotfiles

Mes dotfiles et scripts de provisioning pour **Linux (Fedora KDE, WSL)** et **Windows**, orchestrés de façon idempotente (à la manière d'Ansible) pour pouvoir configurer une nouvelle machine en une commande.

---

## Démarrage rapide (une commande)

### Linux (Fedora bare-metal ou WSL)

```bash
git clone <url-du-repo> ~/Lab/dotfiles
cd ~/Lab/dotfiles

# 1. Simuler sans rien modifier (recommandé sur une nouvelle machine)
./apply.sh --dry-run

# 2. Appliquer (auto-détecte Fedora / WSL / KDE Plasma 6)
./apply.sh
```

> `./apply.sh` est **idempotent** : vous pouvez le relancer autant de fois que voulu après un `git pull`, il n'applique que ce qui manque ou a changé et affiche un `PLAY RECAP` en fin d'exécution.

### Windows

Dans un terminal PowerShell :

```pwsh
.\Windows\apply.ps1

# Avec installation de WSL (FedoraLinux-45 par défaut) :
.\Windows\apply.ps1 -InstallWSL
```

Une fois WSL installé et démarré, clonez ce dépôt dans WSL puis lancez `./apply.sh` (le profil `wsl` est sélectionné automatiquement).

---

## Ordre d'exécution des étapes (`./apply.sh`)

Les tâches s'enchaînent **toujours dans cet ordre précis** afin de respecter les dépendances (ex. `dnf` avant l'installation de paquets, polices avant KDE/Konsole, `setup-kde-tokyonight.sh` avant `setup-tmux.sh` pour que le profil `TokyoNight.profile` existe déjà comme profil Konsole par défaut) :

| # | Tag | Description | Source / Script appelé | Profils par défaut |
| :-: | :--- | :--- | :--- | :--- |
| **1** | `dnf` | Déploie `/etc/dnf/dnf.conf` (téléchargements parallèles, cache, miroirs) | [`Linux/Fedora/dnf/dnf.conf`](./Linux/Fedora/dnf/dnf.conf) | `fedora`, `fedora-full`, `fedora-msi` |
| **2** | `packages` | Installe `zsh`, `oh-my-posh`, `git`, `curl`, `wget`, `neovim`, `rsync`, `zip`, `unzip`, `tmux` et passe le shell par défaut sur `zsh` | Gestionnaire natif (`dnf` / `apt` / `pacman`) | Tous |
| **3** | `dotfiles` | Déploie `~/.zshrc` et `~/.config/zsh/{aliases.cfg,env.cfg,zen.toml}` (lien symbolique par défaut, `--copy` possible, backup `.bak` auto) | [`Linux/Fedora/conf/`](./Linux/Fedora/conf) ou [`Linux/WSL/env/`](./Linux/WSL/env) | Tous |
| **4** | `fonts` | Installe la police `JetBrainsMonoNL Nerd Font` et rafraîchit `fc-cache` | [`Linux/Fedora/fonts/readme.md`](./Linux/Fedora/fonts/readme.md) | `fedora`, `fedora-full`, `fedora-msi` |
| **5** | `runtimes` | Installe `SDKMAN!` et `nvm` (sans polluer `~/.zshrc`, déjà gérés par `env.cfg`) | [`Linux/Fedora/readme.md`](./Linux/Fedora/readme.md) | `fedora*`, `wsl` |
| **6** | `kde` | Installe **Tokyo Night** & **Tokyo Day** (KDE Plasma 6, `Papirus-Dark`/`Papirus-Light`, fonds d'écran Fuji copiés dans `~/Pictures/Wallpapers/`, Konsole 90 %, tmux, Noto Emoji, HTML Clock, script KWin Kickoff centré) et active le timer systemd `tokyo-theme-auto.timer` (switch auto lever/coucher de soleil + CLI `tokyo-theme`, sans toucher au fond d'écran) | [`Linux/Fedora/scripts/setup-kde-tokyonight.sh`](./Linux/Fedora/scripts/setup-kde-tokyonight.sh) & [`switch-kde-theme.sh`](./Linux/Fedora/scripts/switch-kde-theme.sh) | `fedora*` *(si KDE détecté)* |
| **7** | `tmux` | Relie `~/.tmux.conf` au dépôt (`Linux/conf/tmux/`, style Windows Terminal) et configure Konsole (`tmux.keytab`, lancement direct tmux, profil de secours, libération `Ctrl+(`/`)`) | [`Linux/scripts/setup-tmux.sh`](./Linux/scripts/setup-tmux.sh) | Tous |
| **8** | `flatpak` | Ajoute Flathub et installe les apps par défaut (ProtonUp-Qt, Bitwarden, Spotify, Obsidian, Signal) | [`Linux/Fedora/apps/readme.md`](./Linux/Fedora/apps/readme.md) | `fedora`, `fedora-full`, `fedora-msi` |
| **9** | `ai` | *(Opt-in)* Installe/configure Ollama (override systemd), télécharge les modèles FIM + Agent (desktop : `qwen2.5-coder:3b` + `qwen3.5:9b`, contexte 32k ; laptop : `qwen2.5-coder:1.5b` + `qwen3.5:2b`, contexte 4k), déploie `~/.continue/config.yaml` et installe Continue + Cline sur IntelliJ / VS Code | [`Linux/Fedora/scripts/setup-ai.sh`](./Linux/Fedora/scripts/setup-ai.sh) & [`Linux/Fedora/ai/readme.md`](./Linux/Fedora/ai/readme.md) | `fedora-full` ou `--tags ai` |
| **10** | `msi-archiver` | *(Opt-in)* Lie et active le timer systemd utilisateur d'archivage mensuel vers `/mnt/HDD` | [`Linux/hardware/MSI/`](./Linux/hardware/MSI/readme.md) | `fedora-msi` ou `--tags msi-archiver` |
| **11** | `keyboard-fr` | *(Opt-in)* Bascule clavier session + système + initramfs/LUKS en **AZERTY** | [`Linux/Fedora/scripts/switch-fr.sh`](./Linux/Fedora/scripts/switch-fr.sh) | `--tags keyboard-fr` |
| **12** | `keyboard-en` | *(Opt-in)* Bascule clavier session + système + initramfs/LUKS en **QWERTY** | [`Linux/Fedora/scripts/switch-en.sh`](./Linux/Fedora/scripts/switch-en.sh) | `--tags keyboard-en` |

---

## Utilisation avancée de `./apply.sh`

```bash
# Lister tous les profils et l'ordre exact des tâches
./apply.sh --list

# Simuler (aucune modification)
./apply.sh --dry-run

# Choisir un profil précis
./apply.sh --profile fedora        # Poste Fedora standard (KDE + Flatpak)
./apply.sh --profile fedora-full   # Fedora + IA locale (Ollama + Continue + Cline)
./apply.sh --profile fedora-msi    # Fedora + archivage automatique vers /mnt/HDD
./apply.sh --profile wsl           # Environnement WSL (Zsh + runtimes + tmux)
./apply.sh --profile minimal       # Base légère (paquets + dotfiles + tmux)

# Cibler ou ignorer des tâches précises (comme Ansible --tags / --skip-tags)
./apply.sh --tags dotfiles,kde,tmux
./apply.sh --skip flatpak
./apply.sh --tags keyboard-fr

# Copier les dotfiles au lieu de créer des liens symboliques vers le repo
./apply.sh --copy
```

---

## Étapes volontairement hors chaînage automatique

1. **Drivers Nvidia + Secure Boot (Fedora)** — Nécessite un redémarrage intermédiaire pour enrôler la clé MOK en QWERTY : suivez [`Linux/Fedora/nvidia/readme.md`](./Linux/Fedora/nvidia/readme.md) (et [`Linux/hardware/MSI/scripts/nvidia-akmods.sh`](./Linux/hardware/MSI/scripts/nvidia-akmods.sh) si besoin de recompiler les modules).
2. **Widget KDE HTML Clock (première installation)** — `./apply.sh` installe le plasmoid et applique le layout Tokyo Night sur tout widget déjà présent. Si le widget n'est pas encore sur votre panneau KDE, ajoutez **HTML Clock** au panneau puis relancez `./apply.sh --tags kde`.
3. **Finalisation post-installation** — Ouvrez une nouvelle session Konsole/Zsh pour activer Zsh + tmux, puis installez vos versions de Node/Java au besoin (`nvm install --lts`, `sdk install java`).

---

## Documentation détaillée par sujet

- [Linux](./Linux/readme.md) (Fedora, WSL, `tmux` + Konsole, hardware MSI)
  - [Fedora](./Linux/Fedora/readme.md) (`dnf`, `apps`, `fonts`, `nvidia`, `Databases`, `ai`)
  - [WSL](./Linux/WSL/readme.md)
  - [Hardware MSI](./Linux/hardware/MSI/readme.md)
- [Windows](./Windows/readme.md) (`apply.ps1`, Winget, Scoop, PowerShell, Windows Terminal)

@metaXIII
