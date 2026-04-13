#!/bin/bash
# Submit a job to the mock HPC cluster

set -e

CLUSTER_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
JOB_FILE="${1:-${CLUSTER_DIR}/jobs/gpu-inference.pbs}"
NODE="${2:-node1}"

if [ ! -f "$JOB_FILE" ]; then
    echo "Error: Job file not found: $JOB_FILE"
    exit 1
fi

echo "Submitting job: $JOB_FILE"
echo "Target node: $NODE"
echo ""

# Copy job to container and submit
docker exec "$NODE" bash -c "qsub $JOB_FILE" 2>/dev/null || {
    echo "Note: PBS may not be fully configured. Using direct execution instead."
    echo "Running job directly in container..."
    docker exec "$NODE" bash "$JOB_FILE"
}
