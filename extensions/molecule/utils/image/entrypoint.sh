#!/bin/sh
# Docker bind-mounts these files, so hostnamectl and atomic writes fail with EBUSY.
for f in /etc/hostname /etc/hosts /etc/resolv.conf; do
  if mountpoint -q "$f"; then
    cp "$f" "/run/${f##*/}" && umount "$f" && cat "/run/${f##*/}" > "$f"
  fi
done
# Docker leaves / private; inner containers with rslave mounts (node_exporter) need it shared, as on a host.
mount --make-rshared /
exec /lib/systemd/systemd
