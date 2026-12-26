# Nginx NFS Directory Browser Example

Deploys a global `nginx:alpine` Docker Swarm stack that mounts the shared NFSv4.1 export and serves its directory listing (`autoindex on`) over HTTP so you can browse NFS files from any node's public IP.

## Prerequisites

- Docker Swarm cluster initialized (`../../setup-docker-swarm.sh`).
- NFSv4.1 server and clients configured (`../../setup-nfs.sh`).
- Firewall port `8080/tcp` (or your custom `--port`) open on Swarm nodes.

## Files

- [`docker-compose.yml`](docker-compose.yml) — Swarm stack definition (`mode: global`, NFSv4.1 volume with `nocopy: true`, Nginx config).
  - Note: `volume.nocopy: true` is required whenever mounting a `root_squash` NFS volume onto a non-empty image directory (like `/usr/share/nginx/html`), otherwise Docker attempts to `lchown` the NFS mount to `root:root` during copy-up and fails with `operation not permitted`.
- [`nginx.conf`](nginx.conf) — Nginx site config enabling directory listing (`autoindex on`) with caching disabled.
- [`deploy.sh`](deploy.sh) — Uploads the stack files to the manager and deploys the stack.
- [`inspect-stack.sh`](inspect-stack.sh) — Shows stack services and task placement across nodes.
- [`add-file.sh`](add-file.sh) — Writes a text or local file into the shared NFS export via Docker's NFSv4.1 volume driver.
- [`inspect-files.sh`](inspect-files.sh) — Lists `/usr/share/nginx/html` inside the running Nginx container on each node (optionally asserting a specific file exists everywhere).
- [`remove.sh`](remove.sh) — Removes the Swarm stack and temporary remote staging directory.

## Walkthrough

### 1. Deploy the Stack

```bash
./examples/nginx-nfs-browser/deploy.sh \
  --host=<manager-public-ip> \
  --nfs_server_private_ip=<nfs-server-private-ip> \
  --ssh_private_key=.ssh/id_ed25519
```

Optional flags: `--export_path=/srv/nfs/docker-data`, `--port=8080`, `--stack_name=nfs-browser`, `--ssh_user=root`.

### 2. Inspect Stack Services

```bash
./examples/nginx-nfs-browser/inspect-stack.sh \
  --host=<manager-public-ip> \
  --ssh_private_key=.ssh/id_ed25519
```

### 3. Add a File to NFS

Write inline text:

```bash
./examples/nginx-nfs-browser/add-file.sh \
  --host=<manager-public-ip> \
  --nfs_server_private_ip=<nfs-server-private-ip> \
  --ssh_private_key=.ssh/id_ed25519 \
  --filename=hello.txt \
  --content="Hello from Docker Swarm NFS"
```

Or upload a local file:

```bash
./examples/nginx-nfs-browser/add-file.sh \
  --host=<manager-public-ip> \
  --nfs_server_private_ip=<nfs-server-private-ip> \
  --ssh_private_key=.ssh/id_ed25519 \
  --filename=sample.txt \
  --local_file=./README.md
```

### 4. Inspect Files on Each Node

```bash
./examples/nginx-nfs-browser/inspect-files.sh \
  --ssh_private_key=.ssh/id_ed25519 \
  --node_1_public_ip=<node-1-public-ip> \
  --node_2_public_ip=<node-2-public-ip> \
  --node_3_public_ip=<node-3-public-ip> \
  --expected_file=hello.txt
```

### 5. View in Web Browser

Open `http://<any-node-public-ip>:8080/` in your browser to see the NFS directory listing and click `hello.txt` to read its contents.

### 6. Remove the Stack

```bash
./examples/nginx-nfs-browser/remove.sh \
  --host=<manager-public-ip> \
  --ssh_private_key=.ssh/id_ed25519
```
