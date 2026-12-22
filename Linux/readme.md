# Linux config

> **Fedora (PC physiques)** : configuration par Ansible (dépôt `homelab`, `ansible-playbook poste.yml -K`). **WSL** : depuis la racine du dépôt, lancez `./apply.sh` (ou `./apply.sh --dry-run` pour simuler). Voir le [README principal](../readme.md).

- [Fedora](./Fedora/readme.md)
- [WSL](./WSL/readme.md)
- [Hardware MSI](./hardware/MSI/readme.md)

## Terminal (`tmux` style Windows Terminal + intégration Konsole)

Le script [scripts/setup-tmux.sh](./scripts/setup-tmux.sh) :
- installe `tmux` s'il n'est pas présent (`dnf` / `apt` / `pacman`) ;
- relie `~/.tmux.conf` au fichier du dépôt [`Linux/conf/tmux/tmux.conf`](./conf/tmux/tmux.conf) (shell `zsh` s'il existe, TrueColor TokyoNight, `extended-keys`, souris, historique 50 000 lignes, raccourcis sans préfixe) : modifier ce fichier suffit, puis `Ctrl + b` `r` ;
- si **Konsole (KDE)** est détecté, configure le profil par défaut pour lancer `tmux` directement (sans double `exit`), crée un profil de secours `*(zsh sans tmux)*`, relie `tmux.keytab` au fichier du dépôt (`Linux/conf/tmux/tmux.keytab`) et libère `Ctrl+(` / `Ctrl+)` dans `konsoleui.rc` afin d'éviter tout conflit avec les splits Konsole.

```bash
chmod +x ./scripts/setup-tmux.sh
./scripts/setup-tmux.sh
```

### Raccourcis configurés (`tmux`, sans préfixe `Ctrl+b`)

| Action | Raccourci |
| :--- | :--- |
| **Scinder gauche / droite** | `Ctrl + (` |
| **Scinder haut / bas** | `Ctrl + )` |
| **Naviguer entre les panneaux** | `Alt + ← / → / ↑ / ↓` |
| **Redimensionner les panneaux** | `Alt + Maj + ← / → / ↑ / ↓` |
| **Égaliser la taille des panneaux** | `Alt + Maj + E` |
| **Zoomer / dézoomer le panneau actif** | `Alt + Maj + Z` |
| **Remonter tout en haut de l'historique** | `Ctrl + Origine` *(Home)* |
| **Revenir tout en bas de la fenêtre** | `Ctrl + Fin` *(End)* |
| **Fermer le panneau actif** | `Ctrl + D` *(ou `exit`)* |
| **Recharger `~/.tmux.conf` à chaud** | `Ctrl + b` puis `r` |
