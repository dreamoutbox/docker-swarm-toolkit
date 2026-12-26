# docker-swarm-toolkit

Modular shell scripts for provisioning a Docker Swarm cluster over SSH.

## What It Does

1. Checks if Docker is installed on each node and installs it via `https://get.docker.com` if missing.
2. Initializes Docker Swarm on the first manager node using its private IP (`--advertise-addr`).
3. Joins remaining manager nodes (default: first 3 nodes for Raft quorum) and worker nodes (default: 4th+ nodes).
4. Skips `init` or `join` automatically if a node is already in an `active` swarm.
5. Verifies cluster membership with `docker node ls`.

## Prerequisites

- Bash 4+ and OpenSSH client locally.
- SSH key access to all target nodes (`root` by default, or a user with `sudo` via `--ssh_user`).
- Required firewall ports open between nodes:
  - `22/tcp` (SSH)
  - `2377/tcp` (Swarm cluster management)
  - `7946/tcp` and `7946/udp` (node communication)
  - `4789/udp` (overlay network traffic)

## Usage

```bash
./setup-docker-swarm.sh \
  --ssh_private_key=.ssh/id_ed25519 \
  --node_1_public_ip=<node-1-public-ip> \
  --node_1_private_ip=<node-1-private-ip> \
  --node_2_public_ip=<node-2-public-ip> \
  --node_2_private_ip=<node-2-private-ip> \
  --node_3_public_ip=<node-3-public-ip> \
  --node_3_private_ip=<node-3-private-ip> \
  --node_3_ssh_private_key=.ssh/id_ed25519 \
  --node_3_role=manager
```

### Options

| Option | Required | Description |
| --- | --- | --- |
| `--ssh_private_key=<path>` | Yes (unless set per node) | Default SSH private key for all nodes. |
| `--ssh_user=<user>` | No | Default SSH username (default: `root`). Non-root users run Docker commands with `sudo`. |
| `--node_<N>_public_ip=<ip>` | Yes | Public IP address used for SSH connections. |
| `--node_<N>_private_ip=<ip>` | Yes | Private IP address used for Swarm `--advertise-addr`. |
| `--node_<N>_ssh_private_key=<path>` | No | Per-node SSH private key. Falls back to `--ssh_private_key`. |
| `--node_<N>_ssh_user=<user>` | No | Per-node SSH username. Falls back to `--ssh_user`. |
| `--node_<N>_role=<manager\|worker>` | No | Node role. Defaults to `manager` for nodes 1–3 and `worker` for 4th+ nodes. |

Run `./setup-docker-swarm.sh --help` for full CLI help.

## Smoke-Testing a Live Swarm

After setup, verify node health, manager quorum, global scheduling, Swarm DNS, and cross-node overlay networking (`4789/udp`) against any manager node:

```bash
./test-docker-swarm.sh \
  --host=<manager-public-ip> \
  --ssh_private_key=.ssh/id_ed25519 \
  --expected_nodes=3
```

The smoke test deploys a temporary global `nginx:alpine` service on an attachable overlay network, probes both the service VIP and every node's task endpoint via `tasks.<service>`, and automatically removes the temporary service and network on exit.

Run `./test-docker-swarm.sh --help` for optional flags (`--ssh_user`, `--timeout`, `--image`).

## NFSv4.1 Shared Storage

Provision single-server NFSv4.1 (`vers3=n`, `root_squash`, `hard`, `sec=sys`) over VPC private networking, inspect node health/config, and test cross-node read/write in Docker Swarm:

### 1. Setup NFS

```bash
./setup-nfs.sh \
  --ssh_private_key=.ssh/id_ed25519 \
  --node_1_public_ip=<node-1-public-ip> \
  --node_1_private_ip=<node-1-private-ip> \
  --node_2_public_ip=<node-2-public-ip> \
  --node_2_private_ip=<node-2-private-ip> \
  --node_3_public_ip=<node-3-public-ip> \
  --node_3_private_ip=<node-3-private-ip>
```

- Node 1 is the default NFS server (`--nfs_server_node=1`); export path defaults to `/srv/nfs/docker-data` (`--export_path`).
- Exports are scoped to each node's private IP by default (override with `--allowed_cidr=<vpc-cidr>`).
- UFW rules (`2049/tcp` on the VPC interface) are added only if UFW is already active. Ensure your cloud firewall allows `2049/tcp` between VPC nodes.
- Installs `nfs-common` on all nodes so Docker's `local` NFS volume driver works directly.

