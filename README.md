# Mock HPC Cluster

A Docker-based mock of the **ABCI 3.0** HPC cluster for local development and testing of PBS job scripts before running on real ABCI hardware.

## Quick Start

```bash
cd /data2/kenji/projects/mock-hpc/compose

# Build (only needed after Dockerfile changes)
docker compose build

# Start
ANTHROPIC_API_KEY=your-key docker compose up -d

# Verify all 3 compute nodes are free
docker exec hpc-interactive pbsnodes -a
```

## Cluster

| Container | Hostname | Role | Queue |
|-----------|----------|------|-------|
| `hpc-interactive` | interactive | Login node / PBS server | — |
| `hpc-compute-hf` | compute-hf | Compute node | rt_HF |
| `hpc-compute-hg` | compute-hg | Compute node | rt_HG |
| `hpc-compute-hc` | compute-hc | Compute node | rt_HC |

## Shared Paths (inside containers)

| Path | Source | Access |
|------|--------|--------|
| `/home` | `mock-hpc/home/` | read-write, shared |
| `/groups` | `mock-hpc/groups/` | read-write, shared |
| `/datasets` | `/data2/datasets/` | **read-only**, shared |
| `/local1` | Docker named volume | read-write, per-node |

## Submit a Job

```bash
# Copy project to shared volume (on host)
cp -r /data2/kenji/projects/myproject mock-hpc/groups/input/myproject

# Enter the login node
docker exec -it hpc-interactive su - hpcuser

# Submit
qsub /groups/input/myproject/job.pbs

# Monitor
qstat -a
```

## Run Claude Code Inside the Cluster

Claude Code is pre-installed. It auto-loads `/home/hpcuser/CLAUDE.md` with cluster instructions.

```bash
docker exec -it hpc-interactive su - hpcuser
claude --dangerously-skip-permissions
```

## Stop

```bash
docker compose down
```

---

For full documentation see `CLAUDE.md`.
