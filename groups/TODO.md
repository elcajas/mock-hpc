# Mock Cluster — TODO / Construction Checklist

This file tracks gaps found between the mock cluster and real ABCI 3.0,
and the verifications to run after each fix.

After all fixes are applied, update `CLAUDE.md` to reflect the corrected mock state:
- GPU availability per queue
- `/local2/`, `/datasets/` in filesystem table
- `$PBS_NP`, `$PBS_LOCALDIR` as set (not unset)
- Remove mock-specific caveats that no longer apply
- Update Mock vs Real table

---

## GPU Passthrough

**Issue:** No GPU is accessible on any node (interactive or compute).
`nvidia-smi` is not found; `torch.cuda.is_available()` returns False everywhere.

**Required fix:** Pass through the host GPU(s) to Docker containers.
For Docker Compose, add to each compute service:
```yaml
deploy:
  resources:
    reservations:
      devices:
        - driver: nvidia
          count: 1        # rt_HG: 1, rt_HF: 8 (or all)
          capabilities: [gpu]
```
Also ensure `nvidia-container-toolkit` is installed on the host.

**Verification after fix:**
```bash
# From interactive node — submit to each queue:
qsub /groups/output/test_gpu.sh   # uses rt_HF

# Inside job, check:
nvidia-smi -L                                        # should list GPU(s)
python3 -c "import torch; print(torch.cuda.is_available())"  # should be True
echo $CUDA_VISIBLE_DEVICES                           # should be set by PBS
```

---

## PBS Environment Variables

**Issue:** Several PBS variables are unset at runtime.

| Variable | Expected | Actual |
|---|---|---|
| `$PBS_NP` | Number of allocated CPUs | Unset |
| `$PBS_LOCALDIR` | `/local1` | Unset |
| `$CUDA_VISIBLE_DEVICES` | GPU indices allocated | Unset |

**Required fix:** Configure PBS MoM (pbs_mom) to set these variables,
or add them to the PBS prologue script (`/etc/pbs_mom/prologue`).

**Verification after fix:**
```bash
# Submit probe and check output:
qsub /groups/output/test_probe_hf.sh
# In output, all three variables should be non-empty
```

---

## `source` in `#!/bin/sh` Scripts

**Issue:** `/bin/sh` is `dash` in this mock. `source` is a bash builtin and fails.
Real ABCI's `/bin/sh` supports `source`.

**Required fix:** Either symlink `/bin/sh` → `bash`, or configure the base image
to use bash as the default shell.

**Verification after fix:**
```bash
# Submit a job with #!/bin/sh that uses source:
qsub /groups/output/test_probe.sh   # original uses #!/bin/sh
# Should not show "source: not found" in output
```

---

## `module load` on Non-HF Nodes

**Issue:** `module load cuda/12.4` failed on `compute-hg` when script used `#!/bin/sh`
(because `source /etc/profile.d/modules.sh` failed first).
After fixing the `source` issue above, verify modules work on all nodes.

**Verification after fix:**
```bash
# Submit to each queue:
qsub /groups/output/test_probe_hf.sh   # rt_HF
qsub /groups/output/test_probe_hg.sh   # rt_HG (create copy)
qsub /groups/output/test_probe_hc.sh   # rt_HC
# None should show "module: not found"
```

---

## `/local1` Scratch (PBS_LOCALDIR)

**Issue:** `/local1` exists and has ~1.8TB free, but `$PBS_LOCALDIR` is unset.
On real ABCI, PBS sets `$PBS_LOCALDIR=/local1` and the directory is job-scoped
(cleaned up after the job).

**Required fix:** Set `PBS_LOCALDIR=/local1` in PBS MoM config or prologue.
Optionally add job-scoped cleanup via epilogue script.

**Verification after fix:**
```bash
# In job output, PBS_LOCALDIR should be /local1
# Write and read a file to confirm it works:
echo test > $PBS_LOCALDIR/scratch_test.txt && cat $PBS_LOCALDIR/scratch_test.txt
```

---

## `conda` Not Found in Jobs

