#!/usr/bin/env bash
set -euo pipefail

# =============================================================================
# setup-ai.sh — Installation et configuration idempotente de l'IA locale
# (Ollama + service systemd + modèles FIM/Agent + Continue/Cline pour IntelliJ & VS Code)
# =============================================================================

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
AI_DIR="$(cd "$SCRIPT_DIR/../ai" && pwd)"

PROFILE="auto"
DRY_RUN=0
SKIP_SYSTEMD=0
SKIP_MODELS=0
SKIP_PLUGINS=0

usage() {
    cat <<EOF
Usage: $(basename "$0") [OPTIONS]

Configure l'environnement IA locale (Ollama, override systemd, modèles Qwen,
configuration Continue ~/.continue/config.yaml, plugins IntelliJ IDEA & VS Code).

Options:
  --profile <auto|desktop|laptop>
                      Profil matériel (défaut: auto via VRAM GPU)
                      - desktop (>= 12 Go VRAM) : qwen2.5-coder:3b + qwen3.5:9b    (ctx 32768)
                      - laptop  (< 12 Go VRAM)  : qwen2.5-coder:1.5b + qwen3.5:2b   (ctx 4096,
                                                  sans Flash Attention ni KV q8_0, 1 modèle chargé)
  --dry-run           Simule les actions sans rien modifier
  --skip-systemd      Ne modifie pas /etc/systemd/system/ollama.service.d/override.conf
  --skip-models       Ne télécharge pas les modèles Ollama
  --skip-plugins      N'installe pas les plugins IntelliJ / VS Code
  -h, --help          Affiche cette aide
EOF
}

while [ $# -gt 0 ]; do
    case "$1" in
        --profile)
            [ $# -ge 2 ] || { echo "[!] --profile attend une valeur (auto|desktop|laptop)" >&2; exit 1; }
            PROFILE="$2"
            shift 2
            ;;
        --profile=*)
            PROFILE="${1#*=}"
            shift
            ;;
        --dry-run)
            DRY_RUN=1
            shift
            ;;
        --skip-systemd)
            SKIP_SYSTEMD=1
            shift
            ;;
        --skip-models)
            SKIP_MODELS=1
            shift
            ;;
        --skip-plugins)
            SKIP_PLUGINS=1
            shift
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            echo "[!] Option inconnue : $1" >&2
            usage >&2
            exit 1
            ;;
    esac
done

detect_profile() {
    if [ "$PROFILE" != "auto" ]; then
        return 0
    fi
    if command -v nvidia-smi >/dev/null 2>&1; then
        local vram_mib
        vram_mib="$(nvidia-smi --query-gpu=memory.total --format=csv,noheader,nounits 2>/dev/null | head -n1 | tr -dc '0-9' || true)"
        if [ -n "$vram_mib" ] && [ "$vram_mib" -ge 12000 ]; then
            PROFILE="desktop"
            return 0
        fi
    fi
    PROFILE="laptop"
}

detect_profile

case "$PROFILE" in
    desktop)
        AUTOCOMPLETE_MODEL="qwen2.5-coder:3b"
        AUTOCOMPLETE_LABEL="Qwen2.5-Coder 3B (Autocomplete FIM)"
        AGENT_MODEL="qwen3.5:9b"
        AGENT_LABEL="Qwen3.5 9B (Agent / Chat / Edit)"
        OLLAMA_CONTEXT="32768"
        OVERRIDE_FILTER=()
        ;;
    laptop)
        AUTOCOMPLETE_MODEL="qwen2.5-coder:1.5b"
        AUTOCOMPLETE_LABEL="Qwen2.5-Coder 1.5B (Autocomplete FIM)"
        AGENT_MODEL="qwen3.5:2b"
        AGENT_LABEL="Qwen3.5 2B (Agent / Chat / Edit)"
        OLLAMA_CONTEXT="4096"
        # Mesuré le 20/12/2026 sur le XPS 9510 (RTX 3050 Ti, 4 Go) avec qwen3.5:2b :
        # Flash Attention + KV cache q8_0 font passer de 62 à 10 tokens/s -> retirés.
        # Un seul modèle chargé à la fois, sinon les deux débordent des 4 Go.
        OVERRIDE_FILTER=(
            -e '/OLLAMA_FLASH_ATTENTION=/d'
            -e '/OLLAMA_KV_CACHE_TYPE=/d'
            -e 's/OLLAMA_MAX_LOADED_MODELS=[0-9]*/OLLAMA_MAX_LOADED_MODELS=1/'
        )
        ;;
    *)
        echo "[!] Profil invalide : $PROFILE (valeurs autorisées : auto, desktop, laptop)" >&2
        exit 1
        ;;
