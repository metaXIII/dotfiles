#!/usr/bin/env bash
# ==============================================================================
# apply.sh — Orchestrateur idempotent "façon Ansible" pour ces dotfiles Linux
# ==============================================================================
# Usage :
#   ./apply.sh                          # Profil auto (détecte Fedora / WSL / KDE)
#   ./apply.sh --dry-run                # Simule sans rien modifier
#   ./apply.sh --profile fedora-full    # Profil complet (+ IA locale)
#   ./apply.sh --tags dotfiles,tmux     # Exécute uniquement certains tags
#   ./apply.sh --skip flatpak,kde       # Exclut certains tags
#   ./apply.sh --list                   # Liste profils et tâches dans l'ordre
# ==============================================================================

set -euo pipefail

REPO_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# --- Couleurs & affichage -----------------------------------------------------
if [ -t 1 ] && [ -z "${NO_COLOR:-}" ]; then
    C_RESET=$'\033[0m'
    C_BOLD=$'\033[1m'
    C_DIM=$'\033[2m'
    C_GREEN=$'\033[0;32m'
    C_YELLOW=$'\033[0;33m'
    C_BLUE=$'\033[0;34m'
    C_CYAN=$'\033[0;36m'
    C_RED=$'\033[0;31m'
else
    C_RESET="" C_BOLD="" C_DIM="" C_GREEN="" C_YELLOW="" C_BLUE="" C_CYAN="" C_RED=""
fi

# --- Options CLI --------------------------------------------------------------
PROFILE="auto"
ONLY_TAGS=""
SKIP_TAGS=""
DRY_RUN=0
DEPLOY_MODE="symlink"   # symlink | copy
KEEP_GOING=0
LIST_ONLY=0

# --- Compteurs PLAY RECAP -----------------------------------------------------
CNT_OK=0
CNT_CHANGED=0
CNT_SKIPPED=0
CNT_DRYRUN=0
CNT_FAILED=0

declare -a NOTES=()

# Ordre canonique d'exécution de toutes les tâches
ALL_TASKS=(
    "dnf"
    "packages"
    "dotfiles"
    "fonts"
    "runtimes"
    "kde"
    "tmux"
    "flatpak"
    "ai"
    "msi-archiver"
    "keyboard-fr"
    "keyboard-en"
)

# --- Détection de l'environnement ---------------------------------------------
IS_WSL=0
if [ -n "${WSL_DISTRO_NAME:-}" ] || grep -qiE '(microsoft|wsl)' /proc/version 2>/dev/null; then
    IS_WSL=1
fi

DISTRO_ID="unknown"
if [ -r /etc/os-release ]; then
    # shellcheck disable=SC1091
    DISTRO_ID="$(. /etc/os-release && echo "${ID:-unknown}")"
fi

PKG_MGR="unknown"
if command -v dnf >/dev/null 2>&1; then
    PKG_MGR="dnf"
elif command -v apt-get >/dev/null 2>&1; then
    PKG_MGR="apt"
elif command -v pacman >/dev/null 2>&1; then
    PKG_MGR="pacman"
fi

HAS_KDE=0
if [ "$IS_WSL" -eq 0 ] && { [[ "${XDG_CURRENT_DESKTOP:-}" == *"KDE"* ]] || command -v plasmashell >/dev/null 2>&1 || command -v konsole >/dev/null 2>&1; }; then
    HAS_KDE=1
fi

# --- Aide & liste -------------------------------------------------------------
usage() {
    cat <<EOF
${C_BOLD}Usage :${C_RESET} ./apply.sh [OPTIONS]

Orchestrateur idempotent façon Ansible pour déployer ces dotfiles Linux
(Fedora bare-metal, KDE Plasma 6, WSL, tmux, etc.) dans le bon ordre.

${C_BOLD}Options :${C_RESET}
  -p, --profile <nom>     Profil à appliquer (défaut : auto)
                          Valeurs : auto, fedora, fedora-full, fedora-msi, wsl, minimal
  -t, --tags <t1,t2,...>  Exécute uniquement les tâches listées (alias : --only)
  -s, --skip <t1,t2,...>  Ignore les tâches listées
  -n, --dry-run, --check  Mode simulation : affiche les actions sans rien modifier
      --copy              Copie les dotfiles au lieu de créer des liens symboliques
      --keep-going        Continue même si une tâche échoue
  -l, --list              Affiche les profils et l'ordre des tâches puis quitte
  -h, --help              Affiche cette aide

${C_BOLD}Exemples :${C_RESET}
  ./apply.sh                                  # Auto-détection (Fedora ou WSL)
  ./apply.sh --dry-run                        # Vérifie ce qui serait appliqué
  ./apply.sh --profile fedora-full            # Fedora + IA locale (Ollama/Cline)
  ./apply.sh --profile fedora-msi             # Fedora + archivage HDD MSI
  ./apply.sh --tags dotfiles,kde,tmux         # Relance uniquement ces 3 étapes
  ./apply.sh --skip flatpak                   # Tout sauf les apps Flatpak
  ./apply.sh --tags keyboard-fr               # Passe le clavier + LUKS en AZERTY
EOF
}

