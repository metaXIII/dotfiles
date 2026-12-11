#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONF_DIR="$(cd "$SCRIPT_DIR/../conf" && pwd)"
SWITCHER_SCRIPT="$SCRIPT_DIR/switch-kde-theme.sh"

echo "=== Installation du thème KDE Plasma 6 Tokyo Night / Tokyo Day (auto lever/coucher) ==="

# 1. Installer les icônes Papirus, Papirus-Dark et Papirus-Light (via DNF si dispo)
NEED_PAPIRUS=0
if [ ! -d "/usr/share/icons/Papirus-Dark" ] && [ ! -d "$HOME/.local/share/icons/Papirus-Dark" ]; then
    NEED_PAPIRUS=1
fi
if [ ! -d "/usr/share/icons/Papirus-Light" ] && [ ! -d "$HOME/.local/share/icons/Papirus-Light" ]; then
    NEED_PAPIRUS=1
fi

if [ "$NEED_PAPIRUS" -eq 1 ]; then
    if command -v dnf &> /dev/null; then
        echo "-> Installation de papirus-icon-theme, papirus-icon-theme-dark & papirus-icon-theme-light..."
        sudo dnf install -y papirus-icon-theme papirus-icon-theme-dark papirus-icon-theme-light
        echo "[✓] Icônes Papirus (Dark & Light) installées."
    else
        echo "[i] DNF non détecté : installez papirus-icon-theme (dark & light) manuellement."
    fi
else
    echo "[i] Icônes Papirus-Dark & Papirus-Light déjà présentes."
fi

# 2. Copier les schémas de couleurs KDE Plasma 6 (Tokyo Night + Tokyo Day)
mkdir -p "$HOME/.local/share/color-schemes"
cp "$CONF_DIR/.local/share/color-schemes/TokyoNight.colors" "$HOME/.local/share/color-schemes/TokyoNight.colors"
cp "$CONF_DIR/.local/share/color-schemes/TokyoDay.colors" "$HOME/.local/share/color-schemes/TokyoDay.colors"
echo "[✓] Schémas de couleurs TokyoNight.colors et TokyoDay.colors installés."

# 3. Copier les thèmes et profils Konsole Tokyo Night & Tokyo Day (Opacity=0.9, Blur=false)
mkdir -p "$HOME/.local/share/konsole"
cp "$CONF_DIR/.local/share/konsole/TokyoNight.colorscheme" "$HOME/.local/share/konsole/TokyoNight.colorscheme"
cp "$CONF_DIR/.local/share/konsole/TokyoDay.colorscheme" "$HOME/.local/share/konsole/TokyoDay.colorscheme"

if [ ! -f "$HOME/.local/share/konsole/TokyoNight.profile" ]; then
    cp "$CONF_DIR/.local/share/konsole/TokyoNight.profile" "$HOME/.local/share/konsole/TokyoNight.profile"
fi
if [ ! -f "$HOME/.local/share/konsole/TokyoDay.profile" ]; then
    cp "$CONF_DIR/.local/share/konsole/TokyoDay.profile" "$HOME/.local/share/konsole/TokyoDay.profile"
fi

# Définir TokyoNight.profile comme profil Konsole par défaut si aucun n'est encore configuré
KONSOLE_RC="$HOME/.config/konsolerc"
CURRENT_KONSOLE_PROFILE=""
if [ -f "$KONSOLE_RC" ]; then
    CURRENT_KONSOLE_PROFILE="$(awk -F= '/^DefaultProfile=/{print $2; exit}' "$KONSOLE_RC")"
fi
if [ -z "$CURRENT_KONSOLE_PROFILE" ]; then
    if command -v kwriteconfig6 &> /dev/null; then
        kwriteconfig6 --file konsolerc --group "Desktop Entry" --key DefaultProfile "TokyoNight.profile"
    else
        mkdir -p "$HOME/.config"
        printf '[Desktop Entry]\nDefaultProfile=TokyoNight.profile\n' >> "$KONSOLE_RC"
    fi
    echo "[✓] Profil Konsole par défaut initialisé sur TokyoNight.profile."
fi
echo "[✓] Thèmes & profils Konsole TokyoNight / TokyoDay (opacité 90 %, sans flou) installés."

