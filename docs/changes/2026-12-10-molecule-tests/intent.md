# Intent: molecule tests for every role, replacing Vagrant

## Problem

The collection has no integration tests in CI. `ci.yml` runs yamllint, ansible-lint and a
collection build; no role ever runs against a real system.

The only end-to-end harness is a local Vagrant setup (`Vagrantfile`, `tests/`): three
Debian 12 arm64 VMs on VMware Fusion, run by hand. It covers no Debian 13 and no Ubuntu.
The k3s role's riskiest paths are install and join, multi-server HA behind kube-vip, the
update with cordon/drain/uncordon, and uninstall. None of them runs before it reaches the
home cluster.

The server and docker collections now test every role with molecule in GitHub Actions
(flyoverhead/server #21–#25, flyoverhead/docker #29–#30). This repository should follow
the same pattern.

## Outcome

- The bundled playbook's core cluster passes converge, an idempotence pass and verify.
  The core cluster is k3s, gateway-api CRDs, cilium and reflector, with
  `k3s_apps_enabled: false`, as the Vagrant harness ran it.
  - It deploys one server and two agents on each of Debian 12, Debian 13 and Ubuntu 24.04.
  - Verify checks that all nodes are Ready, cilium and the system pods are running, the
    cilium LB pool exists and the gateway-api CRDs are installed.
- The other k3s role paths have their own scenarios on Debian 13:
  - **ha**: three servers and one agent; the API answers on the kube-vip address.
  - **update**: install an older `k3s_version`, converge with the default. The node is
    upgraded, drained and uncordoned.
  - **uninstall**: `k3s_uninstall: true` removes the service, the binary, the data
    directories and the local kubeconfig.
- `helm`, `resources` and `patches` run on the controller against a cluster. The core
  cluster scenario covers them: cilium and reflector go through `helm`, and gateway-api
  and the LB pool go through `resources`. Verify also applies one JSON patch with
  `patches`, which the playbook never uses.
- GitHub Actions runs the scenarios on free GitHub-hosted runners: only the changed ones
  on a pull request, and all of them on push to `main`, weekly and on manual dispatch.
  The selection script is the hardened one from the server and docker collections. Six
  jobs in total.
- A second converge that reports `changed` fails the job.
- After CI passes, the README and each role's `meta/main.yml` list the platforms that
  are actually tested, adding Ubuntu 24.04 if it passes.
- The Vagrant harness is gone: `Vagrantfile`, `tests/`, the Taskfile tasks, the README
  section, and the `.gitignore` and `galaxy.yml` entries.
- `task molecule -- <scenario> [distro] [command]` runs a scenario locally on macOS with
  only Docker.

## Affected

- Repository `flyoverhead/k3s`:
  - new `extensions/molecule/`;
  - `ci.yml` and the selection script;
  - Taskfile, README, CHANGELOG and `galaxy.yml`;
  - each role's `meta/main.yml`.
- Role behaviour and variables don't change. A bug a test exposes is fixed here only if
  it's small; otherwise it's recorded and split out.

## Constraints

- Free plans and open-source tools only.
- The harness reuses the docker collection's: systemd containers over SSH, static IPs, a
  controller container for macOS, the Azure Ubuntu mirror, and the binfmt/cgroupns and
  rshared-mount lessons. Each scenario needs several containers per distro, so the
  inventory gets per-distro groups.
- Optional apps (`k3s_apps_enabled: true`: csi-smb, cert-manager, minio, registry,
  gitea, pihole, external-dns) are out of scope. They need an SMB share and vaulted
  credentials.
- Nothing runs against real hosts.

## Open questions

- k3s and cilium (with kube-proxy replacement) inside privileged containers are unproven,
  both on Docker Desktop and on the GitHub runner kernel. A local spike of one server and
  one agent on Debian 13 settles this before the spec.
- The k3s role waits for each node to be Ready before cilium is installed, and with
  `flannel-backend: none` a node stays NotReady until a CNI runs. The spike shows whether
  the bundled playbook can bring up a fresh cluster at all.
- Whether `uninstall`'s final reboot works in a container (the restart policy brings it
  back) or needs a mock.

## Links

- flyoverhead/docker `docs/changes/2026-12-09-molecule-tests/`
