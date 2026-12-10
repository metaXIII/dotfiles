#!/usr/bin/env bash
set -euo pipefail

for kver in /usr/src/kernels/*; do
	[ -d "$kver" ] && sudo akmods --force --kernels "$(basename "$kver")"
done
sudo dracut --regenerate-all --force

rpm -qa 'kmod-nvidia*' | sort
