# Spec: molecule tests for every role, replacing Vagrant

Intent: `intent.md` in this folder.

## Spike (2026-12-10)

Run locally on Docker Desktop (arm64, linuxkit 7.0 kernel), with one server and one agent
on Debian 13 and the docker collection's harness:

- k3s runs in the privileged systemd containers. Both nodes joined, the API answered the
  controller, and cilium 1.20.1 with `kubeProxyReplacement: true` ran on both nodes.
  Nodes went Ready and coredns and metrics-server got pod IPs. Each node used about
  0.8–1.0 GiB of memory.
- **Bug 1, the role:** `config | wait for node is up and running` waits for `Ready`. The
  role always sets `flannel-backend: none`, so a node stays NotReady ("cni plugin not
  initialized") until `plays/config.yml` installs cilium, which runs after the role. A
  fresh cluster never came up.
- **Bug 2, the playbook:** the plays in `playbooks/plays/` look up
  `api-gateway/namespace.yaml`, `cilium/values.j2` and similar files relative to their
  own directory. The files lived in `playbooks/files` and `playbooks/templates`, so the
  lookup failed ("File not found"). The plays have been in a subdirectory since the
  first commit, so this never worked as shipped.
- cilium-operator runs 3 replicas with anti-affinity, so helm's `--wait` needs 3 nodes.
  With 2 nodes the third replica stays Pending and the release times out.
- Not proven yet: the GitHub runner kernel (x86_64). The first CI run settles it.

## Approach

Copy the docker collection's harness and extend it for multi-node scenarios. The bundled
playbook is what users run, so the cluster scenarios converge it rather than the roles
alone.

Rejected:
- **k3d or kind:** they replace the role's install path, the very thing under test.
- **One container per distro, as in server and docker:** k3s agents, HA and drain all
  need several nodes.
- **Testing `helm`, `resources` and `patches` in isolated scenarios:** each needs a
  running cluster, so they would duplicate the cluster scenario.

### Scenarios

| Scenario | Distros | Nodes | Converge |
|---|---|---|---|
| `cluster` | debian12, debian13, ubuntu2404 | 1 server, 2 agents | bundled playbook |
| `ha` | debian13 | 3 servers, 1 agent | bundled playbook; kube-vip on `kube_vip_api_address` |
| `update` | debian13 | 1 server, 2 agents | the playbook with an older `k3s_version`, then with the default |
| `uninstall` | debian13 | 1 server | the `k3s` role, then the playbook with `k3s_uninstall: true` |

Six CI jobs. `cluster`, `ha` and `update` have 3 or more nodes because of
cilium-operator's 3 replicas. `uninstall` runs the role without cilium, which now works
thanks to the fix for bug 1.

### Inventory

One inventory, shared by all scenarios, as in the other collections. Hosts sit in two
group trees:

- **distro groups** (`debian12`, `debian13`, `ubuntu2404`), which carry
  `molecule_base_image` and `molecule_distro`;
- **scenario groups** (`cluster`, `ha`, `update`, `uninstall`). Each has a
  `<scenario>_<distro>` child with `_server` and `_agent` children, which become
  `k3s_server_group` and `k3s_agent_group`.

`groups[]` ignores `--limit`, so each scenario and distro needs its own server and agent
groups.

`config.yml` limits each run with `--limit=${MOLECULE_DISTRO}:&${MOLECULE_SCENARIO_NAME}`:
create, converge and destroy touch only the scenario's hosts for that distro. A scenario
run therefore needs a distro. `run.sh` defaults to `debian13`, and each scenario
converges for `MOLECULE_DISTRO`.

Container hostnames equal the inventory names. The role looks up the Node named
`inventory_hostname`.

IP plan, as last octets on the `molecule_network.subnet` /24; Docker hands out the lower half (`ip_range`) dynamically:

| Range | Use |
|---|---|
| `.131–.133` | cluster debian12 |
| `.141–.143` | cluster debian13 |
| `.151–.153` | cluster ubuntu2404 |
| `.161–.164` | ha |
| `.171–.173` | update |
| `.181` | uninstall |
| `.230` | kube-vip API address |
| `.240–.250` | cilium LB pool (`k3s_lb_ip_range`) |

### Controller

The role and the playbook delegate kubeconfig and API work to `localhost` (the controller):

- **Locally,** the controller container gets `helm` (pinned, v4.3.3), `sudo` and the
  `kubernetes` Python client.
- **In CI,** the runner installs the same `helm` and the pip requirements.

`k3s_controller_config.owner` comes from `$USER` (`root` if unset), and `.group` from
`id -gn`. The role's default `group: staff` exists only on macOS.

### Role and playbook fixes in this change

1. `roles/k3s/tasks/config.yml`: wait for the Node to register (`k8s_info` until it
   returns the node, 36 × 5 s), not for `Ready`. Readiness is checked after the CNI is
   installed: by the update path's own wait, and by verify.
2. Move `playbooks/files` and `playbooks/templates` to `playbooks/plays/`, next to the
   plays that look them up. Update the two comments that name the old paths.
3. Anything else the scenarios expose is fixed here only if it's small; otherwise it's
   recorded in plan.md and split out. Known candidates:
   - `plays/uninstall.yml` targets only the servers, so agents keep k3s.
   - `uninstall.yml` reboots on every run, so a second uninstall reports `changed`.

## Interfaces

- **Role behaviour change, flagged:** `flyoverhead.k3s.k3s` no longer waits for the node
  to be Ready, only for it to register. A caller that relied on Ready after the role must
  install a CNI first, which was already necessary because the role disables flannel.
- **Playbook layout change, flagged:** `playbooks/files/` and `playbooks/templates/`
  move under `playbooks/plays/`. The playbook's entry point and variables are unchanged.
- No variable is added or renamed. The playbook reads `cilium_version`,
  `reflector_version`, `gateway_api_version` and `kube_vip_version` without defaults.
  The molecule inventory sets them, as the Vagrant one did. Adding defaults is a separate
  decision.
- `task molecule -- <scenario> [distro] [command]` replaces `task deploy`, `destroy` and
  `provision`.

## Behaviour

- Each scenario runs destroy, create, converge, idempotence, verify, destroy. A second
  converge that reports `changed` fails.
- **Verify:**
  - **cluster:**
    - every node is Ready;
    - every kube-system pod is Running and Ready: cilium, cilium-envoy, cilium-operator
      3/3, coredns, metrics-server, reflector;
    - the gateway-api CRDs exist, and so do the cilium GatewayClass,
      `CiliumLoadBalancerIPPool/default-pool` with the configured range and
      `CiliumL2AnnouncementPolicy/default-policy`;
    - each node runs the default `k3s_version`;
    - `flyoverhead.k3s.patches` applies one JSON patch, an annotation on the coredns
      Deployment, and verify reads it back. A second run of the patch reports no change.
  - **ha:** the API answers on `kube_vip_api_address`, port 6443, and three nodes carry the
    `control-plane` and `etcd` roles.
  - **update:**
    - every node runs the default version and none is cordoned;
    - the converge log shows the drain and uncordon tasks ran rather than skipped.
  - **uninstall:**
    - no `k3s.service`, `/usr/local/bin/k3s`, `/etc/rancher` or `/var/lib/rancher`;
    - no kubeconfig on the controller.
    - `ansible.builtin.reboot` restarts the container (systemd exits and the restart
      policy brings it back). If that doesn't work in a container, the scenario mocks the
      reboot and records it.
- **CI selection:**
  - `cluster` runs on all three distros; the other scenarios on debian13.
  - A change under `roles/` or `playbooks/` selects every scenario whose `converge.yml`
    imports the playbook or names the role, so a `k3s` role change runs all six.
  - A harness change runs everything.
  - The script keeps the hardened error handling from server #25.

## Rollback

Revert the PR. The role fix and the directory move are independent commits' worth of
change, but they ship squashed. Reverting restores the old (broken) wait and paths.

## Testing

- All 6 pairs pass locally, then in CI.
- yamllint, ansible-lint (production profile), shellcheck and actionlint pass.
- The collection build excludes `extensions/`, `.github/` and `docs/`.
- A dry run of the selection script covers push, a role change, a playbook change, a
  scenario-only change, docs only, an empty base and a bad base.

## Out of scope

- The optional apps (`k3s_apps_enabled: true`).
- kube-vip ARP on a real L2 network: the test checks only that the VIP answers on the
  Docker bridge.
- arm64 in CI; it's run locally only.
- Defaults for the playbook's version variables.
