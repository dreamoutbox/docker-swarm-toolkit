# shellcheck shell=bash
#
# Builds a CSV-quoted Docker --mount specification for an anonymous local
# NFSv4.1 volume (works with both `docker run --mount` and `docker service create --mount`).
# Requires scripts/shared/constants.sh to be sourced first.
#
# Example usage:
#   source "scripts/shared/constants.sh"
#   source "scripts/shared/build_nfs_mount_spec.sh"
#   mount_spec="$(build_nfs_mount_spec "<nfs-server-private-ip>" "/srv/nfs/docker-data" "/mnt/nfs-test")"

# Output a Docker --mount spec string with CSV-quoted NFS mount options.
# Params:
#   $1 - nfs_server_private_ip: Private IP of the NFS server.
#   $2 - export_path: Exported directory path on the NFS server.
#   $3 - target_path: Mount target directory inside the container.
build_nfs_mount_spec() {
  local nfs_server_private_ip="$1"
  local export_path="$2"
  local target_path="$3"

  # Double quotes around volume-opt=o=... keep embedded commas in one CSV field
  # for Docker's --mount parser; volume-nocopy=true prevents root_squash lchown errors.
  printf 'type=volume,target=%s,volume-nocopy=true,volume-driver=local,volume-opt=type=nfs,"volume-opt=o=addr=%s,%s",volume-opt=device=:%s\n' \
    "$target_path" \
    "$nfs_server_private_ip" \
    "$NFS_MOUNT_OPTIONS" \
    "$export_path"
}
