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

## Thème KDE Plasma 6 (Tokyo Night + Papirus-Dark + Konsole 90 % + HTML Clock)
```bash
chmod +x ./scripts/setup-kde-tokyonight.sh
./scripts/setup-kde-tokyonight.sh
```
Le script installe également le widget [HTML Clock](https://github.com/MarcinOrlowski/html-clock-plasmoid) (`com.marcinorlowski.htmlclock`) et applique le layout Tokyo Night depuis [`conf/plasma/html-clock-layout.html`](./conf/plasma/html-clock-layout.html) (police `JetBrains Mono NL` + `Noto Emoji`, locale `fr_FR`). Si le widget n'est pas encore présent sur un panneau, ajoutez-le puis relancez le script.

## IA locale (Ollama + Autocomplétion IntelliJ IDEA + Agent Cline)
Configuration complète (installation Ollama, override systemd, modèles `qwen2.5-coder:3b` / `qwen3-coder:30b` ou profil laptop, plugin **Continue** pour l'autocomplétion FIM instantanée dans IntelliJ et **Cline** pour l'agent) : voir [`ai/readme.md`](./ai/readme.md).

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