# 4. Copier les fonds d'écran Tokyo Night & Tokyo Day Fuji
mkdir -p "$HOME/Pictures/Wallpapers"
for wp in tokyo-night-fuji.jpg tokyo-day-fuji.jpg; do
    if [ -f "$CONF_DIR/wallpapers/$wp" ]; then
        cp "$CONF_DIR/wallpapers/$wp" "$HOME/Pictures/Wallpapers/$wp"
        echo "[✓] Fond d'écran copié : $HOME/Pictures/Wallpapers/$wp"
    fi
done

# 5. Copier les thèmes dynamiques tmux (Tokyo Night / Tokyo Day)
mkdir -p "$HOME/.config/tmux"
cp "$CONF_DIR/.config/tmux/tokyonight.conf" "$HOME/.config/tmux/tokyonight.conf"
cp "$CONF_DIR/.config/tmux/tokyoday.conf" "$HOME/.config/tmux/tokyoday.conf"
echo "[✓] Palettes tmux TokyoNight / TokyoDay copiées dans ~/.config/tmux/."

# 6. Installer la police Noto Emoji et le widget HTML Clock (com.marcinorlowski.htmlclock)
if command -v rpm &> /dev/null && ! rpm -q google-noto-emoji-fonts &> /dev/null; then
    if command -v dnf &> /dev/null; then
        echo "-> Installation de google-noto-emoji-fonts..."
        sudo dnf install -y google-noto-emoji-fonts
        echo "[✓] Police Noto Emoji installée."
    fi
fi

HTML_CLOCK_ID="com.marcinorlowski.htmlclock"
if command -v kpackagetool6 &> /dev/null; then
    if ! kpackagetool6 --type Plasma/Applet --list 2>/dev/null | grep -qx "$HTML_CLOCK_ID"; then
        echo "-> Téléchargement et installation du widget HTML Clock ($HTML_CLOCK_ID)..."
        if command -v curl &> /dev/null && command -v python3 &> /dev/null; then
            PLASMOID_URL="$(curl -fsSL "https://api.github.com/repos/MarcinOrlowski/html-clock-plasmoid/releases/latest" 2>/dev/null \
                | python3 -c "import json, sys; raw = sys.stdin.read().strip(); assets = json.loads(raw).get('assets', []) if raw else []; print(next((a['browser_download_url'] for a in assets if a['name'].endswith('.plasmoid')), ''))" || true)"
            if [ -n "$PLASMOID_URL" ]; then
                TMP_PLASMOID="$(mktemp --suffix=.plasmoid)"
                if curl -fsSL -o "$TMP_PLASMOID" "$PLASMOID_URL"; then
                    kpackagetool6 --type Plasma/Applet --install "$TMP_PLASMOID"
                    echo "[✓] Widget HTML Clock installé."
                else
                    echo "[!] Échec du téléchargement de HTML Clock ($PLASMOID_URL)."
                fi
                rm -f "$TMP_PLASMOID"
            else
                echo "[!] Impossible de récupérer la dernière release de HTML Clock depuis GitHub."
            fi
        else
            echo "[i] curl/python3 requis pour installer HTML Clock automatiquement."
        fi
    else
        echo "[i] Widget HTML Clock déjà installé."
    fi
fi

# Copier les layouts HTML Clock (nuit & jour) dans ~/.local/share/tokyo-theme/
DATA_DIR="$HOME/.local/share/tokyo-theme"
mkdir -p "$DATA_DIR"
cp "$CONF_DIR/plasma/html-clock-layout.html" "$DATA_DIR/html-clock-layout.html"
cp "$CONF_DIR/plasma/html-clock-layout-day.html" "$DATA_DIR/html-clock-layout-day.html"
echo "[✓] Layouts HTML Clock (Night & Day) copiés dans $DATA_DIR."

# 7. Installer la commande CLI ~/.local/bin/tokyo-theme et la config par défaut
chmod +x "$SWITCHER_SCRIPT"
mkdir -p "$HOME/.local/bin"
ln -sfn "$SWITCHER_SCRIPT" "$HOME/.local/bin/tokyo-theme"
echo "[✓] Commande 'tokyo-theme' installée dans ~/.local/bin/tokyo-theme."

USER_THEME_CONF="$HOME/.config/tokyo-theme.conf"
if [ ! -f "$USER_THEME_CONF" ]; then
    mkdir -p "$HOME/.config"
    cp "$CONF_DIR/.config/tokyo-theme.conf" "$USER_THEME_CONF"
    echo "[✓] Configuration créée : $USER_THEME_CONF"
else
    echo "[i] Configuration existante conservée : $USER_THEME_CONF"
fi

