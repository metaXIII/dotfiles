#!/usr/bin/env bash
set -euo pipefail

echo "=== Configuration de tmux (raccourcis style Windows Terminal + Ctrl+(/)) ==="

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
set -s extended-keys on
set -as terminal-features ",xterm*:extkeys,konsole*:extkeys"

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
bind -n 'C-(' split-window -h -c "#{pane_current_path}"   # Ctrl + ( : gauche / droite
bind -n 'C-)' split-window -v -c "#{pane_current_path}"   # Ctrl + ) : haut / bas

# Égaliser la taille des panneaux / Zoomer le panneau actif
bind -n M-E select-layout -E                            # Alt + Maj + E : égaliser
bind -n M-Z resize-pane -Z                              # Alt + Maj + Z : zoom / dézoom

# Défiler tout en haut / revenir tout en bas de l'historique du panneau
bind -n C-Home if-shell -F "#{pane_in_mode}" "send-keys -X history-top" "if-shell -F '#{alternate_on}' 'send-keys C-Home' 'copy-mode -e ; send-keys -X history-top'"
bind -n C-End  if-shell -F "#{pane_in_mode}" "send-keys -X cancel" "if-shell -F '#{alternate_on}' 'send-keys C-End'"

# Garder aussi le dossier courant sur les splits/fenêtres classiques (Ctrl+b)
bind '"' split-window -v -c "#{pane_current_path}"
bind %   split-window -h -c "#{pane_current_path}"
bind c   new-window -c "#{pane_current_path}"

# Recharger cette configuration à chaud avec Ctrl+b r
bind r source-file ~/.tmux.conf \; display-message "tmux.conf rechargé"

# --- Barre de statut discrète & transparence (palette TokyoNight) -------------
set -g window-style "bg=default"
set -g window-active-style "bg=default"
set -g status-position bottom
set -g status-style "bg=default,fg=#c0caf5"
set -g status-left-length 30
set -g status-left "#[fg=#1a1b26,bg=#7aa2f7,bold] #S #[fg=#7aa2f7,bg=default] "
set -g status-right "#[fg=#565f89,bg=default]%H:%M "
setw -g window-status-format " #[fg=#565f89,bg=default]#I:#W "
setw -g window-status-current-format " #[fg=#7aa2f7,bg=default,bold]#I:#W "
set -g pane-border-style "fg=#3b4261,bg=default"
set -g pane-active-border-style "fg=#7aa2f7,bg=default"

# Surcharge dynamique du thème (Tokyo Day / Tokyo Night géré par tokyo-theme)
if-shell '[ -f ~/.config/tmux/theme.conf ]' 'source-file ~/.config/tmux/theme.conf'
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
if [ -n "${TMUX:-}" ] || tmux list-sessions &> /dev/null; then
    tmux source-file "$TMUX_CONF"
    echo "[✓] Configuration rechargée dans la session tmux active."
fi

# 4. Intégration Konsole (KDE) :
#    - keytab tmux.keytab pour transmettre Ctrl+( et Ctrl+) à tmux
#    - profil par défaut lancé directement sous tmux (sans double exit) + profil de secours
#    - libération de Ctrl+( et Ctrl+) dans konsoleui.rc pour éviter les splits Konsole
KONSOLE_DIR="$HOME/.local/share/konsole"
KONSOLE_RC="$HOME/.config/konsolerc"
KONSOLE_UI_RC="$HOME/.local/share/kxmlgui5/konsole/konsoleui.rc"

if command -v konsole &> /dev/null && [ -d "$KONSOLE_DIR" ]; then
    echo "-> Détection de Konsole : configuration keytab, profil et raccourcis..."

    # 4a. Écrire le keytab Konsole (Default XFree 4 + Ctrl+( / Ctrl+))
    KEYTAB_PATH="$KONSOLE_DIR/tmux.keytab"
    cat > "$KEYTAB_PATH" << 'KEYTAB_EOF'
# [tmux.keytab] Basé sur Default (XFree 4) de Konsole + Ctrl+( et Ctrl+) pour tmux

