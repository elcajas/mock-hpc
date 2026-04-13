#!/usr/bin/env python3
"""
Simple GPU inference script for testing HPC job submission.
Simulates running inference on a batch of data.
"""

import torch
import sys
import time
import json
from pathlib import Path

def main():
    # Get job info from environment
    job_id = "UNKNOWN"
    if 'PBS_JOBID' in __import__('os').environ:
        job_id = __import__('os').environ['PBS_JOBID']

    hostname = __import__('socket').gethostname()

    # Check GPU availability
    gpu_available = torch.cuda.is_available()
    device = torch.device("cuda" if gpu_available else "cpu")

    print(f"Job ID: {job_id}")
    print(f"Hostname: {hostname}")
    print(f"GPU Available: {gpu_available}")
    print(f"Device: {device}")

    if gpu_available:
        print(f"GPU Device: {torch.cuda.get_device_name(0)}")
        print(f"GPU Memory: {torch.cuda.get_device_properties(0).total_memory / 1e9:.2f} GB")

    # Simulate inference workload
    print("\nRunning simulated inference...")
    batch_size = 32
    input_size = 1024
    num_batches = 10

    start_time = time.time()

    for batch in range(num_batches):
        # Create random input tensor
        x = torch.randn(batch_size, input_size, device=device)

        # Simulate inference (matrix multiplication)
        y = torch.matmul(x, torch.randn(input_size, 256, device=device))

        # Simulate I/O (save output)
        output_file = Path(f"/groups/output/batch_{batch:03d}.pt")
        output_file.parent.mkdir(parents=True, exist_ok=True)
        torch.save(y, output_file)

        elapsed = time.time() - start_time
        print(f"  Batch {batch+1}/{num_batches} completed - {elapsed:.2f}s")
        time.sleep(0.5)  # Simulate some compute time

    total_time = time.time() - start_time

    # Write results
    results = {
        "job_id": job_id,
        "hostname": hostname,
        "gpu_available": gpu_available,
        "device": str(device),
        "batch_size": batch_size,
        "num_batches": num_batches,
        "total_time_seconds": total_time
    }

    results_file = Path(f"/groups/output/results_{job_id.replace('.', '_')}.json")
    results_file.parent.mkdir(parents=True, exist_ok=True)
    with open(results_file, 'w') as f:
        json.dump(results, f, indent=2)

    print(f"\nInference complete!")
    print(f"Total time: {total_time:.2f}s")
    print(f"Results saved to: {results_file}")

if __name__ == "__main__":
    main()