# 8. Installer et activer le timer systemd utilisateur (switch auto lever / coucher de soleil)
SYSTEMD_USER_DIR="$HOME/.config/systemd/user"
mkdir -p "$SYSTEMD_USER_DIR"
cp "$CONF_DIR/.config/systemd/user/tokyo-theme-auto.service" "$SYSTEMD_USER_DIR/tokyo-theme-auto.service"
cp "$CONF_DIR/.config/systemd/user/tokyo-theme-auto.timer" "$SYSTEMD_USER_DIR/tokyo-theme-auto.timer"

if command -v systemctl &> /dev/null && systemctl --user status >/dev/null 2>&1; then
    systemctl --user daemon-reload
    systemctl --user enable --now tokyo-theme-auto.timer
    echo "[✓] Timer systemd 'tokyo-theme-auto.timer' activé (bascule auto lever/coucher de soleil)."
else
    echo "[i] Session systemd --user indisponible : lancez 'systemctl --user enable --now tokyo-theme-auto.timer' depuis votre session KDE."
fi

# 9. Appliquer immédiatement le thème correspondant à l'heure actuelle (Tokyo Day ou Tokyo Night)
"$SWITCHER_SCRIPT" auto --force

# Vérifier si un widget HTML Clock est présent sur un panneau Plasma
QDBUS_BIN="$(command -v qdbus6 || command -v qdbus-qt6 || true)"
if [ -n "$QDBUS_BIN" ]; then
    CLOCK_COUNT="$("$QDBUS_BIN" org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.evaluateScript '
var count = 0;
function check(containers) {
    for (var i = 0; i < containers.length; i++) {
        var widgets = containers[i].widgets();
        for (var j = 0; j < widgets.length; j++) {
            if (widgets[j].type === "com.marcinorlowski.htmlclock") count++;
        }
    }
}
check(panels());
check(desktops());
print(count);
' 2>/dev/null | tr -d '[:space:]' || true)"
    if [ -n "$CLOCK_COUNT" ] && [ "$CLOCK_COUNT" != "0" ]; then
        echo "[✓] Configuration HTML Clock appliquée ($CLOCK_COUNT widget(s) mis à jour)."
    else
        echo "[i] Aucun widget HTML Clock trouvé sur les panneaux : ajoutez 'HTML Clock' au panneau puis relancez 'tokyo-theme auto --force'."
    fi
fi

# 10. Installer et activer le script KWin pour centrer le menu Kickoff au milieu de l'écran
KWIN_SCRIPT_ID="raise-kickoff-menu"
KWIN_SCRIPT_SRC="$CONF_DIR/.local/share/kwin/scripts/$KWIN_SCRIPT_ID"
KWIN_SCRIPT_DST="$HOME/.local/share/kwin/scripts/$KWIN_SCRIPT_ID"
if [ -d "$KWIN_SCRIPT_SRC" ]; then
    mkdir -p "$KWIN_SCRIPT_DST/contents/code"
    cp "$KWIN_SCRIPT_SRC/metadata.json" "$KWIN_SCRIPT_DST/metadata.json"
    cp "$KWIN_SCRIPT_SRC/contents/code/main.js" "$KWIN_SCRIPT_DST/contents/code/main.js"
    if command -v kwriteconfig6 &> /dev/null; then
        kwriteconfig6 --file kwinrc --group Plugins --key "${KWIN_SCRIPT_ID}Enabled" true
    else
        mkdir -p "$HOME/.config"
        if ! grep -q "^${KWIN_SCRIPT_ID}Enabled=" "$HOME/.config/kwinrc" 2>/dev/null; then
            printf '\n[Plugins]\n%sEnabled=true\n' "$KWIN_SCRIPT_ID" >> "$HOME/.config/kwinrc"
        fi
    fi
    if [ -n "$QDBUS_BIN" ]; then
        "$QDBUS_BIN" org.kde.KWin /Scripting org.kde.kwin.Scripting.unloadScript "$KWIN_SCRIPT_ID" >/dev/null 2>&1 || true
        "$QDBUS_BIN" org.kde.KWin /KWin reconfigure >/dev/null 2>&1 || true
    fi
    echo "[✓] Script KWin '$KWIN_SCRIPT_ID' installé et activé (menu Kickoff centré à l'écran)."
fi

echo ""
"$SWITCHER_SCRIPT" status
echo "---"
echo "Terminé ! Commandes utiles : 'tokyo-theme day | night | toggle | auto | status'"
echo "Lancez aussi ../../scripts/setup-tmux.sh pour l'intégration tmux + Konsole."
