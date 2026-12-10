# WSL

> **Application automatique (recommandée)** : depuis la racine du dépôt dans WSL, lancez simplement `./apply.sh` (le profil `wsl` est détecté automatiquement : `packages` → `dotfiles` → `runtimes` → `tmux`).

## Installation et configuration manuelle de zsh

Sous **Fedora WSL** :
```bash
sudo dnf install -y zsh && chsh -s "$(which zsh)" && mkdir -p ~/.config/zsh && curl -s https://ohmyposh.dev/install.sh | bash -s -- -d ~/.local/bin
```

Sous **Debian / Ubuntu WSL** :
```bash
sudo apt update && sudo apt install -y zsh && chsh -s "$(which zsh)" && mkdir -p ~/.config/zsh && curl -s https://ohmyposh.dev/install.sh | bash -s -- -d ~/.local/bin
```

## Conf
- [env](./env)