list_tasks() {
    cat <<EOF
${C_BOLD}Profils disponibles :${C_RESET}
  auto         Détecte l'environnement (WSL -> wsl, Fedora -> fedora, autre -> minimal)
  fedora       dnf, packages, dotfiles, fonts, runtimes, kde, tmux, flatpak
  fedora-full  fedora + ai (Ollama + Cline VS Code / IntelliJ)
  fedora-msi   fedora + msi-archiver (systemd user timer vers /mnt/HDD)
  wsl          packages, dotfiles, runtimes, tmux
  minimal      packages, dotfiles, tmux

${C_BOLD}Tâches dans leur ordre d'exécution :${C_RESET}
  1. dnf           Déploie /etc/dnf/dnf.conf (Fedora bare-metal)
  2. packages      Installe zsh, oh-my-posh, git, curl, wget, neovim, rsync, unzip, tmux + shell zsh
  3. dotfiles      Déploie ~/.zshrc et ~/.config/zsh/{aliases.cfg,env.cfg,zen.toml}
  4. fonts         Installe JetBrainsMonoNL Nerd Font (desktop Linux)
  5. runtimes      Installe SDKMAN! et nvm (sans polluer ~/.zshrc)
  6. kde           Applique le thème KDE Plasma 6 Tokyo Night + Konsole + HTML Clock
  7. tmux          Configure ~/.tmux.conf + intégration Konsole (keytab, profils, raccourcis)
  8. flatpak       Ajoute Flathub et installe les apps Flatpak par défaut
  9. ai            [opt-in] Modèle Ollama qwen3.5:9b + plugin Cline (VS Code / IntelliJ)
 10. msi-archiver  [opt-in] Active le timer systemd utilisateur d'archivage vers /mnt/HDD
 11. keyboard-fr   [opt-in] Bascule clavier session + système + initramfs/LUKS en AZERTY
 12. keyboard-en   [opt-in] Bascule clavier session + système + initramfs/LUKS en QWERTY

${C_DIM}Note : Les drivers Nvidia (Linux/Fedora/nvidia/readme.md) nécessitent un reboot MOK
Secure Boot et restent volontairement hors chaînage automatique.${C_RESET}
EOF
}

# --- Parsing des arguments ----------------------------------------------------
while [ $# -gt 0 ]; do
    case "$1" in
        -p|--profile)
            PROFILE="${2:?Valeur manquante pour $1}"
            shift 2
            ;;
        -t|--tags|--only)
            ONLY_TAGS="${2:?Valeur manquante pour $1}"
            shift 2
            ;;
        -s|--skip)
            SKIP_TAGS="${2:?Valeur manquante pour $1}"
            shift 2
            ;;
        -n|--dry-run|--check)
            DRY_RUN=1
            shift
            ;;
        --copy)
            DEPLOY_MODE="copy"
            shift
            ;;
        --keep-going)
            KEEP_GOING=1
            shift
            ;;
        -l|--list)
            LIST_ONLY=1
            shift
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            echo "${C_RED}[X] Option inconnue : $1${C_RESET}" >&2
            echo "Utilisez './apply.sh --help' pour voir les options." >&2
            exit 1
            ;;
    esac
done

if [ "$LIST_ONLY" -eq 1 ]; then
    list_tasks
    exit 0
fi

# --- Helpers Ansible-like -----------------------------------------------------
csv_contains() {
    local csv="$1" needle="$2"
    [[ ",${csv}," == *",${needle},"* ]]
}

task_header() {
    local tag="$1" desc="$2"
    printf '\n%sTASK [%s]%s — %s\n' "$C_BOLD$C_CYAN" "$tag" "$C_RESET" "$desc"
}

