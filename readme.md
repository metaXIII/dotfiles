# Dotfiles

Mes dotfiles et scripts de provisioning pour **Linux (Fedora KDE, WSL)** et **Windows**.

> **Fedora (PC physiques) : c'est Ansible qui configure le poste**, depuis le dépôt privé `homelab` (rôles `poste`, `bureau`, `ollama`, `snapper`, `nvidia`, `pare_feu`, `restic_client`). Les **fichiers restent dans ce dépôt** (zsh, tmux, Konsole, thèmes Tokyo Night / Day, `dnf.conf`...) : Ansible les relie ou les copie depuis le clone `~/Lab/dotfiles`. `apply.sh` ne sert plus qu'à **WSL** et à quelques tâches ponctuelles.

---

## Démarrage rapide (une commande)

### Fedora (PC physiques) : Ansible

```bash
git clone https://github.com/metaXIII/dotfiles.git ~/Lab/dotfiles
cd ~/Lab/homelab                                  # dépôt privé, cloné à part
ansible-playbook poste.yml -K --check --diff      # 1. simuler
ansible-playbook poste.yml -K                     # 2. appliquer
```

Sur Fedora, `./apply.sh` affiche simplement ce rappel. Après une modification d'un fichier de ce dépôt, `git pull` dans `~/Lab/dotfiles` suffit pour tout ce qui est relié par lien symbolique.

### WSL

```bash
git clone https://github.com/metaXIII/dotfiles.git ~/Lab/dotfiles
cd ~/Lab/dotfiles

# 1. Simuler sans rien modifier (recommandé sur une nouvelle machine)
./apply.sh --dry-run

# 2. Appliquer (le profil wsl est détecté automatiquement)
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

## Ordre d'exécution des étapes (`./apply.sh`, WSL)

| # | Tag | Description | Source / Script appelé | Profils par défaut |
| :-: | :--- | :--- | :--- | :--- |
| **1** | `packages` | Installe `zsh`, `oh-my-posh`, `git`, `curl`, `wget`, `neovim`, `rsync`, `zip`, `unzip`, `tmux` et passe le shell par défaut sur `zsh` | Gestionnaire natif (`dnf` / `apt` / `pacman`) | Tous |
| **2** | `dotfiles` | Déploie `~/.zshrc` et `~/.config/zsh/{aliases.cfg,env.cfg,zen.toml}` (lien symbolique par défaut, `--copy` possible, backup `.bak` auto) | [`Linux/WSL/env/`](./Linux/WSL/env) | Tous |
| **3** | `runtimes` | Installe `SDKMAN!` et `nvm` (sans polluer `~/.zshrc`, déjà gérés par `env.cfg`) | [`Linux/Fedora/readme.md`](./Linux/Fedora/readme.md) | `wsl` |
| **4** | `tmux` | Relie `~/.tmux.conf` au dépôt (`Linux/conf/tmux/`, style Windows Terminal) et configure Konsole si présent | [`Linux/scripts/setup-tmux.sh`](./Linux/scripts/setup-tmux.sh) | Tous |
| **5** | `msi-archiver` | *(Opt-in)* Lie et active le timer systemd utilisateur d'archivage mensuel vers `/mnt/HDD` | [`Linux/hardware/MSI/`](./Linux/hardware/MSI/readme.md) | `--tags msi-archiver` |
| **6** | `keyboard-fr` | *(Opt-in)* Bascule clavier session + système + initramfs/LUKS en **AZERTY** | [`Linux/Fedora/scripts/switch-fr.sh`](./Linux/Fedora/scripts/switch-fr.sh) | `--tags keyboard-fr` |
| **7** | `keyboard-en` | *(Opt-in)* Bascule clavier session + système + initramfs/LUKS en **QWERTY** | [`Linux/Fedora/scripts/switch-en.sh`](./Linux/Fedora/scripts/switch-en.sh) | `--tags keyboard-en` |

Les anciennes tâches Fedora d'`apply.sh` sont reprises par Ansible (dépôt `homelab`) :

| Ancienne tâche | Rôle Ansible |
| :--- | :--- |
| `dnf`, `packages`, `dotfiles`, `fonts`, `runtimes`, `flatpak` | `poste` |
| `kde`, `tmux` (Konsole) | `bureau` |
| `ai` | `ollama` (serveur et modèles ; Continue / Cline ne sont plus installés) |

Les scripts `Linux/Fedora/scripts/setup-kde-tokyonight.sh` et `setup-ai.sh` restent utilisables à la main, hors Ansible.

---

## Utilisation avancée de `./apply.sh`

```bash
# Lister tous les profils et l'ordre exact des tâches
./apply.sh --list

# Simuler (aucune modification)
./apply.sh --dry-run

# Choisir un profil précis
./apply.sh --profile wsl           # Environnement WSL (Zsh + runtimes + tmux)
./apply.sh --profile minimal       # Base légère (paquets + dotfiles + tmux)

# Cibler ou ignorer des tâches précises (comme Ansible --tags / --skip-tags)
./apply.sh --tags dotfiles,tmux
./apply.sh --skip runtimes
./apply.sh --tags keyboard-fr      # aussi utilisable sur Fedora
./apply.sh --tags msi-archiver     # aussi utilisable sur Fedora

# Copier les dotfiles au lieu de créer des liens symboliques vers le repo
./apply.sh --copy
```

---

## Étapes volontairement hors chaînage automatique

1. **Drivers Nvidia + Secure Boot (Fedora)** — Nécessite un redémarrage intermédiaire pour enrôler la clé MOK en QWERTY : suivez [`Linux/Fedora/nvidia/readme.md`](./Linux/Fedora/nvidia/readme.md) (et [`Linux/hardware/MSI/scripts/nvidia-akmods.sh`](./Linux/hardware/MSI/scripts/nvidia-akmods.sh) si besoin de recompiler les modules).
2. **Widget KDE HTML Clock (première installation)** — le rôle Ansible `bureau` installe le plasmoid. Ajoutez **HTML Clock** au panneau KDE puis lancez `tokyo-theme auto --force` pour lui appliquer le layout Tokyo Night / Day.
3. **Finalisation post-installation** — Ouvrez une nouvelle session Konsole/Zsh pour activer Zsh + tmux, puis installez vos versions de Node/Java au besoin (`nvm install --lts`, `sdk install java`).

---

## Documentation détaillée par sujet

- [Linux](./Linux/readme.md) (Fedora, WSL, `tmux` + Konsole, hardware MSI)
  - [Fedora](./Linux/Fedora/readme.md) (`dnf`, `apps`, `fonts`, `nvidia`, `Databases`, `ai`)
  - [WSL](./Linux/WSL/readme.md)
  - [Hardware MSI](./Linux/hardware/MSI/readme.md)
- [Windows](./Windows/readme.md) (`apply.ps1`, Winget, Scoop, PowerShell, Windows Terminal)

@metaXIII
