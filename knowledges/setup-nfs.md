# NFS Setup — 3-Node DigitalOcean Droplet Cluster (Docker Compose)

## Context
- 3 DO droplets, same VPC/region, used as Docker Compose/Swarm nodes
- Goal (as originally scoped): secure shared storage for container volumes
- Later superseded: true multi-node redundancy became a requirement → NFS replaced by Ceph (see ceph export). This doc is the NFS baseline, valid for non-redundant/simpler setups.

## Decisions
- 1 node = NFS server, other 2 = clients (NFS is inherently single-server — SPOF by design, unfixable within NFS itself)
- Transport: DigitalOcean VPC private networking, no WireGuard overlay — DO VPC is SDN-isolated per-tenant, same-datacenter only, accepted as sufficient trust boundary
- NFSv4.1 only (disable v3) — avoids mountd/rpc.lockd sprawl
- `root_squash` enforced — container root must not map to host root
- `hard` mount (not `soft`) — correctness over availability; blocks on server outage rather than risking silent corruption
- Firewall scoped to VPC interface only, ideally tightened to specific client private IPs rather than whole CIDR
- Rejected CIFS/SMB as alternative — solves Windows interop, irrelevant for all-Linux fleet; adds username/password secret management NFS doesn't need

## Current state

Server node — install & config:
```bash
apt install -y nfs-kernel-server
mkdir -p /srv/nfs/docker-data
chown nobody:nogroup /srv/nfs/docker-data
```

`/etc/nfs.conf`:
```ini
[nfsd]
vers3=n
vers4=y
vers4.1=y
```

`/etc/exports` (scope to actual VPC CIDR, verify via DO, not guessed):
```
/srv/nfs/docker-data 10.116.0.0/20(rw,sync,no_subtree_check,root_squash,sec=sys)
```

```bash
exportfs -arv
systemctl enable --now nfs-kernel-server
systemctl restart nfs-kernel-server
```

Firewall (verify private NIC name, typically `eth1` on DO):
```bash
ufw default deny incoming
ufw allow in on eth1 to any port 2049,111 proto tcp
ufw allow in on eth1 to any port 2049,111 proto udp
ufw allow OpenSSH
ufw enable
```
Prefer DigitalOcean Cloud Firewalls (control-plane level) scoped to VPC/specific client IPs as defense in depth alongside/instead of host ufw.

Client nodes — Docker Compose:
```yaml
volumes:
  nfs-data:
    driver: local
    driver_opts:
      type: nfs
      o: addr=<server-vpc-private-ip>,rw,nfsvers=4.1,hard,sec=sys,noatime
      device: ":/srv/nfs/docker-data"
```

## Rejected
- CIFS/SMB — Windows-interop protocol, no benefit for Linux-only fleet, adds credential secret
- GlusterFS — unmaintained upstream
- `no_root_squash` — security risk, container root would map to host root
- `soft` mount — risks silent data corruption on timeout

## Open
- Confirmed behavior: file written on one client is visible on others only if they mount the same export at a path actually used by their containers; client-side attribute caching (`acregmin`/`acregmax`) can delay visibility by seconds
- Concurrent multi-node writes to the *same file* are not safely serialized by default — needs app-level handling (write-partitioning by node/key, atomic rename, `flock()`, or external distributed lock) if that pattern is needed
- Node that is NFS server dying = all clients' mounts hang (due to `hard`) until it returns — accepted tradeoff only if redundancy isn't required; otherwise must move to Ceph/MinIO
- Co-locating NFS server on an existing Swarm node is fine (no 4th node needed) — pin heavy I/O workloads away from that node via Swarm placement constraints if contention appears

## Terms
- `docker-data` = NFS export name/share path (`/srv/nfs/docker-data`)
- VPC private IP = DigitalOcean internal network IP, not public droplet IP
- `sec=sys` = AUTH_SYS, host/network-trust-based auth (not cryptographic)
