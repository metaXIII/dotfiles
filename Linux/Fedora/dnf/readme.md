# dnf config

Le fichier prêt à l'emploi se trouve dans [`dnf.conf`](./dnf.conf) et est déployé automatiquement vers `/etc/dnf/dnf.conf` par le rôle Ansible `poste` (dépôt `homelab`).

location: `/etc/dnf/dnf.conf` :

```conf
# see `man dnf.conf` for defaults and possible options

[main]
# --- Performance & Téléchargement ---
# 10 à 15 est le "sweet spot". Au-delà, certains miroirs peuvent limiter la connexion.
max_parallel_downloads=10
fastestmirror=True

# --- Gestion du Cache & Stockage ---
# Cache non conservé : /var/cache est dans les instantanés Snapper du système, il grossirait sans fin.
keepcache=False
# Supprime les dépendances qui ne sont plus nécessaires après un "remove"
clean_requirements_on_remove=True
minrate=30k
timeout=30

# --- Expérience Utilisateur (UI) ---
color=always
showdupesfromrepos=False
ip_resolve=IPv4

# --- Stabilité & Résolution ---
# Force DNF à utiliser la meilleure version disponible (parfois strict, mais propre)
best=True
# Évite de bloquer toute la transaction si un dépôt est temporairement hors ligne
skip_if_unavailable=True
install_weak_deps=True
gpgcheck=True

# --- Optimisation Base de Données ---
# On rafraîchit les métadonnées moins souvent pour gagner du temps au lancement
metadata_expire=6h
```