status_ok()      { CNT_OK=$((CNT_OK + 1));           printf '  %s[OK]%s %s\n'      "$C_GREEN"  "$C_RESET" "$1"; }
status_changed() { CNT_CHANGED=$((CNT_CHANGED + 1)); printf '  %s[CHANGED]%s %s\n' "$C_YELLOW" "$C_RESET" "$1"; }
status_skipped() { CNT_SKIPPED=$((CNT_SKIPPED + 1)); printf '  %s[SKIPPED]%s %s\n' "$C_BLUE"   "$C_RESET" "$1"; }
status_dryrun()  { CNT_DRYRUN=$((CNT_DRYRUN + 1));   printf '  %s[DRY-RUN]%s %s\n' "$C_CYAN"   "$C_RESET" "$1"; }
status_failed()  { CNT_FAILED=$((CNT_FAILED + 1));   printf '  %s[FAILED]%s %s\n'  "$C_RED"    "$C_RESET" "$1" >&2; }

info() {
    printf '  %s->%s %s\n' "$C_DIM" "$C_RESET" "$1"
}

add_note() {
    NOTES+=("$1")
}

# Déploie un fichier (symlink ou copie) avec sauvegarde .bak si différent
# Retourne : 0 si changé/dry-run, 2 si déjà OK
deploy_file() {
    local src="$1" dst="$2"
    local dst_dir
    dst_dir="$(dirname "$dst")"

    if [ ! -f "$src" ]; then
        echo "Fichier source introuvable : $src" >&2
        return 1
    fi

    if [ "$DEPLOY_MODE" = "symlink" ]; then
        if [ -L "$dst" ] && [ "$(readlink -f "$dst")" = "$(readlink -f "$src")" ]; then
            info "Déjà lié : $dst -> $src"
            return 2
        fi
        if [ "$DRY_RUN" -eq 1 ]; then
            info "Créerait le lien : $dst -> $src"
            return 0
        fi
        mkdir -p "$dst_dir"
        if [ -e "$dst" ] && [ ! -L "$dst" ]; then
            local bak="${dst}.bak.$(date +%Y%m%d%H%M%S)"
            mv "$dst" "$bak"
            info "Sauvegarde de l'existant : $bak"
        fi
        ln -sfn "$src" "$dst"
        info "Lié : $dst -> $src"
        return 0
    else
        if [ -f "$dst" ] && [ ! -L "$dst" ] && cmp -s "$src" "$dst"; then
            info "Déjà à jour : $dst"
            return 2
        fi
        if [ "$DRY_RUN" -eq 1 ]; then
            info "Copierait : $src -> $dst"
            return 0
        fi
        mkdir -p "$dst_dir"
        if [ -e "$dst" ] || [ -L "$dst" ]; then
            local bak="${dst}.bak.$(date +%Y%m%d%H%M%S)"
            mv "$dst" "$bak"
            info "Sauvegarde de l'existant : $bak"
        fi
        cp "$src" "$dst"
        info "Copié : $src -> $dst"
        return 0
    fi
}

# --- Résolution du profil & de la liste de tâches -----------------------------
resolve_profile() {
    if [ "$PROFILE" = "auto" ]; then
        if [ "$IS_WSL" -eq 1 ]; then
            PROFILE="wsl"
        elif [ "$DISTRO_ID" = "fedora" ]; then
            PROFILE="fedora"
        else
            PROFILE="minimal"
        fi
    fi

    case "$PROFILE" in
        fedora)      echo "dnf,packages,dotfiles,fonts,runtimes,kde,tmux,flatpak" ;;
        fedora-full) echo "dnf,packages,dotfiles,fonts,runtimes,kde,tmux,flatpak,ai" ;;
        fedora-msi)  echo "dnf,packages,dotfiles,fonts,runtimes,kde,tmux,flatpak,msi-archiver" ;;
        wsl)         echo "packages,dotfiles,runtimes,tmux" ;;
        minimal)     echo "packages,dotfiles,tmux" ;;
        *)
            echo "${C_RED}[X] Profil inconnu : $PROFILE${C_RESET}" >&2
            echo "Profils valides : auto, fedora, fedora-full, fedora-msi, wsl, minimal" >&2
            exit 1
            ;;
    esac
}

# --- Définition des tâches ----------------------------------------------------