esac

echo "=== Configuration IA locale (profil : $PROFILE) ==="
echo "  - Autocomplétion FIM : $AUTOCOMPLETE_MODEL"
echo "  - Agent / Chat       : $AGENT_MODEL"
echo "  - Contexte Ollama    : $OLLAMA_CONTEXT tokens"
[ "$DRY_RUN" -eq 1 ] && echo "  - Mode               : DRY-RUN (aucune modification)"

# -----------------------------------------------------------------------------
# 1. Installation d'Ollama et activation du service systemd
# -----------------------------------------------------------------------------
echo ""
echo "--- 1. Ollama & service systemd ---"
if command -v ollama >/dev/null 2>&1; then
    echo "[✓] Ollama déjà installé ($(command -v ollama))."
elif [ "$DRY_RUN" -eq 1 ]; then
    echo "[dry-run] Installerait Ollama via https://ollama.com/install.sh"
else
    echo "-> Installation d'Ollama..."
    curl -fsSL https://ollama.com/install.sh | sh
    echo "[✓] Ollama installé."
fi

if command -v systemctl >/dev/null 2>&1; then
    if systemctl list-unit-files ollama.service >/dev/null 2>&1; then
        if systemctl is-enabled --quiet ollama.service 2>/dev/null && systemctl is-active --quiet ollama.service 2>/dev/null; then
            echo "[✓] Service ollama.service actif et activé au démarrage."
        elif [ "$DRY_RUN" -eq 1 ]; then
            echo "[dry-run] Activerait et démarrerait ollama.service"
        else
            sudo systemctl enable --now ollama.service
            echo "[✓] Service ollama.service activé et démarré."
        fi
    elif [ "$DRY_RUN" -eq 1 ] && ! command -v ollama >/dev/null 2>&1; then
        echo "[dry-run] Activerait et démarrerait ollama.service après l'installation d'Ollama."
    else
        echo "[i] Service systemd ollama.service non détecté (WSL ou installation manuelle)."
    fi
else
    echo "[i] Service systemd ollama.service non détecté (WSL ou installation manuelle)."
fi

# -----------------------------------------------------------------------------
# 2. Override systemd Ollama (Flash Attention, KV Cache q8_0, contexte, keep-alive)
# -----------------------------------------------------------------------------
if [ "$SKIP_SYSTEMD" -eq 0 ] && command -v systemctl >/dev/null 2>&1 && { systemctl list-unit-files ollama.service >/dev/null 2>&1 || { [ "$DRY_RUN" -eq 1 ] && ! command -v ollama >/dev/null 2>&1; }; }; then
    echo ""
    echo "--- 2. Optimisation du service systemd Ollama ---"
    OVERRIDE_DEST="/etc/systemd/system/ollama.service.d/override.conf"
    TMP_OVERRIDE="$(mktemp)"
    trap 'rm -f "$TMP_OVERRIDE" "${TMP_CONTINUE:-}"' EXIT

    sed -e "s/OLLAMA_CONTEXT_LENGTH=[0-9]*/OLLAMA_CONTEXT_LENGTH=$OLLAMA_CONTEXT/" \
        "${OVERRIDE_FILTER[@]}" \
        "$AI_DIR/ollama-override.conf" > "$TMP_OVERRIDE"

    if [ -f "$OVERRIDE_DEST" ] && cmp -s "$TMP_OVERRIDE" "$OVERRIDE_DEST"; then
        echo "[✓] $OVERRIDE_DEST est déjà à jour."
    elif [ "$DRY_RUN" -eq 1 ]; then
        echo "[dry-run] Déploierait $OVERRIDE_DEST et redémarrerait ollama.service :"
        sed 's/^/    /' "$TMP_OVERRIDE"
    else
        sudo mkdir -p "$(dirname "$OVERRIDE_DEST")"
        sudo install -m 0644 "$TMP_OVERRIDE" "$OVERRIDE_DEST"
        sudo systemctl daemon-reload
        sudo systemctl restart ollama.service
        echo "[✓] $OVERRIDE_DEST déployé et ollama.service redémarré."
    fi