### 2. Inspect NFS Health & Config

```bash
./inspect-nfs.sh \
  --ssh_private_key=.ssh/id_ed25519 \
  --node_1_public_ip=<node-1-public-ip> \
  --node_1_private_ip=<node-1-private-ip> \
  --node_2_public_ip=<node-2-public-ip> \
  --node_2_private_ip=<node-2-private-ip> \
  --node_3_public_ip=<node-3-public-ip> \
  --node_3_private_ip=<node-3-private-ip>
```

Checks `nfs-kernel-server` status, `/etc/nfs.conf` (`vers3=n`, `vers4=y`, `vers4.1=y`), export ownership (`nobody:nogroup`), `root_squash`, port `2049/tcp` listener, UFW status, `nfs-common` on each client, and TCP reachability to `<server-private-ip>:2049`.

### 3. Test NFS End-to-End on Swarm

```bash
./test-nfs.sh \
  --host=<manager-public-ip> \
  --nfs_server_private_ip=<nfs-server-private-ip> \
  --ssh_private_key=.ssh/id_ed25519 \
  --expected_nodes=3
```

Deploys a temporary global Swarm service mounting the NFSv4.1 volume on every node, verifies every node can write and read all other nodes' marker files, verifies `root_squash` ownership on the NFS server, and cleans up all temporary resources on exit.

## Ansible Control Environment

Install Ansible globally on your control machine using `uv tool` (`ansible-core`, `ansible-lint`, and Galaxy collections `community.docker`, `ansible.posix`, `community.general`):

```bash
./setup-ansible.sh
```

Checks if `uv` is installed (installs it via `https://astral.sh/uv/install.sh` if missing), installs `ansible-core` and `ansible-lint` into `~/.local/bin`, installs Galaxy collections from [`ansible/requirements.yml`](ansible/requirements.yml) into `~/.ansible/collections`, and verifies all tools and collections. Pass `--upgrade` to refresh packages and collections. (A project-local `.venv` variant is preserved on branch `ansible-local-venv`.)

### Running via `ansible/*-ansible.sh` Wrappers

Copy the example inventory once (`ansible/inventory.ini` is gitignored), fill in your node IPs and SSH key, and run the wrappers (see [`ansible/README.md`](ansible/README.md) for the full guide):

```bash
cp ansible/inventory.example.ini ansible/inventory.ini
# Edit ansible/inventory.ini with your node IPs and SSH key

./ansible/setup-docker-swarm-ansible.sh
./ansible/test-docker-swarm-ansible.sh --expected_nodes=3
./ansible/setup-nfs-ansible.sh
./ansible/inspect-nfs-ansible.sh
./ansible/test-nfs-ansible.sh --expected_nodes=3
```

## Examples

- [`examples/nginx-nfs-browser/`](examples/nginx-nfs-browser/README.md) — Deploy a global Nginx stack serving the shared NFS directory listing over HTTP (`autoindex on`), add files to NFS, inspect stack services, and verify files across every node.

## Structure

Each reusable function and stage lives in its own single-purpose script:

- [`setup-docker-swarm.sh`](setup-docker-swarm.sh) — Main cluster setup orchestrator.
- [`test-docker-swarm.sh`](test-docker-swarm.sh) — End-to-end Swarm health and overlay smoke-test orchestrator.
- [`setup-nfs.sh`](setup-nfs.sh) — NFSv4.1 server and client setup orchestrator.
- [`inspect-nfs.sh`](inspect-nfs.sh) — NFS health and configuration inspector across all nodes.
- [`test-nfs.sh`](test-nfs.sh) — End-to-end Swarm NFS mount, cross-node R/W, and `root_squash` test.
- [`setup-ansible.sh`](setup-ansible.sh) — Global Ansible + `uv tool` setup orchestrator.
- `ansible/` — [`README.md`](ansible/README.md) tutorial, inventory-driven `*-ansible.sh` wrappers, playbooks (`ansible/playbooks/`), modular roles (`ansible/roles/`), Galaxy manifest ([`requirements.yml`](ansible/requirements.yml)), and [`inventory.example.ini`](ansible/inventory.example.ini).
- `scripts/subs/docker-swarm/` — Standalone setup sub-stage scripts (one task per file):
  - [`install-docker.sh`](scripts/subs/docker-swarm/install-docker.sh)
  - [`init-swarm.sh`](scripts/subs/docker-swarm/init-swarm.sh)
  - [`get-join-token.sh`](scripts/subs/docker-swarm/get-join-token.sh)
  - [`join-swarm.sh`](scripts/subs/docker-swarm/join-swarm.sh)
  - [`verify-swarm.sh`](scripts/subs/docker-swarm/verify-swarm.sh)
