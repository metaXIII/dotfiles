# Install missing fonts

```bash
mkdir -p ~/.local/share/fonts && \
  wget -O ~/.local/share/fonts/JetBrainsMonoNLNerdFont-Regular.ttf \
    https://raw.githubusercontent.com/ryanoasis/nerd-fonts/master/patched-fonts/JetBrainsMono/NoLigatures/Regular/JetBrainsMonoNLNerdFont-Regular.ttf && \
  fc-cache -fv
```