task_dnf() {
    task_header "dnf" "Configuration optimisée /etc/dnf/dnf.conf"

    if [ "$IS_WSL" -eq 1 ] || [ "$PKG_MGR" != "dnf" ]; then
        status_skipped "Réservé à Fedora bare-metal (détecté : distro=$DISTRO_ID, wsl=$IS_WSL)."
        return 0
    fi

    local src="$REPO_DIR/Linux/Fedora/dnf/dnf.conf"
    local dst="/etc/dnf/dnf.conf"

    if [ -f "$dst" ] && cmp -s "$src" "$dst"; then
        status_ok "$dst est déjà synchronisé."
        return 0
    fi

    if [ "$DRY_RUN" -eq 1 ]; then
        status_dryrun "Déploierait $src vers $dst (avec sauvegarde .bak)."
        return 0
    fi

    if [ -f "$dst" ]; then
        local bak="${dst}.bak.$(date +%Y%m%d%H%M%S)"
        sudo cp "$dst" "$bak"
        info "Sauvegarde créée : $bak"
    fi
    sudo cp "$src" "$dst"
    status_changed "$dst mis à jour."
}

task_packages() {
    task_header "packages" "Paquets de base, Oh My Posh et shell par défaut Zsh"

    local changed=0
    local missing_pkgs=()

    # Paquets CLI de base (commande -> paquet)
    local checks=(
        "zsh:zsh"
        "git:git"
        "curl:curl"
        "wget:wget"
        "nvim:neovim"
        "rsync:rsync"
        "unzip:unzip"
        "zip:zip"
        "tmux:tmux"
    )

    local pair cmd pkg
    for pair in "${checks[@]}"; do
        cmd="${pair%%:*}"
        pkg="${pair##*:}"
        if ! command -v "$cmd" >/dev/null 2>&1; then
            missing_pkgs+=("$pkg")
        fi
    done

    if [ "${#missing_pkgs[@]}" -gt 0 ]; then
        if [ "$DRY_RUN" -eq 1 ]; then
            info "Installerait via $PKG_MGR : ${missing_pkgs[*]}"
            changed=1
        else
            info "Installation via $PKG_MGR : ${missing_pkgs[*]}"
            case "$PKG_MGR" in
                dnf)    sudo dnf install -y "${missing_pkgs[@]}" ;;
                apt)    sudo apt-get update && sudo apt-get install -y "${missing_pkgs[@]}" ;;
                pacman) sudo pacman -S --noconfirm "${missing_pkgs[@]}" ;;
                *)
                    status_failed "Gestionnaire de paquets non supporté : $PKG_MGR"
                    return 1
                    ;;
            esac
            changed=1
        fi
    else
        info "Tous les paquets de base sont déjà installés."
    fi

    # Oh My Posh
    if ! command -v oh-my-posh >/dev/null 2>&1 && [ ! -x "$HOME/.local/bin/oh-my-posh" ]; then
        if [ "$DRY_RUN" -eq 1 ]; then
            info "Installerait oh-my-posh"
            changed=1
        else
            if [ "$PKG_MGR" = "dnf" ] && [ "$IS_WSL" -eq 0 ] && sudo dnf install -y oh-my-posh 2>/dev/null; then
                info "oh-my-posh installé via DNF."
            else
                mkdir -p "$HOME/.local/bin"
                curl -fsSL https://ohmyposh.dev/install.sh | bash -s -- -d "$HOME/.local/bin"
                info "oh-my-posh installé dans ~/.local/bin."
            fi
            changed=1
        fi
    else
        info "oh-my-posh déjà présent."
    fi

    # Shell par défaut : zsh
    local zsh_bin current_shell
    zsh_bin="$(command -v zsh || true)"
    current_shell="$(getent passwd "$USER" 2>/dev/null | cut -d: -f7 || echo "${SHELL:-}")"
    if [ -n "$zsh_bin" ] && [ "$current_shell" != "$zsh_bin" ]; then
        if [ "$DRY_RUN" -eq 1 ]; then
            info "Changerait le shell par défaut ($current_shell -> $zsh_bin)"
            changed=1
        else
            info "Passage du shell par défaut à $zsh_bin..."
            if chsh -s "$zsh_bin"; then
                add_note "Ouvrez une nouvelle session (ou reconnectez-vous) pour activer Zsh par défaut."
                changed=1
            else
                add_note "Impossible de lancer chsh automatiquement : lancez 'chsh -s $zsh_bin' manuellement."
            fi
        fi
    elif [ -n "$zsh_bin" ]; then
        info "Zsh est déjà le shell par défaut ($current_shell)."
    fi

    if [ "$changed" -eq 0 ]; then
        status_ok "Paquets de base, Oh My Posh et Zsh déjà en place."
    elif [ "$DRY_RUN" -eq 1 ]; then
        status_dryrun "Installerait les paquets manquants / configurait Zsh."
    else
        status_changed "Paquets de base / Oh My Posh / Zsh configurés."
    fi
}

