# Ceph/CephFS Setup — 3-Node DigitalOcean Droplet Cluster

## Context
- 3 DO droplets, same VPC/region, Docker Swarm already running on them
- Goal: shared storage, no SPOF — any node can die, others keep reading/writing
- Chosen over NFS because single-NFS-server is an unfixable SPOF; Ceph removes it

## Decisions
- Hyperconverged 3-node Ceph (mon+mgr+osd on each node) — min viable quorum size, no 4th node needed
- CephFS (POSIX) over RADOS block/S3 — matches existing file-based container I/O unchanged
- Each node needs a dedicated raw block device for OSD — not root disk
- Use `cephadm` for orchestration (not manual daemon install)
- Use VPC private IPs for all inter-node Ceph traffic (same trust model as prior NFS setup — DO VPC is SDN-isolated, no WireGuard needed)

## Current state

Prep (all 3 nodes):
```bash
apt update && apt install -y python3 lvm2 chrony
timedatectl set-ntp true
```
Attach a DO Block Storage volume (unformatted) to each droplet for OSD use.

Bootstrap (node1):
```bash
curl --silent --remote-name https://raw.githubusercontent.com/ceph/ceph/reef/src/cephadm/cephadm
chmod +x cephadm
./cephadm add-repo --release reef
./cephadm install
cephadm bootstrap --mon-ip <node1-vpc-private-ip>
```

Add nodes:
```bash
ssh-copy-id -f -i /etc/ceph/ceph.pub root@<node2-vpc-ip>
ssh-copy-id -f -i /etc/ceph/ceph.pub root@<node3-vpc-ip>
ceph orch host add node2 <node2-vpc-ip>
ceph orch host add node3 <node3-vpc-ip>
```

OSDs:
```bash
ceph orch device ls
ceph orch apply osd --all-available-devices
```

CephFS:
```bash
ceph fs volume create docker-data-fs
ceph orch apply mds docker-data-fs --placement="3"
ceph -s          # expect HEALTH_OK
ceph fs status
```

Client mount (each node, via kernel client — no native `driver: local` support for ceph in Compose):
```bash
apt install -y ceph-common
ceph auth get-or-create client.docker-user mon 'allow r' mds 'allow rw' osd 'allow rw pool=cephfs_data' \
  -o /etc/ceph/ceph.client.docker-user.keyring
mkdir -p /mnt/cephfs
mount -t ceph <node1-ip>,<node2-ip>,<node3-ip>:/ /mnt/cephfs \
  -o name=docker-user,secretfile=/etc/ceph/ceph.client.docker-user.keyring
```

Docker Compose (bind mount the host CephFS mount — no direct volume driver):
```yaml
volumes:
  - /mnt/cephfs/myapp-data:/data
```

Swarm placement note: don't force Ceph daemons onto I/O-contended nodes; if co-locating with swarm workload scheduling, consider `node.labels` constraints to keep heavy workloads off nodes under Ceph OSD load.

## Rejected
- NFS single server — unfixable SPOF, acceptable only until redundancy became a hard requirement
- NFS + WireGuard tunnel — unneeded, DO VPC already provides SDN isolation
- NFS + DRBD/Pacemaker failover — active-passive only, still has failover gap, not true redundancy
- CIFS/SMB — solves Windows interop, irrelevant (all-Linux fleet)
- GlusterFS — unmaintained upstream, avoid for new projects
- MinIO distributed (alternative considered) — simpler ops than Ceph but requires S3 API rewrite instead of POSIX file I/O; not chosen because current containers use file-based I/O

## Open
- Confirm actual block device names/sizes for OSDs on each droplet
- Decide whether to pin Ceph mon/mds roles away from Swarm-scheduled workload nodes, or accept contention on 3-node hyperconverged setup
- No encryption in transit configured (relying on DO VPC isolation, consistent with earlier NFS decision)

## Terms
- `docker-data-fs` = CephFS volume name
- `client.docker-user` = Ceph client auth identity used for mounting
- VPC private IPs = inter-node Ceph comms, not public droplet IPs