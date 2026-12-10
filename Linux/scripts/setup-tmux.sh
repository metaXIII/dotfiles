#!/usr/bin/env bash
set -euo pipefail

echo "=== Configuration de tmux (raccourcis style Windows Terminal) ==="

# 1. Installer tmux si absent
if ! command -v tmux &> /dev/null; then
    echo "-> Installation de tmux..."
    if command -v dnf &> /dev/null; then
        sudo dnf install -y tmux
    elif command -v apt-get &> /dev/null; then
        sudo apt-get update && sudo apt-get install -y tmux
    elif command -v pacman &> /dev/null; then
        sudo pacman -S --noconfirm tmux
    else
        echo "[X] Gestionnaire de paquets non reconnu. Installez tmux manuellement."
        exit 1
    fi
    echo "[✓] tmux installé."
else
    echo "[i] tmux est déjà installé ($(tmux -V))."
fi

# 2. Détecter le shell par défaut (zsh prioritaire)
DEFAULT_SHELL="$(command -v zsh || echo "${SHELL:-/bin/bash}")"
TMUX_BIN="$(command -v tmux)"

# 3. Générer ~/.tmux.conf (avec sauvegarde si un fichier différent existe)
TMUX_CONF="$HOME/.tmux.conf"
TMP_CONF="$(mktemp)"
trap 'rm -f "$TMP_CONF"' EXIT

cat > "$TMP_CONF" << EOF
# ==============================================================================
# ~/.tmux.conf — Configuration tmux style Windows Terminal
# ==============================================================================

# --- Shell & affichage --------------------------------------------------------
set -g default-shell ${DEFAULT_SHELL}
set -g default-terminal "tmux-256color"
set -ag terminal-overrides ",xterm-256color:RGB,konsole-256color:RGB"

# Confort & réactivité
set -g mouse on
set -g history-limit 50000
set -sg escape-time 10
set -g focus-events on
set -g set-clipboard on

# Numérotation des fenêtres et panneaux à partir de 1
set -g base-index 1
setw -g pane-base-index 1
set -g renumber-windows on

# --- Raccourcis façon Windows Terminal (sans préfixe Ctrl+b) ------------------

# Redimensionner les panneaux avec Alt + Maj + Flèches
bind -n M-S-Left  resize-pane -L 5
bind -n M-S-Right resize-pane -R 5
bind -n M-S-Up    resize-pane -U 5
bind -n M-S-Down  resize-pane -D 5

# Naviguer entre les panneaux avec Alt + Flèches
bind -n M-Left  select-pane -L
bind -n M-Right select-pane -R
bind -n M-Up    select-pane -U
bind -n M-Down  select-pane -D

# Scinder un panneau (conserve le dossier courant)
bind -n M-D split-window -h -c "#{pane_current_path}"   # Alt + Maj + D : gauche / droite
bind -n M-V split-window -v -c "#{pane_current_path}"   # Alt + Maj + V : haut / bas

# Égaliser la taille des panneaux / Zoomer le panneau actif
bind -n M-E select-layout -E                            # Alt + Maj + E : égaliser
bind -n M-Z resize-pane -Z                              # Alt + Maj + Z : zoom / dézoom

# Garder aussi le dossier courant sur les splits/fenêtres classiques (Ctrl+b)
bind '"' split-window -v -c "#{pane_current_path}"
bind %   split-window -h -c "#{pane_current_path}"
bind c   new-window -c "#{pane_current_path}"

# Recharger cette configuration à chaud avec Ctrl+b r
bind r source-file ~/.tmux.conf \; display-message "tmux.conf rechargé"

# --- Barre de statut discrète (palette TokyoNight) ----------------------------
set -g status-position bottom
set -g status-style "bg=#1a1b26,fg=#c0caf5"
set -g status-left-length 30
set -g status-left "#[fg=#1a1b26,bg=#7aa2f7,bold] #S #[fg=#7aa2f7,bg=#1a1b26] "
set -g status-right "#[fg=#565f89]%H:%M "
setw -g window-status-format " #[fg=#565f89]#I:#W "
setw -g window-status-current-format " #[fg=#7aa2f7,bold]#I:#W "
set -g pane-border-style "fg=#3b4261"
set -g pane-active-border-style "fg=#7aa2f7"
EOF