task_dotfiles() {
    task_header "dotfiles" "Déploiement de la configuration Zsh (mode : $DEPLOY_MODE)"

    local changed=0
    local rc=0
    local mappings=()

    if [ "$IS_WSL" -eq 1 ] || [ "$PROFILE" = "wsl" ]; then
        info "Cible : profil WSL (Linux/WSL/env)"
        mappings=(
            "$REPO_DIR/Linux/WSL/env/.zshrc:$HOME/.zshrc"
            "$REPO_DIR/Linux/WSL/env/aliases.cfg:$HOME/.config/zsh/aliases.cfg"
            "$REPO_DIR/Linux/WSL/env/env.cfg:$HOME/.config/zsh/env.cfg"
            "$REPO_DIR/Linux/WSL/env/zen.toml:$HOME/.config/zsh/zen.toml"
        )
    else
        info "Cible : profil Fedora/Linux (Linux/Fedora/conf)"
        mappings=(
            "$REPO_DIR/Linux/Fedora/conf/.zshrc:$HOME/.zshrc"
            "$REPO_DIR/Linux/Fedora/conf/.config/zsh/aliases.cfg:$HOME/.config/zsh/aliases.cfg"
            "$REPO_DIR/Linux/Fedora/conf/.config/zsh/env.cfg:$HOME/.config/zsh/env.cfg"
            "$REPO_DIR/Linux/Fedora/conf/.config/zsh/zen.toml:$HOME/.config/zsh/zen.toml"
        )
    fi

    local item src dst
    for item in "${mappings[@]}"; do
        src="${item%%:*}"
        dst="${item##*:}"
        rc=0
        deploy_file "$src" "$dst" || rc=$?
        if [ "$rc" -eq 0 ]; then
            changed=1
        elif [ "$rc" -ne 2 ]; then
            status_failed "Échec du déploiement de $dst"
            return 1
        fi
    done

    if [ "$changed" -eq 0 ]; then
        status_ok "Tous les dotfiles Zsh sont déjà à jour."
    elif [ "$DRY_RUN" -eq 1 ]; then
        status_dryrun "Déploierait les dotfiles Zsh ($DEPLOY_MODE)."
    else
        status_changed "Dotfiles Zsh déployés ($DEPLOY_MODE)."
    fi
}

task_fonts() {
    task_header "fonts" "Police JetBrainsMonoNL Nerd Font"

    if [ "$IS_WSL" -eq 1 ]; then
        status_skipped "Non nécessaire sous WSL (la police se configure dans Windows Terminal)."
        return 0
    fi

    local font_dir="$HOME/.local/share/fonts"
    local font_file="$font_dir/JetBrainsMonoNLNerdFont-Regular.ttf"
    local font_url="https://raw.githubusercontent.com/ryanoasis/nerd-fonts/master/patched-fonts/JetBrainsMono/NoLigatures/Regular/JetBrainsMonoNLNerdFont-Regular.ttf"

    if [ -s "$font_file" ]; then
        status_ok "JetBrainsMonoNL Nerd Font déjà installée."
        return 0
    fi

    if [ "$DRY_RUN" -eq 1 ]; then
        status_dryrun "Téléchargerait JetBrainsMonoNLNerdFont-Regular.ttf et lancerait fc-cache."
        return 0
    fi

    mkdir -p "$font_dir"
    curl -fsSL -o "$font_file" "$font_url"
    if command -v fc-cache >/dev/null 2>&1; then
        fc-cache -f "$font_dir"
    fi
    status_changed "JetBrainsMonoNL Nerd Font installée et cache polices rafraîchi."
}