- `scripts/subs/docker-swarm-test/` — Standalone smoke-test sub-stage scripts (one task per file):
  - [`check-nodes.sh`](scripts/subs/docker-swarm-test/check-nodes.sh)
  - [`deploy-smoke-service.sh`](scripts/subs/docker-swarm-test/deploy-smoke-service.sh)
  - [`check-overlay-routing.sh`](scripts/subs/docker-swarm-test/check-overlay-routing.sh)
  - [`cleanup-smoke-service.sh`](scripts/subs/docker-swarm-test/cleanup-smoke-service.sh)
- `scripts/subs/nfs/` — Standalone NFS setup sub-stage scripts (one task per file):
  - [`install-nfs-server.sh`](scripts/subs/nfs/install-nfs-server.sh)
  - [`configure-nfs-v41.sh`](scripts/subs/nfs/configure-nfs-v41.sh)
  - [`configure-exports.sh`](scripts/subs/nfs/configure-exports.sh)
  - [`configure-ufw.sh`](scripts/subs/nfs/configure-ufw.sh)
  - [`install-nfs-client.sh`](scripts/subs/nfs/install-nfs-client.sh)
- `scripts/subs/nfs-inspect/` — Standalone NFS inspection sub-stage scripts:
  - [`inspect-server.sh`](scripts/subs/nfs-inspect/inspect-server.sh)
  - [`inspect-client.sh`](scripts/subs/nfs-inspect/inspect-client.sh)
- `scripts/subs/nfs-test/` — Standalone NFS Swarm test sub-stage scripts:
  - [`container-probe.sh`](scripts/subs/nfs-test/container-probe.sh)
  - [`run-nfs-probe-service.sh`](scripts/subs/nfs-test/run-nfs-probe-service.sh)
  - [`verify-root-squash.sh`](scripts/subs/nfs-test/verify-root-squash.sh)
  - [`cleanup-nfs-test.sh`](scripts/subs/nfs-test/cleanup-nfs-test.sh)
- `scripts/subs/ansible/` — Standalone Ansible setup sub-stage scripts:
  - [`install-uv.sh`](scripts/subs/ansible/install-uv.sh)
  - [`install-ansible-tools.sh`](scripts/subs/ansible/install-ansible-tools.sh)
  - [`install-collections.sh`](scripts/subs/ansible/install-collections.sh)
  - [`verify-ansible.sh`](scripts/subs/ansible/verify-ansible.sh)
- `scripts/shared/` — Reusable helper functions (one function per file) and [`constants.sh`](scripts/shared/constants.sh).
- `tests/` — Unit and mocked-SSH integration tests:
  - [`tests/setup_docker_swarm_test.sh`](tests/setup_docker_swarm_test.sh)
  - [`tests/test_docker_swarm_test.sh`](tests/test_docker_swarm_test.sh)
  - [`tests/nfs_setup_test.sh`](tests/nfs_setup_test.sh)
  - [`tests/nfs_inspect_test.sh`](tests/nfs_inspect_test.sh)
  - [`tests/nfs_test_test.sh`](tests/nfs_test_test.sh)
  - [`tests/example_nginx_nfs_browser_test.sh`](tests/example_nginx_nfs_browser_test.sh)
  - [`tests/setup_ansible_test.sh`](tests/setup_ansible_test.sh)
  - [`tests/ansible_wrappers_test.sh`](tests/ansible_wrappers_test.sh)

## Testing

```bash
./tests/setup_docker_swarm_test.sh
./tests/test_docker_swarm_test.sh
./tests/nfs_setup_test.sh
./tests/nfs_inspect_test.sh
./tests/nfs_test_test.sh
./tests/example_nginx_nfs_browser_test.sh
./tests/setup_ansible_test.sh
./tests/ansible_wrappers_test.sh
```
