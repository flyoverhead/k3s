FROM python:3.13-slim

ENV DEBIAN_FRONTEND=noninteractive

RUN apt-get update \
    && apt-get install -y --no-install-recommends curl docker-cli docker-buildx git openssh-client sudo \
    && rm -rf /var/lib/apt/lists/*

# kubernetes.core.helm drives the helm CLI on the controller.
ARG HELM_VERSION=v4.3.3
RUN arch=$(dpkg --print-architecture) && cd /tmp \
    && curl -fsSLO "https://get.helm.sh/helm-${HELM_VERSION}-linux-${arch}.tar.gz" \
    && curl -fsSL "https://get.helm.sh/helm-${HELM_VERSION}-linux-${arch}.tar.gz.sha256sum" | sha256sum -c - \
    && tar -xzf "helm-${HELM_VERSION}-linux-${arch}.tar.gz" -C /usr/local/bin --strip-components=1 "linux-${arch}/helm" \
    && rm "helm-${HELM_VERSION}-linux-${arch}.tar.gz"

COPY requirements.txt /tmp/requirements.txt
RUN pip install --no-cache-dir -r /tmp/requirements.txt

WORKDIR /work
