#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CONF_DIR="$(cd "$SCRIPT_DIR/../conf" && pwd)"

echo "=== Installation et application du thème KDE Plasma 6 Tokyo Night ==="

# 1. Installer les icônes Papirus-Dark (via DNF si dispo)
if [ ! -d "/usr/share/icons/Papirus-Dark" ] && [ ! -d "$HOME/.local/share/icons/Papirus-Dark" ]; then
    if command -v dnf &> /dev/null; then
        echo "-> Installation de papirus-icon-theme & papirus-icon-theme-dark..."
        sudo dnf install -y papirus-icon-theme papirus-icon-theme-dark
        echo "[✓] Icônes Papirus-Dark installées."
    else
        echo "[i] DNF non détecté : installez papirus-icon-theme manuellement."
    fi
else
    echo "[i] Icônes Papirus-Dark déjà présentes."
fi

# 2. Copier le schéma de couleurs KDE Plasma 6 Tokyo Night
mkdir -p "$HOME/.local/share/color-schemes"
cp "$CONF_DIR/.local/share/color-schemes/TokyoNight.colors" "$HOME/.local/share/color-schemes/TokyoNight.colors"
echo "[✓] Schéma de couleurs TokyoNight.colors installé."

# 3. Copier le thème et profil Konsole Tokyo Night (Opacity=0.8, Blur=false)
mkdir -p "$HOME/.local/share/konsole"
cp "$CONF_DIR/.local/share/konsole/TokyoNight.colorscheme" "$HOME/.local/share/konsole/TokyoNight.colorscheme"
if [ ! -f "$HOME/.local/share/konsole/TokyoNight.profile" ]; then
    cp "$CONF_DIR/.local/share/konsole/TokyoNight.profile" "$HOME/.local/share/konsole/TokyoNight.profile"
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
    echo "[✓] Profil Konsole par défaut défini sur TokyoNight.profile."
fi
echo "[✓] Thème Konsole TokyoNight (opacité 80 %, sans flou) installé."

# 4. Copier le fond d'écran Tokyo Night Fuji
WALLPAPER_SRC="$CONF_DIR/wallpapers/tokyo-night-fuji.jpg"
WALLPAPER_DST="$HOME/Pictures/Wallpapers/tokyo-night-fuji.jpg"
if [ -f "$WALLPAPER_SRC" ]; then
    mkdir -p "$HOME/Pictures/Wallpapers"
    cp "$WALLPAPER_SRC" "$WALLPAPER_DST"
    echo "[✓] Fond d'écran copié dans $WALLPAPER_DST."
fi

# 5. Appliquer en direct sur la session KDE Plasma 6
if command -v plasma-apply-lookandfeel &> /dev/null; then
    plasma-apply-lookandfeel -a org.kde.breezedark.desktop
    plasma-apply-colorscheme TokyoNight
    plasma-apply-desktoptheme default
    echo "[✓] Palette Tokyo Night + thème Plasma adaptatif appliqués."
fi

if [ -x /usr/libexec/plasma-changeicons ] && { [ -d "/usr/share/icons/Papirus-Dark" ] || [ -d "$HOME/.local/share/icons/Papirus-Dark" ]; }; then
    /usr/libexec/plasma-changeicons Papirus-Dark
    echo "[✓] Icônes Papirus-Dark appliquées."
fi

if command -v plasma-apply-wallpaperimage &> /dev/null && [ -f "$WALLPAPER_DST" ]; then
    plasma-apply-wallpaperimage "$WALLPAPER_DST"
    echo "[✓] Fond d'écran Tokyo Night Fuji appliqué."
fi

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
            PLASMOID_URL="$(curl -fsSL "https://api.github.com/repos/MarcinOrlowski/html-clock-plasmoid/releases/latest" \
                | python3 -c "import json, sys; assets = json.load(sys.stdin).get('assets', []); print(next((a['browser_download_url'] for a in assets if a['name'].endswith('.plasmoid')), ''))" || true)"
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

# 7. Appliquer la configuration Tokyo Night sur le widget HTML Clock
HTML_CLOCK_LAYOUT_FILE="$CONF_DIR/plasma/html-clock-layout.html"
QDBUS_BIN="$(command -v qdbus6 || command -v qdbus-qt6 || true)"
if [ -n "$QDBUS_BIN" ] && command -v python3 &> /dev/null && [ -f "$HTML_CLOCK_LAYOUT_FILE" ]; then
    PLASMA_JS="$(python3 - "$HTML_CLOCK_LAYOUT_FILE" <<'PYEOF'
import json, sys
with open(sys.argv[1], "r", encoding="utf-8") as f:
    layout = f.read().rstrip("\n")
layout_js = json.dumps(layout, ensure_ascii=False)
print(f"""
var configured = 0;
function configureWidgets(containers) {{
    for (var i = 0; i < containers.length; i++) {{
        var widgets = containers[i].widgets();
        for (var j = 0; j < widgets.length; j++) {{
            var w = widgets[j];
            if (w.type === "com.marcinorlowski.htmlclock") {{
                w.currentConfigGroup = ["Appearance"];
                w.writeConfig("useUserLayout", true);
                w.writeConfig("useCustomFont", true);
                w.writeConfig("customFont", "JetBrains Mono NL,14,-1,5,400,0,0,0,0,0,0,0,0,0,0,1,,0,0");
                w.currentConfigGroup = ["Layout"];
                w.writeConfig("layout", {layout_js});
                w.currentConfigGroup = ["Locale"];
                w.writeConfig("useSpecificLocaleEnabled", true);
                w.writeConfig("useSpecificLocaleLocaleName", "fr_FR");
                w.reloadConfig();
                configured++;
            }}
        }}
    }}
}}
configureWidgets(panels());
configureWidgets(desktops());
print(configured);
""")
PYEOF
)"
    CONFIGURED_COUNT="$("$QDBUS_BIN" org.kde.plasmashell /PlasmaShell org.kde.PlasmaShell.evaluateScript "$PLASMA_JS" 2>/dev/null | tr -d '[:space:]' || true)"
    if [ -n "$CONFIGURED_COUNT" ] && [ "$CONFIGURED_COUNT" != "0" ]; then
        echo "[✓] Configuration HTML Clock appliquée ($CONFIGURED_COUNT widget(s) mis à jour)."
    else
        echo "[i] Aucun widget HTML Clock trouvé sur les panneaux : ajoutez 'HTML Clock' au panneau puis relancez ce script (layout : $HTML_CLOCK_LAYOUT_FILE)."
    fi
fi

echo "---"
echo "Terminé ! Lancez aussi ../../scripts/setup-tmux.sh pour l'intégration tmux + Konsole."