task_runtimes() {
    task_header "runtimes" "Runtimes de développement (SDKMAN! et nvm)"

    local changed=0

    # SDKMAN! (rcupdate=false car env.cfg charge déjà SDKMAN)
    if [ -d "$HOME/.sdkman" ]; then
        info "SDKMAN! déjà installé (~/.sdkman)."
    elif [ "$DRY_RUN" -eq 1 ]; then
        info "Installerait SDKMAN! dans ~/.sdkman"
        changed=1
    else
        info "Installation de SDKMAN!..."
        curl -fsSL "https://get.sdkman.io?rcupdate=false" | bash
        changed=1
    fi

    # nvm (PROFILE=/dev/null car env.cfg charge déjà nvm)
    if [ -d "$HOME/.nvm" ]; then
        info "nvm déjà installé (~/.nvm)."
    elif [ "$DRY_RUN" -eq 1 ]; then
        info "Installerait nvm dans ~/.nvm"
        changed=1
    else
        info "Installation de nvm (v0.40.3)..."
        curl -fsSL "https://raw.githubusercontent.com/nvm-sh/nvm/v0.40.3/install.sh" | PROFILE=/dev/null bash
        changed=1
    fi

    if [ "$changed" -eq 0 ]; then
        status_ok "SDKMAN! et nvm déjà installés."
    elif [ "$DRY_RUN" -eq 1 ]; then
        status_dryrun "Installerait SDKMAN! / nvm."
    else
        status_changed "Runtimes installés (pensez à relancer le shell puis 'nvm install --lts' / 'sdk install java')."
    fi
}

task_kde() {
    task_header "kde" "Thème KDE Plasma 6 Tokyo Night, Konsole 80 % et HTML Clock"

    if [ "$HAS_KDE" -eq 0 ] && ! csv_contains "$ONLY_TAGS" "kde"; then
        status_skipped "Environnement KDE Plasma / Konsole non détecté."
        return 0
    fi

    local script="$REPO_DIR/Linux/Fedora/scripts/setup-kde-tokyonight.sh"
    if [ "$DRY_RUN" -eq 1 ]; then
        status_dryrun "Exécuterait $script"
        return 0
    fi

    bash "$script"
    status_changed "Configuration KDE Plasma 6 / Konsole / HTML Clock appliquée."
    add_note "Si le widget 'HTML Clock' n'est pas encore sur votre panneau KDE, ajoutez-le puis relancez './apply.sh --tags kde'."
}

task_tmux() {
    task_header "tmux" "Configuration tmux (style Windows Terminal) + intégration Konsole"

    local script="$REPO_DIR/Linux/scripts/setup-tmux.sh"
    if [ "$DRY_RUN" -eq 1 ]; then
        status_dryrun "Exécuterait $script"
        return 0
    fi

    bash "$script"
    status_changed "Configuration tmux + intégration Konsole appliquée."
}

task_flatpak() {
    task_header "flatpak" "Applications Flatpak par défaut (Flathub)"

    if [ "$IS_WSL" -eq 1 ] || ! command -v flatpak >/dev/null 2>&1; then
        status_skipped "Flatpak non disponible ou environnement WSL."
        return 0
    fi

    local apps=(
        "net.davidotek.pupgui2"
        "com.bitwarden.desktop"
        "com.spotify.Client"
        "md.obsidian.Obsidian"
        "org.signal.Signal"
        "org.gnome.World.PikaBackup"
    )

    local installed missing=() app
    installed="$(flatpak list --app --columns=application 2>/dev/null || true)"
    for app in "${apps[@]}"; do
        if ! grep -Fxq "$app" <<< "$installed"; then
            missing+=("$app")
        fi
    done

    if [ "${#missing[@]}" -eq 0 ]; then
        status_ok "Toutes les applications Flatpak sont déjà installées."
        return 0
    fi

    if [ "$DRY_RUN" -eq 1 ]; then
        status_dryrun "Configurerait Flathub et installerait : ${missing[*]}"
        return 0
    fi

    flatpak remote-add --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo
    flatpak install -y flathub "${missing[@]}"
    status_changed "Applications Flatpak installées : ${missing[*]}"
}