keyboard "Default (XFree 4) + tmux"

# Raccourcis étendus pour tmux (xterm modifyOtherKeys : 40='(', 41=')', 5=Ctrl)
key (+Control : "\E[27;5;40~"
key )+Control : "\E[27;5;41~"

# common keys
key Escape             : "\E"

key Tab   -Shift       : "\t"
key Tab   +Shift+Ansi  : "\E[Z"
key Tab   +Shift-Ansi  : "\t"
key Backtab     +Ansi  : "\E[Z"
key Backtab     -Ansi  : "\t"

key Tab       +Control+Ansi : "\E[27;5;9~"
key Backtab   +Control+Ansi : "\E[27;6;9~"
key Tab       +Control-Ansi : "\t"
key Backtab   +Control-Ansi : "\t"

key Return-Shift-NewLine : "\r"
key Return-Shift+NewLine : "\r\n"
key Return+Shift         : "\EOM"

key Backspace   -Control : "\x7f"
key Backspace  +Control : "\b"

# Arrow keys in VT52 mode
key Up   -Shift-Ansi : "\EA"
key Down -Shift-Ansi : "\EB"
key Right-Shift-Ansi : "\EC"
key Left -Shift-Ansi : "\ED"

# Arrow keys in ANSI mode
key Up    -Shift-AnyMod+Ansi+AppCuKeys : "\EOA"
key Down  -Shift-AnyMod+Ansi+AppCuKeys : "\EOB"
key Right -Shift-AnyMod+Ansi+AppCuKeys : "\EOC"
key Left  -Shift-AnyMod+Ansi+AppCuKeys : "\EOD"

key Up    -Shift-AnyMod+Ansi-AppCuKeys : "\E[A"
key Down  -Shift-AnyMod+Ansi-AppCuKeys : "\E[B"
key Right -Shift-AnyMod+Ansi-AppCuKeys : "\E[C"
key Left  -Shift-AnyMod+Ansi-AppCuKeys : "\E[D"

key Up    -Shift+AnyMod+Ansi           : "\E[1;*A"
key Down  -Shift+AnyMod+Ansi           : "\E[1;*B"
key Right -Shift+AnyMod+Ansi           : "\E[1;*C"
key Left  -Shift+AnyMod+Ansi           : "\E[1;*D"

key Up    +Shift+AppScreen             : "\E[1;*A"
key Down  +Shift+AppScreen             : "\E[1;*B"
key Left  +Shift+AppScreen             : "\E[1;*D"
key Right +Shift+AppScreen             : "\E[1;*C"

key Up    +Shift+Alt-AppScreen         : "\E[1;*A"
key Down  +Shift+Alt-AppScreen         : "\E[1;*B"
key Left  +Shift+Alt-AppScreen         : "\E[1;*D"
key Right +Shift+Alt-AppScreen         : "\E[1;*C"

key Up    +Shift+Ctrl-AppScreen        : "\E[1;*A"
key Down  +Shift+Ctrl-AppScreen        : "\E[1;*B"
key Left  +Shift+Ctrl-AppScreen        : "\E[1;*D"
key Right +Shift+Ctrl-AppScreen        : "\E[1;*C"

# Keypad keys with NumLock Off
key Up    -Shift+Ansi+AppCuKeys+KeyPad : "\EOA"
key Down  -Shift+Ansi+AppCuKeys+KeyPad : "\EOB"
key Right -Shift+Ansi+AppCuKeys+KeyPad : "\EOC"
key Left  -Shift+Ansi+AppCuKeys+KeyPad : "\EOD"

key Up    -Shift+Ansi-AppCuKeys+KeyPad : "\E[A"
key Down  -Shift+Ansi-AppCuKeys+KeyPad : "\E[B"
key Right -Shift+Ansi-AppCuKeys+KeyPad : "\E[C"
key Left  -Shift+Ansi-AppCuKeys+KeyPad : "\E[D"

key Home        -AnyMod+AppCuKeys+KeyPad : "\EOH"
key End         -AnyMod+AppCuKeys+KeyPad : "\EOF"
key Home        -AnyMod-AppCuKeys+KeyPad : "\E[H"
key End         -AnyMod-AppCuKeys+KeyPad : "\E[F"