elif [ "$SKIP_SYSTEMD" -eq 1 ]; then
    echo ""
    echo "[i] Override systemd ignoré (--skip-systemd)."
fi

# -----------------------------------------------------------------------------
# 3. Téléchargement des modèles Ollama (FIM + Agent)
# -----------------------------------------------------------------------------
if [ "$SKIP_MODELS" -eq 0 ] && { command -v ollama >/dev/null 2>&1 || [ "$DRY_RUN" -eq 1 ]; }; then
    echo ""
    echo "--- 3. Modèles Ollama ---"

    # Attendre que le serveur réponde après un éventuel redémarrage
    if [ "$DRY_RUN" -eq 0 ]; then
        for _ in 1 2 3 4 5; do
            if ollama list >/dev/null 2>&1; then
                break
            fi
            sleep 1
        done
    fi

    if command -v ollama >/dev/null 2>&1; then
        INSTALLED_MODELS="$(ollama list 2>/dev/null | awk 'NR>1 {print $1}' || true)"
    else
        INSTALLED_MODELS=""
    fi

    for model in "$AUTOCOMPLETE_MODEL" "$AGENT_MODEL"; do
        if printf '%s\n' "$INSTALLED_MODELS" | grep -Fxq "$model"; then
            echo "[✓] Modèle $model déjà présent."
        elif [ "$DRY_RUN" -eq 1 ]; then
            echo "[dry-run] Téléchargerait le modèle Ollama : $model"
        else
            echo "-> Téléchargement de $model..."
            ollama pull "$model"
            echo "[✓] Modèle $model installé."
        fi
    done
elif [ "$SKIP_MODELS" -eq 1 ]; then
    echo ""
    echo "[i] Téléchargement des modèles ignoré (--skip-models)."
fi

# -----------------------------------------------------------------------------
# 4. Configuration Continue (~/.continue/config.yaml) pour IntelliJ & VS Code
# -----------------------------------------------------------------------------
echo ""
echo "--- 4. Configuration Continue (~/.continue/config.yaml) ---"
CONTINUE_DIR="$HOME/.continue"
CONTINUE_DEST="$CONTINUE_DIR/config.yaml"
TMP_CONTINUE="$(mktemp)"
trap 'rm -f "${TMP_OVERRIDE:-}" "$TMP_CONTINUE"' EXIT

sed \
    -e "s|name: Qwen2\.5-Coder 3B (Autocomplete FIM)|name: $AUTOCOMPLETE_LABEL|" \
    -e "s|model: qwen2\.5-coder:3b|model: $AUTOCOMPLETE_MODEL|" \
    -e "s|name: Qwen3\.5 9B (Agent / Chat / Edit)|name: $AGENT_LABEL|" \
    -e "s|model: qwen3\.5:9b|model: $AGENT_MODEL|" \
    -e "s|contextLength: 32768|contextLength: $OLLAMA_CONTEXT|" \
    "$AI_DIR/continue-config.yaml" > "$TMP_CONTINUE"

if [ -f "$CONTINUE_DEST" ] && cmp -s "$TMP_CONTINUE" "$CONTINUE_DEST"; then
    echo "[✓] $CONTINUE_DEST est déjà à jour."