**Issue:** `conda` command is not available inside PBS jobs. `conda activate iv25` fails.
Python falls back to `/bin/python3` (system Python) instead of the conda env.

**Required fix:** Initialize conda in the job environment. Add to PBS prologue or job scripts:
```bash
source /opt/conda/etc/profile.d/conda.sh   # adjust path to actual conda install
```
Or set `PATH` to include the conda env in the PBS MoM environment.

**Verification after fix:**
```bash
# In job output:
conda activate iv25
python3 -c "import sys; print(sys.executable)"  # should show conda env path, not /bin/python3
```

---

## `mpirun` / `torchrun` Not Found in Jobs

**Issue:** Both `mpirun` and `torchrun` are not on `PATH` inside jobs.
These are required for multinode_bench and distributed training.

**Required fix:**
- `torchrun` — install PyTorch in the job environment (depends on conda fix above)
- `mpirun` — install OpenMPI or HPC-X in the image, or load via `module load hpcx/2.20`

**Verification after fix:**
```bash
which torchrun && torchrun --version
which mpirun && mpirun --version
```

---

## Multi-Node: Only One Physical Node Allocated

**Issue:** `select=2` allocated 2 slots but both on the same node (`compute-hf`).
`PBS_NODEFILE` lists the same hostname twice — `sort -u` gives only 1 unique node.
Real ABCI would place each slot on a separate physical node.

**Required fix:** Add a second `compute-hf` node to the Docker Compose setup,
or configure PBS to treat each container as a separate node.

**Verification after fix:**
```bash
# After submitting test_multinode.sh with select=2:
# sort -u $PBS_NODEFILE should list 2 different hostnames
```

---

## `/datasets` is Read-Only

**Issue:** `/datasets` exists and contains actual dataset directories (Assembly101, EK100,
Ego4D, EgoDex, EgoExo, HD-EPIC, HanDyVQAv2, SSv2, etc.) but is **read-only**.
`/local2` is writable.

**Note:** `/datasets` appears to be the actual input dataset storage for this mock.
Update CLAUDE.md filesystem table to document both paths and their purposes.

**Required fix:** Document `/datasets` as the dataset root in CLAUDE.md.
Read-only is likely intentional — no fix needed, just documentation.

**Verification:** Already confirmed — `/datasets` lists all dataset directories.

---

## Output File Naming: `<jobid>.OU` not `<jobname>.o<id>`

**Issue:** PBS output files are named `<jobid>.OU` (e.g. `4.interactive.OU`)
instead of the conventional `<jobname>.o<id>` (e.g. `test_misc.o4`).
This is a mock PBS configuration difference.

**Required fix:** Configure PBS `$default_qsub_arguments` or server attributes
to change output file naming convention, or document as a known mock difference.

**Verification after fix:**
```bash
# Output file should be named test_probe.o<id> not <id>.interactive.OU
```

---

## `#PBS -P default` Works Fine

**Confirmed:** `#PBS -P default` is accepted without error on this mock.
No action needed.

---

## Job Arrays Work Correctly

**Confirmed:** `#PBS -J 1-3` creates 3 subjobs, `$PBS_ARRAY_INDEX` is set correctly (1, 2, 3),
`$PBS_JOBID` includes the array index (e.g. `6[1].interactive`).
No action needed.

---

## Verification Script

Run this after applying fixes to check all items at once:

```bash
qsub /groups/output/test_probe_hf.sh
qsub /groups/output/test_probe_hg.sh
qsub /groups/output/test_probe_hc.sh
# Wait for completion, then review outputs in /groups/output/
```

Probe script: `/groups/output/test_probe.py`
Job scripts: `/groups/output/test_probe_hf.sh`, `test_probe_hg.sh`, `test_probe_hc.sh`

After all fixes, also run:
```bash
qsub /groups/output/test_misc.sh       # conda, mpirun, torchrun, /local2, /datasets
qsub /groups/output/test_multinode.sh  # multi-node allocation
qsub /groups/output/test_array.sh      # job arrays
```