task_ai() {
    task_header "ai" "Agents IA locaux (Ollama qwen3.5:9b + Cline VS Code / IntelliJ)"

    local changed=0
    local found_any=0

    if command -v ollama >/dev/null 2>&1; then
        found_any=1
        if ollama list 2>/dev/null | awk '{print $1}' | grep -q '^qwen3\.5:9b$'; then
            info "Modèle Ollama qwen3.5:9b déjà présent."
        elif [ "$DRY_RUN" -eq 1 ]; then
            info "Téléchargerait le modèle Ollama qwen3.5:9b"
            changed=1
        else
            ollama pull qwen3.5:9b
            changed=1
        fi
    else
        info "ollama non détecté (ignoré)."
    fi

    if command -v code >/dev/null 2>&1; then
        found_any=1
        if code --list-extensions 2>/dev/null | grep -qi '^saoudrizwan\.claude-dev$'; then
            info "Extension VS Code Cline déjà installée."
        elif [ "$DRY_RUN" -eq 1 ]; then
            info "Installerait l'extension VS Code saoudrizwan.claude-dev"
            changed=1
        else
            code --install-extension saoudrizwan.claude-dev
            changed=1
        fi
    else
        info "VS Code (code) non détecté (ignoré)."
    fi

    if command -v idea >/dev/null 2>&1; then
        found_any=1
        if [ "$DRY_RUN" -eq 1 ]; then
            info "Installerait le plugin IntelliJ bot.cline"
            changed=1
        else
            idea installPlugins bot.cline
            changed=1
        fi
    else
        info "IntelliJ IDEA (idea) non détecté (ignoré)."
    fi

    if [ "$found_any" -eq 0 ]; then
        status_skipped "Aucun outil cible détecté (ollama / code / idea)."
    elif [ "$changed" -eq 0 ]; then
        status_ok "Outils IA locaux déjà configurés."
    elif [ "$DRY_RUN" -eq 1 ]; then
        status_dryrun "Configurerait Ollama / Cline."
    else
        status_changed "Outils IA locaux configurés."
    fi
}

task_msi_archiver() {
    task_header "msi-archiver" "Service systemd utilisateur d'archivage vers /mnt/HDD (MSI)"

    if [ "$IS_WSL" -eq 1 ] || ! command -v systemctl >/dev/null 2>&1; then
        status_skipped "systemd non disponible ou WSL."
        return 0
    fi

    if ! mountpoint -q /mnt/HDD 2>/dev/null; then
        add_note "/mnt/HDD n'est pas monté actuellement : le timer archiver.timer échouera tant que /mnt/HDD ne sera pas monté (garde-fou actif dans archiver.sh)."
    fi

    if [ "$REPO_DIR" != "$HOME/Lab/dotfiles" ]; then
        add_note "Attention : archiver.service pointe vers %h/Lab/dotfiles/Linux/hardware/MSI/scripts/archiver.sh (repo actuel : $REPO_DIR)."
    fi

    local unit_dir="$HOME/.config/systemd/user"
    local svc_src="$REPO_DIR/Linux/hardware/MSI/system.d/archive/archiver.service"
    local tmr_src="$REPO_DIR/Linux/hardware/MSI/system.d/archive/archiver.timer"
    local script_src="$REPO_DIR/Linux/hardware/MSI/scripts/archiver.sh"

    if [ "$DRY_RUN" -eq 1 ]; then
        status_dryrun "Lierait archiver.service + archiver.timer dans $unit_dir et activerait archiver.timer."
        return 0
    fi

    chmod +x "$script_src"
    mkdir -p "$unit_dir"
    ln -sfn "$svc_src" "$unit_dir/archiver.service"
    ln -sfn "$tmr_src" "$unit_dir/archiver.timer"
    systemctl --user daemon-reload
    systemctl --user enable --now archiver.timer
    status_changed "Service et timer systemd archiver.timer activés."
}

task_keyboard_fr() {
    task_header "keyboard-fr" "Passage clavier (session + système + initramfs/LUKS) en FR (AZERTY)"
    local script="$REPO_DIR/Linux/Fedora/scripts/switch-fr.sh"
    if [ "$DRY_RUN" -eq 1 ]; then
        status_dryrun "Exécuterait $script"
        return 0
    fi
    bash "$script"
    status_changed "Clavier configuré en FR (AZERTY)."
}

task_keyboard_en() {
    task_header "keyboard-en" "Passage clavier (session + système + initramfs/LUKS) en US (QWERTY)"
    local script="$REPO_DIR/Linux/Fedora/scripts/switch-en.sh"
    if [ "$DRY_RUN" -eq 1 ]; then
        status_dryrun "Exécuterait $script"
        return 0
    fi
    bash "$script"
    status_changed "Clavier configuré en US (QWERTY)."
}

# --- Exécution principale -----------------------------------------------------
if [ "$PROFILE" = "auto" ]; then
    if [ "$IS_WSL" -eq 1 ]; then
        PROFILE="wsl"
    elif [ "$DISTRO_ID" = "fedora" ]; then
        PROFILE="fedora"
    else
        PROFILE="minimal"
    fi