elif [ "$DRY_RUN" -eq 1 ]; then
    echo "[dry-run] Écrirait $CONTINUE_DEST (avec sauvegarde .bak si différent)."
else
    mkdir -p "$CONTINUE_DIR"
    if [ -f "$CONTINUE_DEST" ]; then
        BACKUP_PATH="${CONTINUE_DEST}.bak.$(date +%Y%m%d%H%M%S)"
        cp "$CONTINUE_DEST" "$BACKUP_PATH"
        echo "[i] Sauvegarde de l'ancienne configuration : $BACKUP_PATH"
    fi
    cp "$TMP_CONTINUE" "$CONTINUE_DEST"
    echo "[✓] $CONTINUE_DEST déployé."
fi

# -----------------------------------------------------------------------------
# 5. Plugins IDE (IntelliJ IDEA & VS Code)
# -----------------------------------------------------------------------------
if [ "$SKIP_PLUGINS" -eq 0 ]; then
    echo ""
    echo "--- 5. Plugins IDE (Continue + Cline) ---"

    # IntelliJ IDEA (PATH ou scripts JetBrains Toolbox)
    IDEA_BIN="$(command -v idea || true)"
    if [ -z "$IDEA_BIN" ] && [ -x "$HOME/.local/share/JetBrains/Toolbox/scripts/idea" ]; then
        IDEA_BIN="$HOME/.local/share/JetBrains/Toolbox/scripts/idea"
    fi

    if [ -n "$IDEA_BIN" ]; then
        if pgrep -x idea >/dev/null 2>&1 || pgrep -f 'com\.intellij\.idea\.Main' >/dev/null 2>&1; then
            echo "[!] IntelliJ IDEA est actuellement ouvert : installation des plugins ignorée pour éviter tout conflit."
            echo "    Fermez IntelliJ IDEA puis lancez :"
            echo "    $IDEA_BIN installPlugins com.github.continuedev.continueintellijextension bot.cline"
        elif [ "$DRY_RUN" -eq 1 ]; then
            echo "[dry-run] Installerait les plugins IntelliJ via $IDEA_BIN : com.github.continuedev.continueintellijextension (Continue) et bot.cline (Cline)"
        else
            echo "-> Installation des plugins IntelliJ (Continue + Cline)..."
            "$IDEA_BIN" installPlugins com.github.continuedev.continueintellijextension bot.cline
            echo "[✓] Plugins IntelliJ installés."
        fi
    else
        echo "[i] Lanceur CLI IntelliJ (idea) non détecté — installez Continue et Cline depuis Settings > Plugins."
    fi

    # VS Code
    if command -v code >/dev/null 2>&1; then
        VSCODE_EXTS="$(code --list-extensions 2>/dev/null || true)"
        for ext in "Continue.continue" "saoudrizwan.claude-dev"; do
            if printf '%s\n' "$VSCODE_EXTS" | grep -iq "^${ext}$"; then
                echo "[✓] Extension VS Code $ext déjà installée."
            elif [ "$DRY_RUN" -eq 1 ]; then
                echo "[dry-run] Installerait l'extension VS Code : $ext"
            else
                code --install-extension "$ext"
                echo "[✓] Extension VS Code $ext installée."
            fi
        done
    else
        echo "[i] VS Code (code) non détecté (ignoré)."
    fi
else
    echo ""
    echo "[i] Installation des plugins IDE ignorée (--skip-plugins)."
fi

echo ""
echo "=== Terminé ==="
echo "Dans IntelliJ IDEA :"
echo "  1. Ouvrez le panneau latéral Continue et vérifiez que $AUTOCOMPLETE_MODEL est sélectionné pour l'autocomplétion."
echo "  2. Dans Settings > Editor > General > Inline Completion, désactivez 'Full Line Code Completion' si vous constatez un conflit."
echo "  3. Dans Cline, sélectionnez le provider 'Ollama', URL 'http://localhost:11434', modèle '$AGENT_MODEL' (contexte $OLLAMA_CONTEXT)."
