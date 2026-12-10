# Fedora Settings

> **Orchestration automatique** : toutes les étapes ci-dessous (sauf les drivers Nvidia qui demandent un reboot MOK) sont chaînées dans le bon ordre par [`../../apply.sh`](../../apply.sh) :
> ```bash
> ../../apply.sh --profile fedora        # Standard (dnf, packages, dotfiles, fonts, runtimes, kde, tmux, flatpak)
> ../../apply.sh --profile fedora-full   # + IA locale (Ollama + Cline)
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

## Thème KDE Plasma 6 (Tokyo Night + Papirus-Dark + Konsole 80 % + HTML Clock)
```bash
chmod +x ./scripts/setup-kde-tokyonight.sh
./scripts/setup-kde-tokyonight.sh
```
Le script installe également le widget [HTML Clock](https://github.com/MarcinOrlowski/html-clock-plasmoid) (`com.marcinorlowski.htmlclock`) et applique le layout Tokyo Night depuis [`conf/plasma/html-clock-layout.html`](./conf/plasma/html-clock-layout.html) (police `JetBrains Mono NL` + `Noto Emoji`, locale `fr_FR`). Si le widget n'est pas encore présent sur un panneau, ajoutez-le puis relancez le script.

## Agents IA locaux (Ollama + Cline sur VS Code / IntelliJ IDEA)
```bash
# Modèle recommandé (Dell XPS 9510 : 32 Go RAM / 4 Go VRAM)
ollama pull qwen3.5:9b

# Extensions / plugins IDE
code --install-extension saoudrizwan.claude-dev
idea installPlugins bot.cline
```

## Links

| subject| links                                        |
|------- |----------------------------------------------|
| apps   |[Default Apps](./apps/readme.md)              |
| dnf    |[DNF](./dnf/readme.md)                        |
| fonts  |[Missing fonts](./fonts/readme.md)            |
| nvidia |[Configure nvidia drivers](./nvidia/readme.md)|
