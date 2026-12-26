#!/bin/sh
#
# In-container probe script mounted via Docker Swarm config during ./test-nfs.sh.
# Writes a per-node marker file into the mounted NFS share and verifies that
# marker files from all participating Swarm nodes are readable.
#
# Required environment variables:
#   NFS_MOUNT_PATH  - Mount path inside the container (e.g. /mnt/nfs-test)
#   RUN_ID          - Unique run directory name (e.g. nfs-test-20261226-1234)
#   EXPECTED_TASKS  - Number of Swarm nodes expected to write marker files
#   TIMEOUT_SECONDS - Max seconds to wait for all node markers to appear

set -eu

run_dir="${NFS_MOUNT_PATH}/${RUN_ID}"
node_name="$(hostname)"
marker_file="${run_dir}/node-${node_name}.txt"
tmp_file="${run_dir}/.tmp-${node_name}-$$"

mkdir -p "$run_dir"
printf '%s\n' "$node_name" > "$tmp_file"
mv "$tmp_file" "$marker_file"

elapsed=0
while [ "$elapsed" -le "$TIMEOUT_SECONDS" ]; do
  visible_count=0
  for file in "${run_dir}"/node-*.txt; do
    if [ -r "$file" ] && [ -s "$file" ]; then
      visible_count=$((visible_count + 1))
    fi
  done

  if [ "$visible_count" -ge "$EXPECTED_TASKS" ]; then
    printf 'OK: node %s verified %d/%d NFS markers in %s\n' \
      "$node_name" "$visible_count" "$EXPECTED_TASKS" "$run_dir"
    exit 0
  fi

  sleep 2
  elapsed=$((elapsed + 2))
done

printf 'ERROR: node %s saw only %d/%d NFS markers in %s after %ds\n' \
  "$node_name" "${visible_count:-0}" "$EXPECTED_TASKS" "$run_dir" "$TIMEOUT_SECONDS" >&2
exit 1
