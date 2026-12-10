ARG BASE_IMAGE=debian:trixie
FROM ${BASE_IMAGE}

ENV container=docker
ENV DEBIAN_FRONTEND=noninteractive

# amd64 Ubuntu uses Azure's mirror: archive. and security.ubuntu.com share one backend pool, which
# served a fresh security index for hours while some backends 404'd on its packages.
RUN if [ -f /etc/apt/sources.list.d/ubuntu.sources ] && [ "$(dpkg --print-architecture)" = amd64 ]; then \
      sed -i -E 's#http://(archive|security)\.ubuntu\.com/ubuntu#http://azure.archive.ubuntu.com/ubuntu#' \
        /etc/apt/sources.list.d/ubuntu.sources; \
    fi

# polkitd is baked in: installed mid-boot, dbus never picks it up and systemd services time out on it
RUN apt-get update \
    && apt-get install -y --no-install-recommends \
       ca-certificates \
       dbus \
       iproute2 \
       openssh-server \
       polkitd \
       python3 \
       sudo \
       systemd \
       systemd-sysv \
    && rm -rf /var/lib/apt/lists/* \
    && useradd -m -u 2000 -s /bin/bash molecule \
    && install -d -m 0700 -o molecule -g molecule /home/molecule/.ssh \
    && echo 'molecule ALL=(ALL) NOPASSWD:ALL' > /etc/sudoers.d/molecule \
    && chmod 0440 /etc/sudoers.d/molecule \
    && printf 'PasswordAuthentication no\nPermitRootLogin no\n' > /etc/ssh/sshd_config.d/99-molecule.conf \
    && systemctl enable ssh

# Indexes by checksum path: a mirror mid-sync otherwise fails apt-get update with a size mismatch.
RUN echo 'Acquire::By-Hash "force";' > /etc/apt/apt.conf.d/99by-hash

# Privileged containers share the kernel: on stop, systemd-binfmt unregisters the host's handlers.
RUN systemctl mask systemd-binfmt.service proc-sys-fs-binfmt_misc.automount proc-sys-fs-binfmt_misc.mount

# k3s's containerd overlay snapshots cannot sit on this container's overlayfs root.
VOLUME ["/var/lib/rancher", "/var/lib/kubelet"]

COPY entrypoint.sh /usr/local/sbin/entrypoint.sh

STOPSIGNAL SIGRTMIN+3

CMD ["/usr/local/sbin/entrypoint.sh"]