key Insert        +KeyPad  : "\E[2~"
key Delete        +KeyPad  : "\E[3~"
key PgUp    -Shift+KeyPad  : "\E[5~"
key PgDown  -Shift+KeyPad  : "\E[6~"
key Clear         +KeyPad  : "\E[E"

# other grey PC keys
key Enter+NewLine : "\r\n"
key Enter-NewLine : "\r"

key Home        -AnyMod-AppCuKeys : "\E[H"
key End         -AnyMod-AppCuKeys : "\E[F"
key Home        -AnyMod+AppCuKeys : "\EOH"
key End         -AnyMod+AppCuKeys : "\EOF"
key Home        +AnyMod           : "\E[1;*H"
key End         +AnyMod           : "\E[1;*F"

key Insert      -AnyMod  : "\E[2~"
key Delete      -AnyMod  : "\E[3~"
key Insert      +AnyMod  : "\E[2;*~"
key Delete      +AnyMod  : "\E[3;*~"

key PgUp    -Shift-AnyMod  : "\E[5~"
key PgDown  -Shift-AnyMod  : "\E[6~"
key PgUp    -Shift+AnyMod  : "\E[5;*~"
key PgDown  -Shift+AnyMod  : "\E[6;*~"

key PgUp    +Shift+AppScreen  : "\E[5;*~"
key PgDown  +Shift+AppScreen  : "\E[6;*~"

# Function keys
key F1  -AnyMod  : "\EOP"
key F2  -AnyMod  : "\EOQ"
key F3  -AnyMod  : "\EOR"
key F4  -AnyMod  : "\EOS"
key F5  -AnyMod  : "\E[15~"
key F6  -AnyMod  : "\E[17~"
key F7  -AnyMod  : "\E[18~"
key F8  -AnyMod  : "\E[19~"
key F9  -AnyMod  : "\E[20~"
key F10 -AnyMod  : "\E[21~"
key F11 -AnyMod  : "\E[23~"
key F12 -AnyMod  : "\E[24~"

key F1  +AnyMod  : "\EO*P"
key F2  +AnyMod  : "\EO*Q"
key F3  +AnyMod  : "\EO*R"
key F4  +AnyMod  : "\EO*S"
key F5  +AnyMod  : "\E[15;*~"
key F6  +AnyMod  : "\E[17;*~"
key F7  +AnyMod  : "\E[18;*~"
key F8  +AnyMod  : "\E[19;*~"
key F9  +AnyMod  : "\E[20;*~"
key F10 +AnyMod  : "\E[21;*~"
key F11 +AnyMod  : "\E[23;*~"
key F12 +AnyMod  : "\E[24;*~"

# Work around dead keys
key Space +Control : "\x00"

