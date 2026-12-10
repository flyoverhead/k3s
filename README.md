# `flyoverhead.k3s`

[![Version](https://img.shields.io/badge/version-3.0.1-blue)](galaxy.yml)
[![ansible-core](https://img.shields.io/badge/ansible--core-%E2%89%A52.16-black?logo=ansible&logoColor=white)](https://docs.ansible.com/ansible-core/devel/index.html)
[![License](https://img.shields.io/badge/license-GPL--3.0--only-green)](https://www.gnu.org/licenses/gpl-3.0)
[![Platform](https://img.shields.io/badge/platform-Debian%2012%20%7C%2013%20%7C%20Ubuntu%2024.04-A81D33?logo=debian&logoColor=white)](#-supported-os)
[![Roles](https://img.shields.io/badge/roles-4-orange)](#-roles)

K3s cluster deployment and management: bootstrapping nodes with k3s binaries and kubeconfig, joining agents, updating nodes with cordon/drain/uncordon, and coordinating Helm releases, Kubernetes manifests, and JSON patches across the cluster.

## 🚀 Quick Start

### Requirements

- `ansible-core >=2.16`

- Collections: `ansible.posix >=1.5.4`, `ansible.utils >=2.5.0`, `community.general >=8.0.0`, `kubernetes.core >=3.4.3`

- `kubernetes` and `jsonpatch` on the controller

- **`helm` binary on the controller** — `kubernetes.core.helm` shells out to it, and nothing in this collection installs it

- Task `>=3.20` and Docker for the molecule tests

### Installation

Installing the collection dependencies:

```bash
ansible-galaxy collection install -r requirements.yml
pip install -r requirements.txt
```

Installing the collection itself:

```bash
ansible-galaxy collection install git+https://github.com/flyoverhead/k3s
```

### Roles usage

Full documentation and usage examples of role `<role>` can be found in `roles/<role>/README.md`.

Run `flyoverhead.k3s.k3s` on both server and agent nodes. It detects whether k3s is installed, installs it if not, updates it if a newer version is declared, and applies the k3s configuration. On multi-server clusters, it applies kube-vip for HA before agents join, because agents are given the VIP as their API endpoint.

Use `flyoverhead.k3s.helm`, `flyoverhead.k3s.resources` and `flyoverhead.k3s.patches` to manage cluster state after bootstrap. They depend on the controller host having a kubeconfig and access to the cluster API.

### Example Playbook

```yaml
---
- name: k3s cluster
  hosts: all
  gather_facts: true
  serial: 1  # servers first, sequentially
  roles:
    - role: flyoverhead.k3s.k3s

- name: k3s agents
  hosts: '{{ groups["k3s_agent"] }}'
  gather_facts: true
  serial: '{{ k3s_agent_serial | default(1) }}'  # increase for faster first build
  roles:
    - role: flyoverhead.k3s.k3s

- name: cluster apps
  hosts: localhost
  gather_facts: false
  roles:
    - role: flyoverhead.k3s.helm
    - role: flyoverhead.k3s.resources
    - role: flyoverhead.k3s.patches
```

## Collection variables

These variables control cluster-wide behavior. Set them in the inventory or per play; the playbook defaults the ones it does not require.

| Variable | Default | Description |
| :--- | :--- | :--- |
| `k3s_agent_serial` | `1` | Agents per task run (raise to parallelise a first build; serial is play-level and cannot be conditional on update vs. install) |
| `k3s_apps_enabled` | `true` | Deploy the optional app stack (pihole, minio, gitea, registry, csi-smb, external-dns); the molecule tests set false to scope to the core cluster |
| `k3s_timezone` | `Etc/UTC` | Timezone used by pihole and other apps that consume it; set this before deploy if the cluster runs in a different region |

## 🖥 Supported OS

| OS | Status |
| :--- | :--- |
| Debian 12 "Bookworm" (AArch64, x86_64) | Tested (molecule): `cluster` |
| Debian 13 "Trixie" (AArch64, x86_64) | Tested (molecule): every scenario |
| Ubuntu 24.04 "Noble" (AArch64, x86_64) | Tested (molecule): `cluster` |

`ha`, `update` and `uninstall` run on Debian 13 only. x86_64 runs in CI; AArch64 was
run locally. Everything is apt-based and Debian-family only.

## 📦 Roles

| Name | Description |
| :--- | :--- |
| [`k3s`](roles/k3s/README.md) | Cluster node: binary, config.yaml, k3s.service, kubeconfig, kube-vip for HA, safe updates |
| [`helm`](roles/helm/README.md) | Helm repositories and chart releases |
| [`resources`](roles/resources/README.md) | Kubernetes manifests, from templates, files or inline definitions |
| [`patches`](roles/patches/README.md) | JSON patches against existing cluster resources |

## ⚠️ Gotchas

Four things here deserve your attention before a first deploy:

- **`roles/k3s` uninstall reboots the node** when it removed k3s (`k3s_uninstall_reboot: false` skips it). Set `k3s_uninstall: true` only when you intend a destructive teardown.

- **`k3s_config.cluster_cidr` cannot be changed on a live cluster.** etcd holds already-allocated pod addresses; changing it requires a full cluster rebuild with new data directories.

- **Agent updates are serial by default, including on a fresh install.** `serial` is play-level and evaluated before any facts exist, so it cannot be conditional on whether the run is an upgrade. Raise `k3s_agent_serial` to parallelise a first build if speed matters.

- **`reuse_values` defaults to `false` as of 2.0.0.** Every chart re-renders from its `values.j2` on each run. Any chart whose live values were changed outside Ansible will show drift on the first apply.

## 🧪 Testing

molecule scenarios under `extensions/molecule/` run in CI. Each node is a systemd
container built from the official image, reached over SSH as a sudo user; the
controller (CI runner or a local container) holds the kubeconfig and runs helm. The
sequence is converge, idempotence (any `changed` fails), verify.

| Scenario | Distributions | Nodes | Covers |
| :--- | :--- | :--- | :--- |
| `cluster` | Debian 12, Debian 13, Ubuntu 24.04 | 1 server, 2 agents | the bundled playbook's core cluster: k3s, gateway-api CRDs, cilium, reflector; the `patches` role |
| `ha` | Debian 13 | 3 servers, 1 agent | embedded etcd and the API on the kube-vip address |
| `update` | Debian 13 | 1 server, 2 agents | upgrade from the previous minor with cordon, drain and uncordon |
| `uninstall` | Debian 13 | 1 server | `k3s_uninstall: true`, and that a second run changes nothing |

```bash
task molecule -- cluster                      # debian13
task molecule -- cluster ubuntu2404           # one distribution
task molecule -- ha debian13 converge         # any molecule command
```

`task molecule` runs molecule in a controller container on the test network, because
Docker Desktop on macOS does not route to container IPs; it needs only Docker. On
Linux, `MOLECULE_DISTRO=debian13 molecule test -s cluster` works directly after
`pip install -r extensions/molecule/requirements.txt`, the collection installs from
`extensions/molecule/requirements.yml` and `.`, and `helm` on the `PATH`.

CI runs the scenarios a pull request touches: any change under `roles/` or
`playbooks/` runs all six. Push to `main`, the Monday schedule and a manual run test
everything. Not covered: the optional apps (`k3s_apps_enabled`), kube-vip ARP on a
real L2 network, the reboot after uninstall (a container keeps the host's boot ID,
so the scenario sets `k3s_uninstall_reboot: false`), and arm64 in CI (local runs on
Apple Silicon cover it).

## 📄 License

GPL-3.0-only.
