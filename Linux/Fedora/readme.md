# Fedora Settings

> **Orchestration automatique** : toutes les étapes ci-dessous (sauf les drivers Nvidia qui demandent un reboot MOK) sont chaînées dans le bon ordre par [`../../apply.sh`](../../apply.sh) :
> ```bash
> ../../apply.sh --profile fedora        # Standard (dnf, packages, dotfiles, fonts, runtimes, kde, tmux, flatpak)
> ../../apply.sh --profile fedora-full   # + IA locale (Ollama + Continue + Cline)
> ../../apply.sh --profile fedora-msi    # + archivage HDD MSI
> ```
>
> **Ordre manuel recommandé** si vous lancez les commandes une par une :
> 1. [`dnf`](./dnf/readme.md) (`/etc/dnf/dnf.conf`)
> 2. `zsh` + `oh-my-posh` + dotfiles (`conf/.zshrc`, `conf/.config/zsh/*`)
> 3. [`fonts`](./fonts/readme.md) (`JetBrainsMonoNL Nerd Font`)
> 4. `SDKMAN!` et `nvm`
> 5. `./scripts/setup-kde-tokyonight.sh` (avant `setup-tmux.sh` pour créer le profil Konsole `TokyoNight.profile`)
> 6. `../scripts/setup-tmux.sh`
> 7. [`apps`](./apps/readme.md) (Flatpak)
> 8. Optionnel : IA locale, clavier (`./scripts/switch-fr.sh` / `./scripts/switch-en.sh`), [`nvidia`](./nvidia/readme.md)

## default shell ZSH

```bash
sudo dnf install zsh -y && chsh -s $(which zsh)
```

## Oh my posh
```bash
sudo dnf install oh-my-posh
```

## SDKMAN
```
curl -s "https://get.sdkman.io" | bash
```

## nvm
```
curl -o- https://raw.githubusercontent.com/nvm-sh/nvm/v0.40.3/install.sh | bash
```

## Thème KDE Plasma 6 (Tokyo Night / Tokyo Day + switch auto lever/coucher de soleil)
```bash
chmod +x ./scripts/setup-kde-tokyonight.sh
./scripts/setup-kde-tokyonight.sh
```
Le script installe les deux variantes complètes (**Tokyo Night** pour le soir/nuit et **Tokyo Day** pour la journée) :
- **KDE Plasma 6** : palettes [`TokyoNight.colors`](./conf/.local/share/color-schemes/TokyoNight.colors) / [`TokyoDay.colors`](./conf/.local/share/color-schemes/TokyoDay.colors) + icônes `Papirus-Dark` / `Papirus-Light` + thème Plasma adaptatif (`default`, synchronise aussi GTK et le portail XDG pour Firefox/Flatpak/Electron)
- **Fonds d'écran** : Mont Fuji version nuit ([`tokyo-night-fuji.jpg`](./conf/wallpapers/tokyo-night-fuji.jpg)) et jour ([`tokyo-day-fuji.jpg`](./conf/wallpapers/tokyo-day-fuji.jpg)) copiés dans `~/Pictures/Wallpapers/` pour sélection manuelle (non modifiés par `tokyo-theme`)
- **Konsole & tmux** : schémas & profils `TokyoNight` / `TokyoDay` (opacité 90 %, bascule à chaud des sessions Konsole ouvertes + barre de statut `tmux`)
- **Widget [HTML Clock](https://github.com/MarcinOrlowski/html-clock-plasmoid)** (`com.marcinorlowski.htmlclock`) : layouts dédiés nuit ([`html-clock-layout.html`](./conf/plasma/html-clock-layout.html)) et jour ([`html-clock-layout-day.html`](./conf/plasma/html-clock-layout-day.html)), police `JetBrains Mono NL` + `Noto Emoji`, locale `fr_FR`. Si le widget n'est pas encore sur un panneau, ajoutez-le puis relancez `tokyo-theme auto --force`.
- **Script KWin `raise-kickoff-menu`** ([`main.js`](./conf/.local/share/kwin/scripts/raise-kickoff-menu/contents/code/main.js)) : centre le popup du menu des applications (Kickoff) horizontalement et verticalement au milieu de l'écran sans déplacer le panneau inférieur.
- **Switch automatique au lever / coucher de soleil** : active le timer systemd utilisateur `tokyo-theme-auto.timer` ([`tokyo-theme-auto.timer`](./conf/.config/systemd/user/tokyo-theme-auto.timer) + [`tokyo-theme-auto.service`](./conf/.config/systemd/user/tokyo-theme-auto.service)) qui appelle `~/.local/bin/tokyo-theme` ([`./scripts/switch-kde-theme.sh`](./scripts/switch-kde-theme.sh)).

Les horaires de lever et coucher du soleil sont résolus automatiquement par ordre de priorité :
1. Horaires fixes (`SUNRISE` / `SUNSET`) ou coordonnées (`LATITUDE` / `LONGITUDE`) définis dans `~/.config/tokyo-theme.conf` (avec décalages optionnels `SUNRISE_OFFSET_MINUTES` / `SUNSET_OFFSET_MINUTES`)
2. Service natif KDE Plasma 6 NightTime (`knighttimed`, même localisation que Night Light dans *Configuration du système → Temps jour/nuit*)
3. Coordonnées / horaires de `~/.config/knighttimerc` ou `~/.config/kwinrc` `[NightColor]`
4. Calcul astronomique NOAA basé sur le fuseau horaire système (ex. `Europe/Paris`)

```bash
tokyo-theme status   # Affiche le thème actif, la source solaire et les heures lever/coucher
tokyo-theme day      # Force Tokyo Day (préservé jusqu'au prochain coucher de soleil)
tokyo-theme night    # Force Tokyo Night (préservé jusqu'au prochain lever de soleil)
tokyo-theme toggle   # Inverse immédiatement jour <-> nuit
tokyo-theme auto     # Resynchronise immédiatement selon l'heure solaire
```

## IA locale (Ollama + Autocomplétion IntelliJ IDEA + Agent Cline)
Configuration complète (installation Ollama, override systemd, modèles `qwen2.5-coder:3b` / `qwen3.5:9b`, contexte selon le profil, plugin **Continue** pour l'autocomplétion FIM instantanée dans IntelliJ et **Cline** pour l'agent) : voir [`ai/readme.md`](./ai/readme.md).

```bash
chmod +x ./scripts/setup-ai.sh
./scripts/setup-ai.sh --dry-run   # Simuler
./scripts/setup-ai.sh             # Appliquer (auto-détection desktop / laptop)
```

## Links

| subject| links                                        |
|------- |----------------------------------------------|
| ai     |[IA locale (Ollama + IntelliJ)](./ai/readme.md)|
| apps   |[Default Apps](./apps/readme.md)              |
| dnf    |[DNF](./dnf/readme.md)                        |
| fonts  |[Missing fonts](./fonts/readme.md)            |
| nvidia |[Configure nvidia drivers](./nvidia/readme.md)|
