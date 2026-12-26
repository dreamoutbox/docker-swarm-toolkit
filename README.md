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

## Structure

Each reusable function and stage lives in its own single-purpose script:

- [`setup-docker-swarm.sh`](setup-docker-swarm.sh) — Main cluster setup orchestrator.
- [`test-docker-swarm.sh`](test-docker-swarm.sh) — End-to-end Swarm health and overlay smoke-test orchestrator.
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
- `scripts/shared/` — Reusable helper functions (one function per file) and [`constants.sh`](scripts/shared/constants.sh).
- `tests/` — Unit and mocked-SSH integration tests:
  - [`tests/setup_docker_swarm_test.sh`](tests/setup_docker_swarm_test.sh)
  - [`tests/test_docker_swarm_test.sh`](tests/test_docker_swarm_test.sh)

## Testing

```bash
./tests/setup_docker_swarm_test.sh
./tests/test_docker_swarm_test.sh
```
