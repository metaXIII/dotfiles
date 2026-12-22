# Install missing fonts

Sur les PC Fedora, la police est installée par le rôle Ansible `poste` (dépôt `homelab`). À la main :

```bash
mkdir -p ~/.local/share/fonts && \
  curl -fL https://github.com/ryanoasis/nerd-fonts/releases/latest/download/JetBrainsMono.tar.xz | \
  tar -xJ -C ~/.local/share/fonts JetBrainsMonoNLNerdFont-Regular.ttf && \
  fc-cache -fv
```

> L'ancien lien `raw.githubusercontent.com/.../patched-fonts/...` n'existe plus : la police est prise dans la dernière version publiée de Nerd Fonts.