# Scrollback operations
key Up      -Alt-Ctrl+Shift-AppScreen  : scrollLineUp
key PgUp        -Ctrl+Shift-AppScreen  : scrollPageUp
key PgUp        +Ctrl+Shift-AppScreen  : scrollPromptUp
key Home             +Shift-AppScreen  : scrollUpToTop
key Down    -Alt-Ctrl+Shift-AppScreen  : scrollLineDown
key PgDown      -Ctrl+Shift-AppScreen  : scrollPageDown
key PgDown      +Ctrl+Shift-AppScreen  : scrollPromptDown
key End              +Shift-AppScreen  : scrollDownToBottom
KEYTAB_EOF
    echo "[✓] Keytab Konsole écrit : $KEYTAB_PATH"

    # 4b. Configurer les profils Konsole (profil par défaut + TokyoNight/TokyoDay) et profil de secours
    DEFAULT_PROFILE=""
    if [ -f "$KONSOLE_RC" ]; then
        DEFAULT_PROFILE="$(awk -F= '/^DefaultProfile=/{print $2; exit}' "$KONSOLE_RC")"
    fi

    configure_konsole_tmux_profile() {
        local profile_file="$1"
        local profile_path="$KONSOLE_DIR/$profile_file"
        [ -f "$profile_path" ] || return 0

        # Configurer Command=/usr/bin/tmux
        if grep -q "^Command=${TMUX_BIN}$" "$profile_path"; then
            echo "[i] Le profil Konsole ($profile_file) lance déjà tmux."
        else
            if grep -q '^Command=' "$profile_path"; then
                sed -i "s|^Command=.*|Command=${TMUX_BIN}|" "$profile_path"
            elif grep -q '^\[General\]' "$profile_path"; then
                sed -i "/^\[General\]/a Command=${TMUX_BIN}" "$profile_path"
            else
                printf '\n[General]\nCommand=%s\n' "$TMUX_BIN" >> "$profile_path"
            fi
            echo "[✓] Profil Konsole ($profile_file) configuré pour démarrer sous tmux."
        fi

        # Activer KeyBindings=tmux dans le profil
        if grep -q '^KeyBindings=tmux$' "$profile_path"; then
            echo "[i] Le profil Konsole ($profile_file) utilise déjà KeyBindings=tmux."
        elif grep -q '^KeyBindings=' "$profile_path"; then
            sed -i 's|^KeyBindings=.*|KeyBindings=tmux|' "$profile_path"
            echo "[✓] KeyBindings=tmux mis à jour dans $profile_file."
        elif grep -q '^\[Keyboard\]' "$profile_path"; then
            sed -i '/^\[Keyboard\]/a KeyBindings=tmux' "$profile_path"
            echo "[✓] KeyBindings=tmux ajouté dans $profile_file."
        else
            printf '\n[Keyboard]\nKeyBindings=tmux\n' >> "$profile_path"
            echo "[✓] Section [Keyboard] / KeyBindings=tmux ajoutée dans $profile_file."
        fi
    }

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
            sed -i '/^KeyBindings=tmux$/d' "$FALLBACK_PROFILE"
            echo "[✓] Profil de secours créé : $FALLBACK_PROFILE"
        else
            echo "[i] Profil de secours déjà présent : $FALLBACK_PROFILE"
        fi

        configure_konsole_tmux_profile "$DEFAULT_PROFILE"
        # Appliquer aussi aux profils TokyoNight / TokyoDay pour le switch jour/nuit
        for extra_profile in "TokyoNight.profile" "TokyoDay.profile"; do
            if [ "$extra_profile" != "$DEFAULT_PROFILE" ] && [ -f "$KONSOLE_DIR/$extra_profile" ]; then
                configure_konsole_tmux_profile "$extra_profile"
            fi
        done
    else
        echo "[i] Aucun profil Konsole personnalisé trouvé dans $KONSOLE_DIR."
    fi

    # 4c. Libérer Ctrl+( et Ctrl+) dans konsoleui.rc pour éviter les splits Konsole
    if [ -f "$KONSOLE_UI_RC" ] && command -v python3 &> /dev/null; then
        python3 - "$KONSOLE_UI_RC" << 'PY_EOF'
import sys, xml.etree.ElementTree as ET

path = sys.argv[1]
tree = ET.parse(path)
root = tree.getroot()
props = root.find("ActionProperties")
if props is None:
    props = ET.SubElement(root, "ActionProperties", {"scheme": "Default"})

for action_name in ("split-view-left-right", "split-view-top-bottom"):
    el = next((a for a in props.findall("Action") if a.get("name") == action_name), None)
    if el is None:
        ET.SubElement(props, "Action", {"name": action_name, "shortcut": ""})
    else:
        el.set("shortcut", "")

ET.indent(tree, space=" ")
tree.write(path, encoding="utf-8", xml_declaration=True)
PY_EOF
        echo "[✓] Raccourcis Konsole Ctrl+( et Ctrl+) libérés dans $KONSOLE_UI_RC."
    fi
else
    echo "[i] Konsole non détecté : seule la configuration ~/.tmux.conf a été appliquée."
fi

echo "---"
echo "Terminé ! Fermez puis rouvrez Konsole (ou lancez 'tmux') pour en profiter."
