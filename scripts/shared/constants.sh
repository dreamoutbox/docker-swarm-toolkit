# shellcheck shell=bash
# shellcheck disable=SC2034
#
# Shared readonly constants for Docker Swarm toolkit scripts.
# Source this file from other scripts to avoid magic strings and numbers.
#
# Example usage:
#   source "scripts/shared/constants.sh"
#   echo "$ROLE_MANAGER"

if [[ -n "${SWARM_TOOLKIT_CONSTANTS_LOADED:-}" ]]; then
  return 0
fi
readonly SWARM_TOOLKIT_CONSTANTS_LOADED=1

readonly ROLE_MANAGER="manager"
readonly ROLE_WORKER="worker"

# First 3 nodes default to manager to form an odd-sized Raft consensus quorum.
readonly DEFAULT_MANAGER_COUNT=3

readonly DEFAULT_SSH_USER="root"
readonly SSH_CONNECT_TIMEOUT=10

readonly SWARM_PORT=2377
readonly SWARM_STATE_ACTIVE="active"

readonly DOCKER_INSTALL_URL="https://get.docker.com"

readonly NODE_STATUS_READY="Ready"
readonly NODE_AVAILABILITY_ACTIVE="Active"
readonly MANAGER_STATUS_LEADER="Leader"
readonly MANAGER_STATUS_UNREACHABLE="Unreachable"
readonly TASK_STATE_RUNNING="Running"

readonly DEFAULT_SMOKE_IMAGE="nginx:alpine"
readonly DEFAULT_SMOKE_TIMEOUT=60
readonly DEFAULT_EXPECTED_NODES=1
readonly SMOKE_SERVICE_PORT=80
readonly SMOKE_HTTP_TIMEOUT=5
readonly SMOKE_POLL_INTERVAL=2
readonly SMOKE_CLEANUP_RETRIES=10
readonly SMOKE_CLEANUP_RETRY_DELAY=2

readonly DEFAULT_NFS_SERVER_NODE=1
readonly DEFAULT_NFS_EXPORT_PATH="/srv/nfs/docker-data"
readonly NFS_PORT=2049
readonly NFS_EXPORTS_DIR="/etc/exports.d"
readonly NFS_EXPORTS_FILE="/etc/exports.d/docker-swarm.exports"
readonly NFS_EXPORT_OPTIONS="rw,sync,no_subtree_check,root_squash,sec=sys"
readonly NFS_MOUNT_OPTIONS="rw,nfsvers=4.1,hard,sec=sys,noatime"
readonly NFS_EXPORT_OWNER="nobody:nogroup"
readonly NFS_SERVER_SERVICE="nfs-kernel-server"
readonly NFS_SERVER_PACKAGE="nfs-kernel-server"
readonly NFS_CLIENT_PACKAGE="nfs-common"
readonly NFS_TEST_IMAGE="alpine:3"
readonly NFS_TEST_MOUNT_PATH="/mnt/nfs-test"
readonly TASK_STATE_COMPLETE="Complete"
readonly TASK_STATE_FAILED="Failed"

readonly UV_INSTALL_URL="https://astral.sh/uv/install.sh"
readonly ANSIBLE_CORE_PACKAGE="ansible-core"
readonly ANSIBLE_LINT_PACKAGE="ansible-lint"
readonly ANSIBLE_REQUIREMENTS_FILE="ansible/requirements.yml"
readonly DEFAULT_ANSIBLE_INVENTORY="ansible/inventory.ini"
readonly ANSIBLE_REQUIRED_COLLECTIONS=(
  "community.docker"
  "ansible.posix"
  "community.general"
)
