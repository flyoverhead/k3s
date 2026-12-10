# Plan: molecule tests for every role, replacing Vagrant

Tier: feature. Spec: `spec.md` in this folder.

## Tasks

1. **Harness:** copy and adapt the docker collection's harness.
   - Files: `extensions/molecule/{config.yml,requirements.txt,requirements.yml}` and
     `extensions/molecule/utils/{image,controller,playbooks}/`.
   - Changes:
     - `--limit=${MOLECULE_DISTRO}:&${MOLECULE_SCENARIO_NAME}`;
     - `run.sh` defaults to `debian13`;
     - the image declares volumes for `/var/lib/rancher` and `/var/lib/kubelet`;
     - container hostname = inventory name;
     - the controller gets helm v4.3.3, sudo and the kubernetes client;
     - the collection requirements add ansible.utils and kubernetes.core.
   - Test: `task molecule -- cluster debian13 create`, then `destroy`.
   - Done when: the three containers start, accept SSH and are removed again.
2. **Inventory:** `extensions/molecule/inventory/hosts.yml` and `group_vars/molecule.yml`.
   - Content: distro and scenario group trees, the spec's IP plan, the controller owner
     and group, the playbook's version variables, the LB range and the kube-vip address.
   - Test: `ansible-inventory --graph` and
     `ansible <distro>:&<scenario> --list-hosts` for each pair.
   - Done when: each pair lists exactly its nodes.
3. **Role and playbook fixes:** `roles/k3s/tasks/config.yml` waits for the node to
   register; `playbooks/files` and `playbooks/templates` move to `playbooks/plays/`; the
   two comments naming the old paths are updated.
   - Test: the `cluster` scenario's converge.
   - Done when: a fresh cluster converges.
4. **cluster scenario:** `extensions/molecule/cluster/{molecule.yml,converge.yml,verify.yml}`.
   - Converge: the bundled playbook for `cluster_<distro>`.
   - Verify: as in the spec, including the `patches` JSON patch.
   - Test: `task molecule -- cluster <distro>` for each of the three distros.
   - Done when: all three pass, including idempotence.
5. **ha scenario:** `extensions/molecule/ha/`, with three servers and one agent.
   - Verify: the API answers on the VIP; three nodes carry the etcd and control-plane
     roles.
   - Test: `task molecule -- ha debian13`.
   - Done when: it passes.
6. **update scenario:** `extensions/molecule/update/`.
   - Converge: a play with an older `k3s_version`, then the default.
   - Verify: the version, no node cordoned, and drain/uncordon ran.
   - Test: `task molecule -- update debian13`.
   - Done when: it passes.
7. **uninstall scenario:** `extensions/molecule/uninstall/`.
   - Converge: the role, then the playbook with `k3s_uninstall: true`.
   - Verify: the files, the service and the controller kubeconfig are gone.
   - Also fix the agent coverage of `plays/uninstall.yml` and the unconditional reboot,
     if they're small; otherwise record them.
   - Test: `task molecule -- uninstall debian13`.
   - Done when: it passes, including idempotence.
8. **CI:** `.github/scripts/molecule-scenarios.sh` and `.github/workflows/ci.yml`.
   - The script: cluster runs on every distro and the rest on debian13. A change under
     `roles/` or `playbooks/` selects every scenario that imports the playbook or names
     the role.
   - The workflow: the changes and molecule jobs from the docker collection, plus helm
     and the pip requirements on the runner.
   - Test: shellcheck; actionlint; a dry run of the script in a Debian container for
     push, role change, playbook change, scenario-only, docs-only, empty base and bad base.
   - Done when: each case selects as in the spec.
9. **Vagrant removal and docs:**
   - Delete `Vagrantfile` and `tests/`.
   - `Taskfile.yml`: keep only the `molecule` task.
   - `.gitignore`: drop `.vagrant`.
   - `galaxy.yml` build_ignore: drop `.vagrant`, `Vagrantfile` and `tests`; add
     `extensions` and `.github`.
   - README: requirements and a new Testing section.
   - CHANGELOG `2026-12-10`: Added, Fixed and Removed.
   - Test: `ansible-galaxy collection build`, then list the tarball.
   - Done when: no test or docs files are in it, and the README has no Vagrant mention.
