# IA locale (Ollama + Autocomplétion instantanée IntelliJ IDEA + Agent Cline)

Ce guide explique comment fonctionne l'autocomplétion instantanée locale dans **IntelliJ IDEA** et documente toutes les étapes pour installer et configurer **Ollama**, son **service systemd**, les **modèles Qwen** et les **plugins IDE**.

---

## 1. Comment fonctionne l'autocomplétion instantanée dans IntelliJ IDEA ?

Contrairement au chat ou à un agent qui lit plusieurs fichiers et réfléchit plusieurs secondes, l'autocomplétion inline (*ghost text* en gris validé avec `Tab`) repose sur le **FIM (*Fill-In-the-Middle*)** :

1. Lorsque vous tapez du code et faites une micro-pause (**debounce**, ~250 ms), le plugin IDE capture :
   - le **préfixe** (les lignes situées *avant* votre curseur),
   - le **suffixe** (les lignes situées *après* votre curseur).
2. Il envoie cet extrait court (ex. ≤ 1024 tokens) à **Ollama** (`http://localhost:11434`) en utilisant des balises FIM natives (`<|fim_prefix|>`, `<|fim_suffix|>`, `<|fim_middle|>`).
3. Un **petit modèle spécialisé code** (`qwen2.5-coder:3b`) prédit uniquement le code manquant au milieu en quelques dizaines de millisecondes.
4. IntelliJ affiche la suggestion en texte grisé directement à l'emplacement du curseur (`Tab` pour accepter, `Esc` pour ignorer).

### Pourquoi séparer deux modèles ?

| Rôle | Modèle (`desktop`, RTX 5080 16 Go VRAM) | Modèle (`laptop`, XPS 9510 4 Go VRAM) | Plugin IntelliJ | Pourquoi ce choix |
| :--- | :--- | :--- | :--- | :--- |
| **Autocomplétion instantanée (FIM)** | `qwen2.5-coder:3b` (~1,9 Go) | `qwen2.5-coder:1.5b` (~1 Go) | **Continue** *(ou ProxyAI)* | Entraîné pour le FIM, contexte court (`4096`), latence quasi nulle |
| **Agent / Refactor / Chat local** | `qwen3.5:9b` (~6,6 Go) | `qwen3.5:2b` (~2,7 Go) | **Cline** *(+ chat Continue)* | Conçu pour l'appel d'outils et les grands contextes (`32768` sur desktop, `4096` sur laptop) |

> **Note matériel (RTX 5080 — 16 Go VRAM)** : le modèle doit tenir **entièrement** dans la VRAM (poids + KV cache), sinon il déborde sur le CPU et devient lent. L'ancien `qwen3-coder:30b` (~19 Go) débordait ; `qwen3.5:9b` (~6,6 Go) tourne à 100 % GPU (~95 tokens/s, vérifié le 20/12/2026 avec `ollama ps`). Alternative code : `qwen2.5-coder:14b` (~9 Go).
>
> **Note matériel (XPS 9510 — RTX 3050 Ti 4 Go VRAM)** : `qwen3.5:9b` ne tient pas. Le profil `laptop` utilise `qwen3.5:2b` (62 tokens/s, 94 % GPU, mesuré le 20/12/2026), contexte `4096`, **sans** `OLLAMA_FLASH_ATTENTION` ni `OLLAMA_KV_CACHE_TYPE=q8_0` (avec : 10 tokens/s seulement) et `OLLAMA_MAX_LOADED_MODELS=1` (deux modèles ne tiennent pas ensemble dans 4 Go). Usage : reformulation, résumé, dépannage hors ligne.

---

## 2. Installation automatique (recommandée)

