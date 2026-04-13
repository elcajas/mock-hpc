# Mock HPC Cluster - Claude Code Guide

## Project Overview

This is a Docker-based mock HPC cluster that mimics the **ABCI 3.0** cluster (https://docs.abci.ai/v3/en/) for local development. The primary goal is to develop and test PBS job scripts and data pipelines locally so they transfer to the real ABCI cluster with zero or minimal changes.

**Goal:** Test data flow (file I/O, environment variables, paths, PBS directives) using ABCI-compatible interfaces before running on real ABCI hardware.

**Key Technologies:**
- Docker & Docker Compose for containerization
- OpenPBS for job scheduling (matching ABCI's PBS setup)
- CUDA 12.4 runtime libraries (installed in image; no GPU passthrough — CPU-only execution)
- PyTorch 2.6.0+cu124 (installed; falls back to CPU since no GPU passthrough)
- Node.js 22 + Claude Code CLI (installed in image; run `claude` from inside the container)

---

## Glossary of PBS Terms

| Term | What it is |
|------|-----------|
| **pbs_server** | The central PBS daemon. Receives job submissions, tracks job state, and coordinates the cluster. Runs only on the head node (`interactive`). |
| **pbs_sched** | The PBS scheduler. Decides which queued jobs run next and on which node, based on resources and policy. Runs only on the head node. |
| **pbs_comm** | The PBS communication daemon. Routes messages between `pbs_server`, `pbs_sched`, and `pbs_mom` across the network. Required on the head node. |
| **pbs_mom** | The PBS Machine Oriented Miniserver. Runs on each **compute** node. Executes job scripts, monitors resource usage, and reports back to `pbs_server`. "mom" = the node-local job agent. |
| **datastore** | A private PostgreSQL database cluster at `/var/spool/pbs/datastore/`. Used internally by `pbs_server` to persist job queue state across restarts. Not user-facing. |
| **pbs_db_utility** | A PBS tool to manage the datastore. `pbs_db_utility install_db` runs `initdb` to create the PostgreSQL cluster before first use. |
| **qsub** | Command to submit a job script to the PBS queue. |
| **qstat** | Command to check job status. |
| **pbsnodes** | Command to inspect compute node status and available resources. |
| **qmgr** | Admin command to configure PBS: create queues, set resource limits, assign nodes to queues. |
| **resource_type** | A custom PBS resource label (`rt_HF`, `rt_HG`, `rt_HC`) used to tag nodes and route jobs to the correct hardware class. |
| **vnode** | A virtual node — PBS's logical representation of a compute node or partition of one. |
| **walltime** | Maximum allowed wall-clock duration for a job. Job is killed when it expires. |
| **select** | PBS resource directive: `#PBS -l select=1` requests 1 chunk (node). |
| **chunk** | A unit of resources allocated to a job — typically one node or one GPU slot. |

---

## Host Machine Specs (where this mock runs)

| Property | Value |
|----------|-------|
| OS | Ubuntu 24.04.4 LTS |
| CPU | Intel Xeon w5-2455X — 12 cores / 24 threads, up to 4.6 GHz |
| RAM | 125 GB |
| GPU | NVIDIA RTX 6000 Ada Generation — 49 GB VRAM |
| GPU driver | 580.126.09 |
| Local NVMe | 2× ~1.9 TB NVMe SSD |
| HDD | 7.3 TB + 18.2 TB spinning disk |
| Network | 1 GbE (enp3s0, active) |
| Docker | 29.4.0 |
| Docker Compose | v5.1.1 |

**Container resource allocation:**
- Each container shares all 24 host CPU threads (no pinning)
- Each container sees ~7.6 GB RAM (system total minus host OS usage, divided among containers)
- No GPU passthrough — GPU is available on the host but not exposed to containers
- `/local1` in containers maps to a Docker named volume on the NVMe disks

---

## ABCI 3.0 Reference

| Property | ABCI 3.0 | This Mock |
|----------|----------|-----------|
| Scheduler | PBS (OpenPBS) | PBS (OpenPBS 23.06.06) |
| Compute nodes | 766 nodes | 3 containers |
| GPU per node | 8× H200 SXM (141 GB each) | none (CUDA libs only) |
| CPU per node | 2× Intel Xeon Platinum 8558 (96 cores total) | 24 (host cores, shared) |
| RAM per node | 2048 GB DDR5 | ~7.6 GB (host 125 GB shared) |
| Local NVMe | 2× 7.68 TB per node | Docker volume (not NVMe) |
| Network | InfiniBand NDR 200 Gbps | Docker bridge |
| Resource types | rt_HF, rt_HG, rt_HC | Same queue names |
| Filesystem | Lustre at /home, /groups, /local | Docker volumes at same paths |
| CUDA | 11.8–13.0 supported (latest: 12.6) | 12.4 (libraries only, no GPU passthrough) |
| Modules | `module load` (Lmod) | stub (no-op) |

**ABCI resource types:**

| Type | Mode | GPUs | CPU cores | RAM | Max nodes | Max walltime |
|------|------|------|-----------|-----|-----------|-------------|
| `rt_HF` | Node-exclusive | 8× H200 SXM | 192 | 1920 GB | 128 | 12h (on-demand) / 168h (spot) |
| `rt_HG` | Node-sharing, GPU | 1× H200 SXM | 16 | 160 GB | 1 | 12h (on-demand) / 168h (spot) |
| `rt_HC` | Node-sharing, CPU only | — | 32 | 320 GB | 1 | 12h (on-demand) / 168h (spot) |

**Service modes on real ABCI:**
- **On-demand**: reserved capacity, max 12h walltime
- **Spot**: lower priority, preemptable, max 168h walltime — same `#PBS -q rt_HG` syntax

**`#PBS -P grpname`**: on real ABCI this must be your actual ABCI group name (e.g. `gaa12345`). In this mock any string works (e.g. `default`).

**GPU status in this mock:**
- PBS reports `ngpus=1` on compute-hf and compute-hg for queue routing purposes
- CUDA 12.4 runtime libraries are installed in the image; PyTorch is built with cu124
- **`nvidia-smi` is not available** — no GPU passthrough in docker-compose
- `torch.cuda.is_available()` returns `False`; all computation runs on CPU
- Use this mock for PBS job structure, paths, and file I/O — not GPU execution

**CUDA module note:** ABCI examples use `module load cuda/12.6/12.6.1`. This mock stubs `module load` so any version string works; actual CUDA 12.4 libs are pre-installed.

---

## Project Structure

```
mock-hpc/
├── docker/
│   ├── Dockerfile              # HPC node image (CUDA 12.4, PBS, PyTorch 2.6, hpcuser)
│   ├── entrypoint.sh           # Node startup script (head vs compute logic)
│   ├── Dockerfile.pbs-test     # Minimal image for debugging PBS initialization
│   └── pbs-test-entrypoint.sh  # Step-by-step PBS init test script
├── compose/
│   └── docker-compose.yml      # 4-node cluster definition
├── home/                       # Shared Docker volume → /home (user home dirs)
├── groups/                     # Shared Docker volume → /groups
│   ├── input/                  # Input datasets
│   └── output/                 # Job outputs and results
├── jobs/                       # PBS job scripts (ABCI-compatible syntax)
│   ├── gpu-inference.pbs       # Example GPU job using rt_HG
│   └── inference.py            # Python inference script called by gpu-inference.pbs
├── scripts/                    # Utility scripts (NOT mounted in containers)
│   ├── inference.py            # Standalone inference example
│   ├── setup.sh                # Quick setup script
│   ├── submit-job.sh           # Job submission helper
│   └── monitor.sh              # Cluster monitoring
├── data/                       # Local data directory (NOT mounted in containers)
├── logs/                       # PBS and job logs
├── README.md
└── CLAUDE.md                   # This file
```

**Volume mounts (what containers can actually access):**
- `/home` ← `mock-hpc/home/` — shared across all nodes
- `/groups` ← `mock-hpc/groups/` — shared across all nodes (main data exchange)
- `/datasets` ← `/data2/datasets` — shared across all nodes, **read-only** (source datasets, never modified)
- `/local1` ← Docker named volume per node — NOT shared between nodes
- `jobs/`, `scripts/`, `data/`, `logs/` are **host-only** — not accessible inside containers

**To run a job script inside the cluster, either:**
- Copy it to `groups/` first: `cp jobs/gpu-inference.pbs groups/input/` → then `qsub /groups/input/gpu-inference.pbs`
- Or submit via stdin: `qsub < /path/to/script.pbs` from inside the container

---

## Node Layout

| Container | Hostname | Role | Resource Type | GPU | ncpus (reported) |
|-----------|----------|------|---------------|-----|-----------------|
| `hpc-interactive` | interactive | Head node / login / PBS server | — | no | — |
| `hpc-compute-hf` | compute-hf | Compute node | rt_HF | CUDA libs only, no passthrough | 24 |
| `hpc-compute-hg` | compute-hg | Compute node | rt_HG | CUDA libs only, no passthrough | 24 |
| `hpc-compute-hc` | compute-hc | Compute node | rt_HC | no | 24 |

Note: all nodes report 24 CPUs (the host's physical count). Real ABCI has 192/16/32 per resource type.

---

## Architecture: What Runs Where

```
┌─────────────────────────────────────────────────────┐
│  hpc-interactive (head node)                        │
│                                                     │
│  pbs_server ──→ PostgreSQL datastore                │
│      ↑              (/var/spool/pbs/datastore/)     │
│  pbs_sched   (picks which job runs next)            │
│  pbs_comm    (routes messages to compute nodes)     │
└────────────────────────┬────────────────────────────┘
                         │ TCP (Docker bridge network)
          ┌──────────────┼──────────────┐
          ↓              ↓              ↓
   compute-hf      compute-hg      compute-hc
   (pbs_mom)       (pbs_mom)       (pbs_mom)
   queue=rt_HF     queue=rt_HG     queue=rt_HC
```

**Job lifecycle:**
1. User runs `qsub job.pbs` on `interactive`
2. `pbs_server` stores the job in the PostgreSQL datastore
3. `pbs_sched` picks the job and selects a matching node (by `queue` attribute)
4. `pbs_server` sends the job script to `pbs_mom` on the compute node via `pbs_comm`
5. `pbs_mom` executes the script, captures stdout/stderr to `/var/spool/pbs/spool/`
6. When done, `pbs_mom` copies output files back to the destination (via SCP) and reports job exit status to `pbs_server`

**Shared filesystem:**
- `/home` and `/groups` are Docker volumes mounted on all containers
- Jobs write results to `/groups/output/` — visible from the host at `mock-hpc/groups/output/`
- `/local1` is a per-node Docker volume (simulates NVMe scratch, not shared)

---

## Workflow: How to Use the Cluster

### 1. Start the cluster

```bash
cd /data2/kenji/projects/mock-hpc/compose
docker compose build   # only needed after Dockerfile changes
docker compose up -d
```

### 2. Verify all nodes are up

```bash
# All 4 containers running
docker compose ps

# All 3 compute nodes registered and free
docker exec hpc-interactive pbsnodes -a
```

### 3. Enter the login node (like SSH into ABCI)

```bash
docker exec -it hpc-interactive bash
# Now you're on the interactive node — same as ABCI login
```

Once inside, PBS commands work directly without any `docker` prefix — just like on the real ABCI:

```bash
# Inside hpc-interactive — these work as-is:
qsub /jobs/gpu-inference.pbs
qstat -a
pbsnodes -a
qmgr -c "list server"
```

### 4. Submit a job

Jobs must be submitted as `hpcuser` (PBS blocks root submissions):

```bash
# From inside hpc-interactive (after docker exec -it hpc-interactive bash):
su hpcuser -c "qsub /jobs/gpu-inference.pbs"

# Or directly from the host without entering the container:
docker exec hpc-interactive su hpcuser -c "/opt/pbs/bin/qsub /jobs/gpu-inference.pbs"
```

### 5. Monitor

```bash
# From inside hpc-interactive (most natural — mirrors real ABCI usage):
qstat -a
pbsnodes -a

# From the host:
docker exec hpc-interactive qstat -a
docker exec hpc-interactive pbsnodes -a
docker compose logs compute-hg              # Compute node container logs
ls groups/output/                           # Check output files
```

### 6. Run Claude Code inside the cluster

Claude Code is pre-installed in the image. To use it as an agent inside the cluster:

```bash
# On the host — copy the project you want Claude to work on
cp -r /data2/kenji/projects/myproject mock-hpc/groups/input/myproject

# Enter the interactive node as hpcuser (Claude's CLAUDE.md in home dir is auto-loaded)
docker exec -it hpc-interactive su - hpcuser

# Run Claude — it can read /groups/, /datasets/, submit PBS jobs, check results
ANTHROPIC_API_KEY=your-key claude --dangerously-skip-permissions
```

Claude inside the container has access to:
- `/groups/` — read-write (working copy of projects, job outputs)
- `/datasets/` — read-only (source datasets)
- All PBS commands (`qsub`, `qstat`, `pbsnodes`) — runs jobs on the cluster directly

**Note:** `ANTHROPIC_API_KEY` is passed via `docker-compose.yml` environment if set on the host:
```bash
ANTHROPIC_API_KEY=your-key docker compose up -d
# then inside container, $ANTHROPIC_API_KEY is already set
```

**Note:** If you close the terminal, Claude stops. Use `tmux` inside the container for persistent sessions.

### 7. Stop the cluster

```bash
docker compose down
rm -rf groups/output/*   # clean job outputs if needed
```

---

## ABCI-Compatible PBS Job Script

```bash
#!/bin/sh
#PBS -N my-job
#PBS -q rt_HG               # Queue = resource type = target node class
#PBS -l select=1             # Request 1 chunk (1 node)
#PBS -l walltime=01:00:00    # Max wall time
#PBS -P default              # Project (mandatory on ABCI, ignored here)
#PBS -o /groups/output/job.out
#PBS -e /groups/output/job.err

source /etc/profile.d/modules.sh
module load cuda/12.4        # No-op in mock; real package is pre-installed

cd $PBS_O_WORKDIR            # Directory where qsub was run
python3 /groups/input/train.py
```

**Key PBS environment variables inside a running job:**

| Variable | Value |
|----------|-------|
| `$PBS_JOBID` | Job ID, e.g. `1.interactive` |
| `$PBS_O_WORKDIR` | Directory from which qsub was called |
| `$PBS_NODEFILE` | File listing assigned compute nodes |
| `$PBS_LOCALDIR` | Node-local scratch (`/local1`) |

---

## Key Files & Their Roles

| File | Purpose |
|------|---------|
| `docker/Dockerfile` | Image: CUDA 12.4, OpenPBS 23.06.06, PyTorch 2.6, Node.js 22, Claude Code, `hpcuser`, SSH keys |
| `docker/entrypoint.sh` | Startup: head node runs PBS server stack; compute nodes run pbs_mom |
| `docker/Dockerfile.pbs-test` | Debug image: minimal Ubuntu + PBS, no CUDA, for testing PBS init |
| `docker/pbs-test-entrypoint.sh` | Step-by-step PBS init verification script |
| `compose/docker-compose.yml` | 4-node topology, shared volumes, bridge network |
| `jobs/gpu-inference.pbs` | ABCI-compatible job template — calls `/scripts/inference.py` (**broken**: scripts/ not mounted; copy to groups/ before use) |
| `scripts/inference.py` | Python inference example — must be copied to `/groups/` to run inside containers |
| `scripts/` | Host-only utility scripts — **not mounted in any container** |
| `groups/` | Shared filesystem — main data exchange point |

---

## Known Constraints

1. **No GPU passthrough** — `nvidia-smi` is not available inside containers; CUDA libraries are installed but PyTorch sees no GPU. Use this mock for PBS structure and file I/O testing only.
2. **ngpus reported but not real** — PBS reports `ngpus=1` on compute-hf/hg for routing purposes, but no actual GPU compute is possible.
3. **RAM ~7.6 GB per container** — containers share the host's 125 GB; each gets ~7.6 GB. Jobs requiring large VRAM or RAM will behave very differently than on real ABCI (up to 1920 GB/node).
4. **Resource limits not enforced** — PBS tracks but OS doesn't enforce CPU/memory limits.
5. **Lustre not simulated** — shared storage is a Docker volume (no striping, no parallel I/O).
6. **InfiniBand not simulated** — containers use Docker bridge networking.
7. **`module load`** — prints `[mock-modules] load X` and exits 0; actual packages are pre-installed.
8. **`$PBS_LOCALDIR`** — points to `/local1`, a Docker named volume per node (not NVMe).
9. **`#PBS -P`** — accepted but not enforced; use any string (e.g. `default`).
10. **Job submission as root blocked** — submit jobs as `hpcuser` (exists on all nodes).

---

## Fixes Applied (2026-04-09)

### 1. PBS Datastore initialization
**Problem:** `pbs_server -t create` failed — the internal PostgreSQL datastore at `/var/spool/pbs/datastore/` didn't exist.  
**Fix:** In `entrypoint.sh`, before `pbs_server -t create`:
```bash
mkdir -p /var/spool/pbs/datastore
chown postgres:postgres /var/spool/pbs/datastore
chmod 700 /var/spool/pbs/datastore
export PBS_DATA_SERVICE_USER=postgres
/opt/pbs/libexec/pbs_db_utility install_db
```
Only the `datastore/` subdirectory is owned by postgres — other PBS dirs must stay root-owned or `pbs_server` fails its security check.

### 2. PBS security violation on startup
**Problem:** `pbs_server` crashed with `Security violation` on `server_priv/jobs/`, `server_priv/users/`, etc.  
**Root cause:** An earlier fix (`chown -R postgres:postgres /var/spool/pbs`) was too broad — PBS requires those dirs to be root-owned.  
**Fix:** Removed the broad `chown` from Dockerfile; replaced with targeted `chown` of only `datastore/` at runtime.

### 3. pbs_mom config parsing failure
**Problem:** `pbs_mom: config file(s) parsing failed` — the mom config used Torque-style directives (`$pbsserver`, `$logevent`, `$localdir`) that OpenPBS 23 doesn't accept.  
**Fix:** Replaced with an empty config file (`touch /var/spool/pbs/mom_priv/config`). pbs_mom reads `PBS_SERVER` from `/etc/pbs.conf`.

### 4. Queue routing (jobs going to wrong node)
**Problem:** Jobs submitted to `rt_HG` were dispatched to `compute-hf` (rt_HF node).  
**Fix:** Added `queue` attribute to each node so PBS restricts which queue it serves:
```bash
qmgr -c "set node compute-hf queue = rt_HF"
qmgr -c "set node compute-hg queue = rt_HG"
qmgr -c "set node compute-hc queue = rt_HC"
```

### 5. `default_queue` set before queues exist
**Problem:** `qmgr -c "set server default_queue = rt_HG"` failed because the queues hadn't been created yet.  
**Fix:** Moved that line to after the queue creation loop.

### 6. `ngpus` unknown resource
**Problem:** `set queue rt_HF resources_max.ngpus` failed — `ngpus` wasn't defined as a PBS resource.  
**Fix:** Added `qmgr -c "create resource ngpus type=long, flag=nh"` before queue configuration.

### 7. hpcuser home directory missing on compute nodes
**Problem:** Jobs failed with `Permission denied: home directory /home/hpcuser` — the `/home` Docker volume overwrites the Dockerfile-created home dir.  
**Fix:** Entrypoint creates `/home/hpcuser` on the shared volume at startup if missing.

### 8. SSH trust for output file staging
**Problem:** PBS uses SCP to copy job output from compute nodes back to the output destination. No SSH trust existed between containers.  
**Fix:** A shared RSA key pair is generated at image build time (`/etc/hpcuser_ssh/`). Entrypoint installs it into `/home/hpcuser/.ssh/authorized_keys` on all nodes. `StrictHostKeyChecking no` is set globally.

---

## Debugging Reference

### Check PBS logs
```bash
# Server log (head node)
docker exec hpc-interactive cat /var/spool/pbs/server_logs/$(date +%Y%m%d)

# Scheduler log
docker exec hpc-interactive cat /var/spool/pbs/sched_logs/$(date +%Y%m%d)

# Mom log (compute node)
docker exec hpc-compute-hg cat /var/spool/pbs/mom_logs/$(date +%Y%m%d)
```

### Job stuck in H (held) state
Usually means the job failed to start on the compute node. Check the mom log on the node it was dispatched to.

### Job stuck in Q (queued) state
Check scheduler log — usually a resource mismatch (e.g. requesting ngpus=8 when only 1 is available).

### Test the PBS test image
```bash
cd docker/
docker build -f Dockerfile.pbs-test -t pbs-test:v2 .
docker run --rm pbs-test:v2   # runs step-by-step PBS init test
```

---

## Quick Reference

```bash
# Start (with API key for Claude Code inside container)
cd /data2/kenji/projects/mock-hpc/compose
ANTHROPIC_API_KEY=your-key docker compose up -d

# Verify
docker exec hpc-interactive pbsnodes -a

# Enter login node as hpcuser (most ABCI-like)
docker exec -it hpc-interactive su - hpcuser

# Inside container — PBS commands work directly
qsub /groups/input/my-job.pbs
qstat -a
pbsnodes -a

# Run Claude inside the cluster
ANTHROPIC_API_KEY=your-key claude --dangerously-skip-permissions

# Copy project to groups before Claude session (host)
cp -r /data2/kenji/projects/myproject mock-hpc/groups/input/myproject

# Monitor from host
docker exec hpc-interactive qstat -a

# Check output
ls -la /data2/kenji/projects/mock-hpc/groups/output/

# Check datasets (read-only inside containers)
ls /datasets/

# Stop
docker compose down
```

---

**Last updated:** 2026-04-09
**Target cluster:** ABCI 3.0 (https://docs.abci.ai/v3/en/)
**Node count:** 4 (1 interactive + 3 compute: hf/hg/hc)
**Base image:** nvidia/cuda:12.4.1-runtime-ubuntu22.04
**PBS version:** OpenPBS 23.06.06
**Node.js:** 22 (LTS)
**Claude Code:** latest (`@anthropic-ai/claude-code`)
**Status:** Fully operational — all nodes running, jobs execute and produce output