10. **After CI is green:** add the passing distros (Ubuntu noble) to every role's
    `meta/main.yml`, the README platform badge and the Supported OS table, plus a
    CHANGELOG line. Then squash into one signed commit.
    - Test: CI on the PR.
    - Done when: all 6 molecule jobs and lint pass.

## Verification

- `task molecule -- cluster debian12`, `cluster debian13`, `cluster ubuntu2404`,
  `ha debian13`, `update debian13` and `uninstall debian13`.
- `yamllint -c .config/yamllint.yml .`
- `ansible-lint -c .config/ansible-lint.yml`
- `shellcheck .github/scripts/molecule-scenarios.sh extensions/molecule/utils/controller/run.sh extensions/molecule/utils/image/entrypoint.sh`
- `actionlint .github/workflows/ci.yml`
- `ansible-galaxy collection build --output-path "$TMPDIR"`, then `tar -tzf` on the
  result.
- CI on the PR: lint, changes and the 6 molecule jobs.

## Deviations

- 2026-12-10, task 1: `Taskfile.yml` was replaced with the molecule task during the
  spike, ahead of task 9, because the spike needed `task molecule`.
- 2026-12-10, task 3: done during the spike; the spec records the evidence.
- 2026-12-10, task 4: `playbooks/vars/main.yml` set `k3s_apps_enabled: true` and
  `k3s_timezone` through `include_vars`, which outranks inventory, so the
  harness's `k3s_apps_enabled: false` was ignored and converge ran into the
  csi-smb chart. The defaults moved to the use sites
  (`when: k3s_apps_enabled | default(true)` and `k3s_timezone | default('Etc/UTC')`).
  This is the third playbook bug, fixed here because it's small.
- 2026-12-10, task 7: `ansible.builtin.reboot` waits for a new kernel `boot_id`,
  which a container restart never gets (it timed out). This adds a role variable
  not in the spec: `k3s_uninstall_reboot` (default `true`, so behaviour doesn't
  change). The scenario sets it `false`, so the reboot itself is untested.
- 2026-12-10, task 7: `uninstall` and `update` set up their starting state with
  molecule's `prepare` step, so idempotence re-runs only the uninstall or the
  update. The spec had both phases in converge, which would re-install on every
  idempotence run.
- 2026-12-10, task 7: the uninstall fixes landed as planned: the uninstall play
  targets servers and agents, and the reboot and systemd reload run only when the
  service file or binary was removed.
- 2026-12-10, task 6: a `NodeNotSchedulable` event check for every node was
  dropped after it failed once in CI (run 48510575177) and passed elsewhere.
  The kubelet records that event when it notices the cordon, and the role stops
  k3s right after the drain, so the event can be lost. The drain is shown by the
  converge log (drain and uncordon report `changed` for each node). Verify checks
  the end state: the default version, Ready, and not cordoned.
- 2026-12-10, review, fixed:
  - **Uninstall reboot gate:** the systemd reload is flushed right after the files
    are removed, and the reboot also fires when k3s mounts remain. A run that failed
    after removing the binary is now completed by the next run.
  - **`k3s_uninstall_reboot: false`:** the role README says containers keep running
    until the next reboot.
  - **uninstall scenario:** gets an agent, which proves the agent coverage of
    `plays/uninstall.yml`. Prepare runs servers before agents.
  - **update verify:** checks the node count.
  - **cluster verify:** checks the cilium and cilium-envoy DaemonSets on every node.
  - **helm:** downloads are checked against the published `.sha256sum`, in CI and
    in the controller image.
  - **README:** the collection-variables line no longer says they live in
    `playbooks/vars/main.yml`.
  - **playbook.yml:** a missing agent group no longer fails the agent play's
    condition (`| default([])`). This was pre-existing.
- 2026-12-10, review, recorded and not fixed:
  - Uninstall with busy mounts (pods running) is untested: the uninstall
    scenario runs no CNI, so no pods.
  - `detect.yml` sets `k3s_node_joined` under `run_once`, so a partly joined
    cluster shares the first host's answer. This is pre-existing and out of scope.
  - The selection script needs GNU find, which the runner and the dry-run
    container have.
  - shellcheck and actionlint run locally, not in CI, as in the server and docker
    collections.
  - A skipped molecule job shows the raw matrix expression as its name.