Le script idempotent [`../scripts/setup-ai.sh`](../scripts/setup-ai.sh) automatise toutes les étapes ci-dessous (installation d'Ollama, override systemd, téléchargement des modèles, génération de `~/.continue/config.yaml` et installation des plugins IDE) :

```bash
chmod +x ../scripts/setup-ai.sh

# 1. Simuler sans rien modifier (auto-détecte desktop / laptop selon la VRAM GPU)
../scripts/setup-ai.sh --dry-run

# 2. Appliquer la configuration complète
../scripts/setup-ai.sh

# Options utiles :
../scripts/setup-ai.sh --profile desktop       # Force qwen2.5-coder:3b + qwen3.5:9b (ctx 32768)
../scripts/setup-ai.sh --profile laptop        # Force qwen2.5-coder:1.5b + qwen3.5:2b (ctx 4096)
../scripts/setup-ai.sh --skip-plugins          # Utile si IntelliJ IDEA est actuellement ouvert
../scripts/setup-ai.sh --skip-systemd          # Sans modification sudo de systemd
```

> Sur les PC Fedora, le serveur Ollama et les modèles sont maintenant décrits par le rôle Ansible `ollama` (dépôt `homelab`, `ansible-playbook ollama.yml -K`). Ce script n'est plus appelé par `apply.sh` ; il reste utilisable à la main (par exemple pour Continue / Cline).

---

## 3. Étapes manuelles détaillées

### Étape 1 — Installer Ollama et activer le service systemd

```bash
curl -fsSL https://ollama.com/install.sh | sh
sudo systemctl enable --now ollama.service
systemctl status ollama.service
```

Ollama crée automatiquement un utilisateur système `ollama`, le service `/etc/systemd/system/ollama.service` et écoute sur `http://127.0.0.1:11434`.

### Étape 2 — Optimiser le service systemd Ollama

Par défaut, Ollama limite souvent le contexte (4096 tokens) et utilise un cache KV en FP16 plus gourmand en VRAM. Créez un *drop-in* systemd basé sur [`ollama-override.conf`](./ollama-override.conf) :

```bash
sudo mkdir -p /etc/systemd/system/ollama.service.d
sudo install -m 0644 ./ollama-override.conf /etc/systemd/system/ollama.service.d/override.conf
sudo systemctl daemon-reload
sudo systemctl restart ollama.service
```

Contenu de [`ollama-override.conf`](./ollama-override.conf) :

```ini
[Service]
Environment="OLLAMA_FLASH_ATTENTION=1"
Environment="OLLAMA_KV_CACHE_TYPE=q8_0"
Environment="OLLAMA_CONTEXT_LENGTH=32768"
Environment="OLLAMA_KEEP_ALIVE=15m"
Environment="OLLAMA_MAX_LOADED_MODELS=2"
Environment="OLLAMA_ORIGINS=moz-extension://*"
```

| Variable | Effet |
| :--- | :--- |
| `OLLAMA_FLASH_ATTENTION=1` | Active Flash Attention : réduit l'empreinte VRAM et accélère les longs contextes |
| `OLLAMA_KV_CACHE_TYPE=q8_0` | Quantifie le cache KV en 8 bits (~2× moins de VRAM pour le contexte, perte négligeable) |
| `OLLAMA_CONTEXT_LENGTH=32768` | Contexte par défaut à 32k tokens (indispensable pour un agent comme Cline) |
| `OLLAMA_KEEP_ALIVE=15m` | Garde les modèles chargés en mémoire 15 min entre deux requêtes |
| `OLLAMA_MAX_LOADED_MODELS=2` | Permet de garder le modèle FIM (`3b`) et le modèle agent (`30b`) prêts sans rechargement disque incessant |
| `OLLAMA_ORIGINS=moz-extension://*` | Autorise les extensions Firefox (CORS) à requêter Ollama en local |

Vérification de la prise en compte :
```bash
systemctl cat ollama.service
```

#### Autoriser les extensions Firefox (CORS)

Pour autoriser une extension Firefox (ex. Page Assist, etc.) à requêter Ollama en local, ajoutez `OLLAMA_ORIGINS` dans l'override du service :

```bash
sudo systemctl edit ollama.service
```

Ajoutez (ou complétez) la section `[Service]` :

```ini
[Service]
Environment="OLLAMA_ORIGINS=moz-extension://*"
```

Puis rechargez et redémarrez le service :

```bash
sudo systemctl daemon-reload
sudo systemctl restart ollama
```

### Étape 3 — Télécharger les modèles (et nettoyer les anciens)

```bash
# Modèles recommandés (profil desktop)
ollama pull qwen2.5-coder:3b
ollama pull qwen3.5:9b

# Vérifier les modèles installés
ollama list

# Supprimer un ancien modèle si besoin
ollama rm <nom-du-modele>
```

### Étape 4 — Configurer IntelliJ IDEA

#### A. Installer les plugins (Continue + Cline)

> **Important :** fermez complètement **IntelliJ IDEA** avant d'utiliser `idea installPlugins`, sinon l'installation peut échouer ou être écrasée à la fermeture de l'IDE.

```bash
# IntelliJ IDEA (autocomplétion FIM via Continue + agent via Cline)
idea installPlugins com.github.continuedev.continueintellijextension bot.cline

# Optionnel : VS Code
code --install-extension Continue.continue
code --install-extension saoudrizwan.claude-dev
```

*(Vous pouvez aussi installer **Continue** et **Cline** directement depuis `Settings > Plugins > Marketplace` dans IntelliJ IDEA.)*

#### B. Déployer la configuration Continue (`~/.continue/config.yaml`)

Continue se configure de façon déclarative via `~/.continue/config.yaml`, versionné dans [`continue-config.yaml`](./continue-config.yaml) :

```bash
mkdir -p ~/.continue
cp ./continue-config.yaml ~/.continue/config.yaml
```

Points clés de cette configuration :
- `qwen2.5-coder:3b` a le rôle **`autocomplete`** avec `contextLength: 4096` (évite d'allouer 32k de contexte pour de l'autocomplétion !), `debounceDelay: 250`, `maxPromptTokens: 1024` et `onlyMyCode: true` *(les complétions multi-lignes restent gérées par le réglage Continue User Settings, à `auto` par défaut)*.
- `qwen3.5:9b` a les rôles **`chat`**, **`edit`**, **`apply`** avec `contextLength: 32768`.

#### C. Réglages finaux dans l'interface IntelliJ IDEA

1. **Vérifier Continue** :
   - Ouvrez le panneau latéral **Continue** dans IntelliJ IDEA.
   - Vérifiez en bas à droite de la barre d'état IntelliJ que **Continue** est actif (pas en pause) et que le modèle d'autocomplétion sélectionné est bien `Qwen2.5-Coder 3B (Autocomplete FIM)`.
2. **Éviter les conflits d'autocomplétion inline** :
   - Ouvrez `Settings > Editor > General > Inline Completion`.
   - Si **Full Line Code Completion** (JetBrains) ou **JetBrains AI Assistant** entre en conflit avec les suggestions grisées de Continue, décochez **Enable local Full Line completion suggestions**.
3. **Configurer Cline (agent local)** :
   - Ouvrez le panneau **Cline** > icône ⚙️ (*Settings*).
   - **API Provider** : `Ollama`
   - **Base URL** : `http://localhost:11434`
   - **Model ID** : `qwen3.5:9b`
   - **Context Window** : `32768`

#### D. Alternative 100 % graphique : ProxyAI (ex-CodeGPT)

Si le plugin Continue JetBrains pose souci sur une version récente d'IntelliJ IDEA ou si vous préférez tout configurer à la souris :
1. Installez **ProxyAI** (`idea installPlugins ee.carlrobert.chatgpt` ou via Marketplace).
2. Allez dans `Settings > Tools > ProxyAI > Providers > Ollama`.
3. Activez **Code Completions**, choisissez le modèle `qwen2.5-coder:3b` et vérifiez que le format FIM Qwen est sélectionné.

---

## 4. Vérification & dépannage

```bash
# Voir quels modèles sont actuellement chargés en VRAM / RAM et leur répartition GPU/CPU
ollama ps

# Suivre les requêtes FIM / Agent en direct (vérifier les codes HTTP 200 et la latence)
journalctl -u ollama.service -f

# Surveiller l'utilisation VRAM de la carte Nvidia
nvidia-smi
```

### Problèmes fréquents

- **Aucune suggestion grisée n'apparaît dans IntelliJ** :
  1. Vérifiez que le service répond : `curl -s http://localhost:11434/api/tags`.
  2. Vérifiez que `Enable local Full Line completion suggestions` n'écrase pas Continue dans `Settings > Editor > General > Inline Completion`.
  3. Regardez `journalctl -u ollama.service -f` en tapant du code : si aucune requête `/api/generate` n'arrive, c'est côté plugin Continue (vérifiez la barre d'état Continue et `~/.continue/config.yaml`).
- **L'autocomplétion génère du texte conversationnel au lieu de code** :
  Ajoutez un template FIM explicite sous le modèle `qwen2.5-coder:3b` dans `~/.continue/config.yaml` :
  ```yaml
    promptTemplates:
      autocomplete: |
        <|fim_prefix|>{{{prefix}}}<|fim_suffix|>{{{suffix}}}<|fim_middle|>
  ```
- **Latence élevée sur la première complétion** :
  Normal la toute première fois (Ollama charge `qwen2.5-coder:3b` en VRAM en ~1 s). Les suivantes restent rapides tant que le modèle est chaud (`OLLAMA_KEEP_ALIVE=15m`).