if [ -f "$TMUX_CONF" ] && cmp -s "$TMP_CONF" "$TMUX_CONF"; then
    echo "[i] $TMUX_CONF est déjà à jour."
else
    if [ -f "$TMUX_CONF" ]; then
        BACKUP="${TMUX_CONF}.bak.$(date +%Y%m%d%H%M%S)"
        cp "$TMUX_CONF" "$BACKUP"
        echo "[i] Ancien ~/.tmux.conf sauvegardé dans $BACKUP"
    fi
    cp "$TMP_CONF" "$TMUX_CONF"
    echo "[✓] $TMUX_CONF écrit (shell par défaut : $DEFAULT_SHELL)."
fi

# Recharger tmux si une session tourne déjà
if [ -n "${TMUX:-}" ]; then
    tmux source-file "$TMUX_CONF"
    echo "[✓] Configuration rechargée dans la session tmux active."
fi

# 4. Intégration Konsole (KDE) : lancer tmux directement au démarrage (sans double exit)
KONSOLE_DIR="$HOME/.local/share/konsole"
KONSOLE_RC="$HOME/.config/konsolerc"

if command -v konsole &> /dev/null && [ -d "$KONSOLE_DIR" ]; then
    echo "-> Détection de Konsole : configuration du profil par défaut..."
    DEFAULT_PROFILE=""
    if [ -f "$KONSOLE_RC" ]; then
        DEFAULT_PROFILE="$(awk -F= '/^DefaultProfile=/{print $2; exit}' "$KONSOLE_RC")"
    fi

    if [ -n "$DEFAULT_PROFILE" ] && [ -f "$KONSOLE_DIR/$DEFAULT_PROFILE" ]; then
        PROFILE_PATH="$KONSOLE_DIR/$DEFAULT_PROFILE"
        PROFILE_BASE="${DEFAULT_PROFILE%.profile}"
        FALLBACK_PROFILE="$KONSOLE_DIR/${PROFILE_BASE}-Zsh.profile"

        # Créer un profil de secours sans tmux s'il n'existe pas encore
        if [ ! -f "$FALLBACK_PROFILE" ]; then
            cp "$PROFILE_PATH" "$FALLBACK_PROFILE"
            if grep -q '^Command=' "$FALLBACK_PROFILE"; then
                sed -i "s|^Command=.*|Command=${DEFAULT_SHELL}|" "$FALLBACK_PROFILE"
            else
                printf '\n[General]\nCommand=%s\n' "$DEFAULT_SHELL" >> "$FALLBACK_PROFILE"
            fi
            if grep -q '^Name=' "$FALLBACK_PROFILE"; then
                sed -i "s|^Name=.*|Name=${PROFILE_BASE} (zsh sans tmux)|" "$FALLBACK_PROFILE"
            fi
            echo "[✓] Profil de secours créé : $FALLBACK_PROFILE"
        else
            echo "[i] Profil de secours déjà présent : $FALLBACK_PROFILE"
        fi

        # Configurer le profil principal pour lancer tmux directement
        if grep -q "^Command=${TMUX_BIN}$" "$PROFILE_PATH"; then
            echo "[i] Le profil Konsole ($DEFAULT_PROFILE) lance déjà tmux."
        else
            if grep -q '^Command=' "$PROFILE_PATH"; then
                sed -i "s|^Command=.*|Command=${TMUX_BIN}|" "$PROFILE_PATH"
            elif grep -q '^\[General\]' "$PROFILE_PATH"; then
                sed -i "/^\[General\]/a Command=${TMUX_BIN}" "$PROFILE_PATH"
            else
                printf '\n[General]\nCommand=%s\n' "$TMUX_BIN" >> "$PROFILE_PATH"
            fi
            echo "[✓] Profil Konsole ($DEFAULT_PROFILE) configuré pour démarrer directement sous tmux."
        fi
    else
        echo "[i] Aucun profil Konsole personnalisé trouvé dans $KONSOLE_DIR (étape Konsole ignorée)."
    fi
else
    echo "[i] Konsole non détecté : seule la configuration ~/.tmux.conf a été appliquée."
fi

echo "---"
echo "Terminé ! Ouvrez une nouvelle fenêtre Konsole (ou lancez 'tmux') pour en profiter."
