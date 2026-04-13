#!/bin/bash
# Quick setup script for mock HPC cluster

set -e

CLUSTER_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$CLUSTER_DIR/compose"

echo "================================"
echo "Mock HPC Cluster Setup"
echo "================================"
echo ""

# Check prerequisites
echo "Checking prerequisites..."
docker --version > /dev/null || { echo "✗ Docker not found"; exit 1; }
docker compose version > /dev/null || { echo "✗ Docker Compose not found"; exit 1; }
nvidia-smi > /dev/null || { echo "⚠ NVIDIA GPU not found (CPU mode only)"; }
echo "✓ Prerequisites OK"
echo ""

# Build image
echo "Building Docker image..."
docker compose build --no-cache

echo ""
echo "✓ Build complete!"
echo ""

# Start cluster
echo "Starting 3-node cluster..."
docker compose up -d

echo ""
echo "Waiting for nodes to start..."
sleep 5

echo ""
echo "✓ Cluster started!"
echo ""
echo "Next steps:"
echo "1. Verify cluster: cd $CLUSTER_DIR && docker compose ps"
echo "2. Run inference: docker exec hpc-node1 python3 /scripts/inference.py"
echo "3. Check output: ls $CLUSTER_DIR/data/output/"
echo "4. Monitor cluster: bash $CLUSTER_DIR/scripts/monitor.sh"
echo ""
echo "Read README.md for more examples and customization options."
