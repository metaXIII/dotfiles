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

# 2. Détecter le shell par défaut (zsh prioritaire) — utilisé pour le profil Konsole de secours
DEFAULT_SHELL="$(command -v zsh || echo "${SHELL:-/bin/bash}")"
TMUX_BIN="$(command -v tmux)"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TMUX_SRC_DIR="$(cd "$SCRIPT_DIR/../conf/tmux" && pwd)"

# Remplace un fichier par un lien vers le dépôt (sauvegarde horodatée si c'était un vrai fichier différent)
link_repo_file() {
    local src="$1" dest="$2"
    if [ -L "$dest" ] && [ "$(readlink "$dest")" = "$src" ]; then
        echo "[i] $dest pointe déjà vers le dépôt."
        return 0
    fi
    if [ -e "$dest" ] && [ ! -L "$dest" ] && ! cmp -s "$src" "$dest"; then
        local backup="${dest}.bak.$(date +%Y%m%d%H%M%S)"
        cp "$dest" "$backup"
        echo "[i] Ancien $dest sauvegardé dans $backup"
    fi
    ln -sfn "$src" "$dest"
    echo "[✓] $dest -> $src"
}

# 3. ~/.tmux.conf = lien vers Linux/conf/tmux/tmux.conf du dépôt
TMUX_CONF="$HOME/.tmux.conf"
link_repo_file "$TMUX_SRC_DIR/tmux.conf" "$TMUX_CONF"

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

    # 4a. Keytab Konsole (Default XFree 4 + Ctrl+( / Ctrl+)) = lien vers le dépôt
    link_repo_file "$TMUX_SRC_DIR/tmux.keytab" "$KONSOLE_DIR/tmux.keytab"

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