fi

PROFILE_TASKS="$(resolve_profile)"

# Valider les tags demandés dans --tags / --skip
validate_csv_tags() {
    local csv="$1" opt="$2"
    [ -z "$csv" ] && return 0
    local IFS=',' t known found
    for t in $csv; do
        found=0
        for known in "${ALL_TASKS[@]}"; do
            if [ "$t" = "$known" ]; then
                found=1
                break
            fi
        done
        if [ "$found" -eq 0 ]; then
            echo "${C_RED}[X] Tag inconnu dans $opt : '$t'${C_RESET}" >&2
            echo "Utilisez './apply.sh --list' pour voir les tags valides." >&2
            exit 1
        fi
    done
}

validate_csv_tags "$ONLY_TAGS" "--tags"
validate_csv_tags "$SKIP_TAGS" "--skip"

printf '%s==============================================================================%s\n' "$C_BOLD" "$C_RESET"
printf '%sPLAY [dotfiles]%s  host=%s  distro=%s  wsl=%s  kde=%s  profile=%s  mode=%s%s\n' \
    "$C_BOLD$C_CYAN" "$C_RESET" \
    "$(hostname 2>/dev/null || echo localhost)" \
    "$DISTRO_ID" "$IS_WSL" "$HAS_KDE" "$PROFILE" "$DEPLOY_MODE" \
    "$([ "$DRY_RUN" -eq 1 ] && echo "  [DRY-RUN]" || echo "")"
printf '%s==============================================================================%s\n' "$C_BOLD" "$C_RESET"

run_task() {
    local tag="$1"
    local fn="task_${tag//-/_}"
    if "$fn"; then
        return 0
    else
        status_failed "La tâche '$tag' a échoué."
        if [ "$KEEP_GOING" -eq 0 ]; then
            return 1
        fi
        return 0
    fi
}

print_recap() {
    printf '\n%s==============================================================================%s\n' "$C_BOLD" "$C_RESET"
    printf '%sPLAY RECAP%s\n' "$C_BOLD$C_CYAN" "$C_RESET"
    printf '  %sok=%d%s  %schanged=%d%s  %sskipped=%d%s  %sdry-run=%d%s  %sfailed=%d%s\n' \
        "$C_GREEN"  "$CNT_OK"      "$C_RESET" \
        "$C_YELLOW" "$CNT_CHANGED" "$C_RESET" \
        "$C_BLUE"   "$CNT_SKIPPED" "$C_RESET" \
        "$C_CYAN"   "$CNT_DRYRUN"  "$C_RESET" \
        "$C_RED"    "$CNT_FAILED"  "$C_RESET"

    if [ "${#NOTES[@]}" -gt 0 ]; then
        printf '\n%sNotes / Prochaines étapes :%s\n' "$C_BOLD" "$C_RESET"
        local n
        for n in "${NOTES[@]}"; do
            printf '  • %s\n' "$n"
        done
    fi

    # Rappel Nvidia si GPU Nvidia détecté sur Fedora bare-metal
    if [ "$IS_WSL" -eq 0 ] && [ "$DISTRO_ID" = "fedora" ] && command -v lspci >/dev/null 2>&1; then
        if lspci 2>/dev/null | grep -qi nvidia && ! lsmod 2>/dev/null | grep -q '^nvidia'; then
            printf '\n%sInfo matériel :%s GPU Nvidia détecté sans module chargé.\n' "$C_YELLOW" "$C_RESET"
            printf '  Suivez la procédure dédiée (avec reboot MOK) : Linux/Fedora/nvidia/readme.md\n'
        fi
    fi
    printf '%s==============================================================================%s\n' "$C_BOLD" "$C_RESET"
}

EXIT_CODE=0
for tag in "${ALL_TASKS[@]}"; do
    # Déterminer si la tâche doit tourner
    if [ -n "$ONLY_TAGS" ]; then
        csv_contains "$ONLY_TAGS" "$tag" || continue
    else
        csv_contains "$PROFILE_TASKS" "$tag" || continue
    fi

    if [ -n "$SKIP_TAGS" ] && csv_contains "$SKIP_TAGS" "$tag"; then
        task_header "$tag" "Ignorée via --skip"
        status_skipped "Exclue par --skip."
        continue
    fi

    if ! run_task "$tag"; then
        EXIT_CODE=1
        break
    fi
done

print_recap
exit "$EXIT_CODE"
