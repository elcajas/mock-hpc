#!/bin/bash
# Monitor mock HPC cluster status

CLUSTER_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

echo "Mock HPC Cluster Status"
echo "======================"
echo ""

# Check if containers are running
echo "Container Status:"
docker ps --filter "name=hpc-node" --format "table {{.Names}}\t{{.Status}}"

echo ""
echo "Shared Data Directory:"
du -sh "$CLUSTER_DIR/data"/*

echo ""
echo "Recent Job Output:"
if [ -d "$CLUSTER_DIR/data/output" ]; then
    ls -lht "$CLUSTER_DIR/data/output" | head -10
else
    echo "No output directory yet"
fi

echo ""
echo "GPU Usage:"
echo "Run 'nvidia-smi' to see detailed GPU status"
docker exec hpc-node1 nvidia-smi --query-gpu=index,name,memory.used,memory.total --format=csv,noheader 2>/dev/null || echo "GPU not accessible from containers yet"
