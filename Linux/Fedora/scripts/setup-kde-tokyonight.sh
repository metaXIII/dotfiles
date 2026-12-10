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

echo "---"
echo "Terminé ! Lancez aussi ../../scripts/setup-tmux.sh pour l'intégration tmux + Konsole."
