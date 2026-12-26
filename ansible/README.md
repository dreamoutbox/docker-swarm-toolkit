# Ansible Guide

Manage Docker Swarm and NFSv4.1 across your cluster using Ansible playbooks and a local gitignored inventory file.

## 1. Install Ansible (One-Time)

From the repository root:

```bash
./setup-ansible.sh
```

This checks for `uv` (installs it if missing), installs `ansible-core` and `ansible-lint` globally into `~/.local/bin`, and installs required Galaxy collections (`community.docker`, `ansible.posix`, `community.general`) into `~/.ansible/collections`.

## 2. Create Your Local Inventory

Copy the example inventory to `ansible/inventory.ini` (already in `.gitignore` so real IPs and paths are never committed):

```bash
cp ansible/inventory.example.ini ansible/inventory.ini
```

Edit `ansible/inventory.ini` with your node public IPs, VPC private IPs, roles, NFS server host, and SSH key:

```ini
[swarm_managers]
node1 ansible_host=<node-1-public-ip> private_ip=<node-1-private-ip> swarm_role=manager
node2 ansible_host=<node-2-public-ip> private_ip=<node-2-private-ip> swarm_role=manager
node3 ansible_host=<node-3-public-ip> private_ip=<node-3-private-ip> swarm_role=manager

[swarm_workers]
# node4 ansible_host=<node-4-public-ip> private_ip=<node-4-private-ip> swarm_role=worker

[swarm_nodes:children]
swarm_managers
swarm_workers

[nfs_server]
node1

[all:vars]
ansible_user=root
ansible_ssh_private_key_file=.ssh/id_ed25519
```

Notes:
- To use a different SSH key or user for a specific node, set `ansible_ssh_private_key_file=...` or `ansible_user=...` directly on that host's line.
- Put your first 3 nodes in `[swarm_managers]` for Raft consensus quorum; put 4th+ nodes in `[swarm_workers]`.
- Set `[nfs_server]` to whichever node hosts the NFSv4.1 export (default: `node1`).

## 3. Run the Wrapper Scripts

All `*-ansible.sh` wrappers read `ansible/inventory.ini` automatically (pass `--inventory=<path>` to use a different inventory file).

### Setup & Test Docker Swarm

```bash
# Optional dry-run first
./ansible/setup-docker-swarm-ansible.sh --check --diff

# Setup Docker and initialize/join Swarm
./ansible/setup-docker-swarm-ansible.sh

# Verify node health, manager quorum, and cross-node overlay routing
./ansible/test-docker-swarm-ansible.sh --expected_nodes=3
```

### Setup, Inspect & Test NFSv4.1

```bash
# Optional dry-run first
./ansible/setup-nfs-ansible.sh --check --diff

# Setup NFSv4.1 server (vers3=n, root_squash) and install nfs-common on all nodes
./ansible/setup-nfs-ansible.sh

# Inspect NFS server and client health/config across all nodes
./ansible/inspect-nfs-ansible.sh

# End-to-end Swarm NFSv4.1 mount, cross-node read/write, and root_squash test
./ansible/test-nfs-ansible.sh --expected_nodes=3
```

### Common Wrapper Options

| Wrapper | Optional Flags |
| --- | --- |
| `./ansible/setup-docker-swarm-ansible.sh` | `--inventory=<path>`, `--check`, `--diff` |
| `./ansible/test-docker-swarm-ansible.sh` | `--inventory=<path>`, `--expected_nodes=<N>`, `--timeout=<sec>`, `--image=<img>` |
| `./ansible/setup-nfs-ansible.sh` | `--inventory=<path>`, `--export_path=<path>`, `--allowed_cidr=<cidr>`, `--vpc_interface=<iface>`, `--check`, `--diff` |
| `./ansible/inspect-nfs-ansible.sh` | `--inventory=<path>`, `--export_path=<path>` |
| `./ansible/test-nfs-ansible.sh` | `--inventory=<path>`, `--export_path=<path>`, `--expected_nodes=<N>`, `--timeout=<sec>`, `--image=<img>` |

## 4. Direct `ansible-playbook` Usage (Optional)

You can also run any playbook directly without the wrapper scripts:

```bash
ansible-playbook -i ansible/inventory.ini ansible/playbooks/setup-docker-swarm.yml
ansible-playbook -i ansible/inventory.ini ansible/playbooks/test-docker-swarm.yml -e expected_nodes=3
ansible-playbook -i ansible/inventory.ini ansible/playbooks/setup-nfs.yml
ansible-playbook -i ansible/inventory.ini ansible/playbooks/inspect-nfs.yml
ansible-playbook -i ansible/inventory.ini ansible/playbooks/test-nfs.yml -e expected_nodes=3
```

## Directory Layout

- [`setup-docker-swarm-ansible.sh`](setup-docker-swarm-ansible.sh), [`test-docker-swarm-ansible.sh`](test-docker-swarm-ansible.sh), [`setup-nfs-ansible.sh`](setup-nfs-ansible.sh), [`inspect-nfs-ansible.sh`](inspect-nfs-ansible.sh), [`test-nfs-ansible.sh`](test-nfs-ansible.sh) — Inventory-driven CLI wrappers.
- [`inventory.example.ini`](inventory.example.ini) — Template inventory to copy to gitignored `ansible/inventory.ini`.
- [`requirements.yml`](requirements.yml) — Required Ansible Galaxy collections.
- `playbooks/` — Entrypoint playbooks (`setup-docker-swarm.yml`, `test-docker-swarm.yml`, `setup-nfs.yml`, `inspect-nfs.yml`, `test-nfs.yml`) and shared defaults (`playbooks/group_vars/all.yml`).
- `roles/` — Single-responsibility roles (`docker_install`, `docker_swarm_init`, `docker_swarm_join`, `docker_swarm_verify`, `docker_swarm_test`, `nfs_server`, `nfs_client`, `nfs_inspect_server`, `nfs_inspect_client`, `nfs_test`).

## Linting Playbooks

```bash
ansible-playbook -i ansible/inventory.example.ini --syntax-check ansible/playbooks/*.yml
ansible-lint ansible/playbooks/*.yml ansible/roles/
```
