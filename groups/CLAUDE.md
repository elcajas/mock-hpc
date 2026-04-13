# ABCI 3.0 Mock Cluster - Agent Context

You are running inside a Docker-based mock of the **ABCI 3.0** HPC cluster.
Real ABCI docs: https://docs.abci.ai/v3/en/

## Your Environment

- **Scheduler:** OpenPBS (same interface as real ABCI)
- **Current node:** Check `hostname` — you are on one of:
  - `interactive` — login/head node, submit jobs from here
  - `compute-hf` — GPU node (queue rt_HF)
  - `compute-hg` — GPU node, shared (queue rt_HG)
  - `compute-hc` — CPU only (queue rt_HC)
- **GPU:** NVIDIA RTX 6000 Ada (available on compute-hf and compute-hg; simulates H200 for workflow purposes)
- **CUDA:** 12.4
- **Python:** 3.x with PyTorch 2.6.0

## Filesystem

| Path | Purpose | Shared? |
|------|---------|---------|
| `/groups/` | Primary shared storage — use for input/output | Yes (all nodes) |
| `/groups/input/` | Input datasets | Yes |
| `/groups/output/` | Job results and outputs | Yes |
| `/home/` | User home directories | Yes |
| `/local1/` | Node-local scratch (`$PBS_LOCALDIR`) | No (per node) |

## Job Submission (run from `interactive` node)

```bash
qsub /groups/myjob.pbs     # Submit a job
qstat                       # Check job status
qstat -f <job_id>           # Full job details
qdel <job_id>               # Cancel a job
pbsnodes -a                 # Check node status
```

## PBS Job Script Template — exact ABCI syntax

```bash
#!/bin/sh
#PBS -N job-name
#PBS -q rt_HG
#PBS -l select=1
#PBS -l walltime=01:00:00
#PBS -P default
#PBS -o /groups/output/job.out
#PBS -e /groups/output/job.err

source /etc/profile.d/modules.sh   # required before module load
module load cuda/12.4

cd $PBS_O_WORKDIR

python3 /groups/input/your_script.py
```

## Resource Type Queues

| Queue (`-q`) | GPUs | CPUs | Use case |
|---|---|---|---|
| `rt_HF` | 8 (mock: 1) | 192 (mock: shared) | Full node exclusive GPU |
| `rt_HG` | 1 | 16 (mock: shared) | Single GPU, node-sharing |
| `rt_HC` | 0 | 32 (mock: shared) | CPU-only jobs |

**Note:** On real ABCI, `-q rt_HG` is a fixed allocation (16 cores, 1 GPU, 160GB RAM). Locally, resource limits are configured in PBS but not enforced by the OS.

## PBS Environment Variables (set at runtime)

| Variable | Value |
|----------|-------|
| `$PBS_JOBID` | Job ID (e.g. `1.interactive`) |
| `$PBS_JOBNAME` | Job name from `#PBS -N` |
| `$PBS_O_WORKDIR` | Directory where qsub was called |
| `$PBS_NP` | Number of CPUs allocated |
| `$PBS_NODEFILE` | File listing allocated nodes |
| `$PBS_LOCALDIR` | Node-local scratch path (`/local1`) |
| `$PBS_ARRAY_INDEX` | Task index for array jobs |

## Job Arrays

```bash
#!/bin/sh
#PBS -q rt_HG
#PBS -l select=1
#PBS -J 1-10
#PBS -P default

source /etc/profile.d/modules.sh
cd $PBS_O_WORKDIR
python3 /groups/input/process.py --index $PBS_ARRAY_INDEX
```

## Interactive Jobs

```bash
qsub -I -q rt_HG -l select=1 -l walltime=01:00:00 -P default
```

## Module System

`source /etc/profile.d/modules.sh` is a stub here — it exports a `module()` function that prints `[mock-modules] load <name>` and succeeds. Packages are pre-installed in the image. On real ABCI, this loads the actual Lmod environment.

Available module names to use in scripts (no-op locally, real on ABCI):
- `cuda/12.4`, `cuda/13.0`
- `python/3.12`, `python/3.13`
- `hpcx/2.20` (MPI)
- `gcc/13.1`, `intel/2024.1`

## Mock vs Real ABCI

| Feature | Mock | Real ABCI |
|---------|------|-----------|
| GPU | RTX 6000 Ada (1x) | H200 SXM (8x per node) |
| Resource limits | PBS-configured, not OS-enforced | Enforced |
| `module load` | No-op stub | Real Lmod |
| `/local1` | Docker named volume | NVMe SSD (7TB) |
| Filesystem | Docker volume | Lustre (75PB) |
| PBS behavior | Same | Same |
| Job script syntax | **Identical** | — |
