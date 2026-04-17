#!/bin/bash
set -e

echo "Starting HPC Node: $NODE_NAME ($NODE_TYPE)"

# Generate SSH host keys if missing
if [ ! -f /etc/ssh/ssh_host_rsa_key ]; then
    ssh-keygen -A
fi

# Set up hpcuser home directory on the shared /home volume
mkdir -p /home/hpcuser 2>/dev/null || true
chown hpcuser:hpcuser /home/hpcuser 2>/dev/null || true
chmod 700 /home/hpcuser 2>/dev/null || true
# Fix .claude credentials ownership so hpcuser can authenticate
if [ -d /home/hpcuser/.claude ]; then
    chown -R hpcuser:hpcuser /home/hpcuser/.claude 2>/dev/null || true
fi
# Always ensure SSH keys are in place (shared key pair from /etc/hpcuser_ssh)
mkdir -p /home/hpcuser/.ssh
cp /etc/hpcuser_ssh/id_rsa     /home/hpcuser/.ssh/id_rsa
cp /etc/hpcuser_ssh/id_rsa.pub /home/hpcuser/.ssh/authorized_keys
cat /etc/hpcuser_ssh/id_rsa.pub >> /root/.ssh/authorized_keys 2>/dev/null || \
    { mkdir -p /root/.ssh && cat /etc/hpcuser_ssh/id_rsa.pub > /root/.ssh/authorized_keys; }
chmod 700 /home/hpcuser/.ssh
chmod 600 /home/hpcuser/.ssh/id_rsa
chmod 644 /home/hpcuser/.ssh/authorized_keys
chown -R hpcuser:hpcuser /home/hpcuser/.ssh
# Disable strict host key checking for all users (dev cluster)
cat > /etc/ssh/ssh_config.d/hpc-noverify.conf <<'EOF'
Host *
    StrictHostKeyChecking no
    UserKnownHostsFile /dev/null
EOF

# Start SSH server
/etc/init.d/ssh start

# Create PBS directories
mkdir -p /var/spool/pbs/server_priv /var/spool/pbs/server_logs \
         /var/spool/pbs/mom_priv /var/spool/pbs/mom_logs \
         /var/log/pbs /var/log/postgresql
chmod 777 /var/log/postgresql

if [ "$NODE_TYPE" = "head" ]; then
    echo "Starting PBS server on interactive node..."

    # Write pbs.conf with correct runtime hostname
    cat > /etc/pbs.conf <<EOF
PBS_SERVER=interactive
PBS_START_SERVER=1
PBS_START_SCHED=1
PBS_START_MOM=0
PBS_START_COMM=1
PBS_EXEC=/opt/pbs
PBS_HOME=/var/spool/pbs
PBS_CORE_LIMIT=unlimited
PBS_SCP=/usr/bin/scp
EOF

    # Set PGSQL_BIN so PBS can manage its own PostgreSQL datastore
    export PGSQL_BIN=/usr/lib/postgresql/$(ls /etc/postgresql/ | sort -V | tail -1)/bin
    echo "Using PostgreSQL binaries from: $PGSQL_BIN"

    # Initialize PBS server database if needed (creates /var/spool/pbs/datastore/)
    if [ ! -d /var/spool/pbs/datastore ]; then
        echo "Initializing PBS datastore..."
        # Only the datastore dir needs to be postgres-owned; rest must stay root-owned
        mkdir -p /var/spool/pbs/datastore
        chown postgres:postgres /var/spool/pbs/datastore
        chmod 700 /var/spool/pbs/datastore
        export PBS_DATA_SERVICE_USER=postgres
        /opt/pbs/libexec/pbs_db_utility install_db
        pbs_server -t create 2>&1
        sleep 3
        qterm -t quick 2>/dev/null || true
        sleep 2
    fi

    # Start PBS comm daemon then server
    echo "Starting PBS comm..."
    pbs_comm &
    sleep 2

    echo "Starting PBS server..."
    pbs_server 2>&1 &
    echo "Waiting for PBS server to accept connections..."
    for i in $(seq 1 30); do
        if qstat > /dev/null 2>&1; then
            echo "PBS server ready (${i}s)"
            break
        fi
        sleep 1
    done

    # Start PBS scheduler
    echo "Starting PBS scheduler..."
    pbs_sched 2>&1 &
    sleep 2

    echo "Configuring PBS queues and resources..."

    # Server-wide settings
    qmgr -c "set server scheduling = True"
    qmgr -c "set server log_events = 511"
    qmgr -c "set server mail_from = adm"
    qmgr -c "set server query_other_jobs = True"
    qmgr -c "set server scheduler_iteration = 10"
    qmgr -c "set server resv_enable = True"
    qmgr -c "set server node_fail_requeue = 310"
    qmgr -c "set server max_concurrent_provision = 5"

    # Custom resources
    qmgr -c "create resource resource_type type=string_array, flag=h" 2>/dev/null || true
    qmgr -c "create resource ngpus type=long, flag=nh" 2>/dev/null || true

    # Create queues matching ABCI resource types
    for QUEUE in rt_HF rt_HG rt_HC; do
        qmgr -c "create queue $QUEUE" 2>/dev/null || true
        qmgr -c "set queue $QUEUE queue_type = Execution"
        qmgr -c "set queue $QUEUE enabled = True"
        qmgr -c "set queue $QUEUE started = True"
        qmgr -c "set queue $QUEUE resources_default.walltime = 01:00:00"
        qmgr -c "set queue $QUEUE resources_max.walltime = 168:00:00"
    done

    # Set default queue now that rt_HG exists
    qmgr -c "set server default_queue = rt_HG"

    # rt_HF: full node exclusive
    qmgr -c "set queue rt_HF resources_max.ngpus = 8"
    qmgr -c "set queue rt_HF resources_default.ngpus = 8"
    qmgr -c "set queue rt_HF default_chunk.resource_type = rt_HF"

    # rt_HG: GPU sharing, 1 GPU
    qmgr -c "set queue rt_HG resources_max.ngpus = 1"
    qmgr -c "set queue rt_HG resources_default.ngpus = 1"
    qmgr -c "set queue rt_HG default_chunk.resource_type = rt_HG"

    # rt_HC: CPU only
    qmgr -c "set queue rt_HC resources_max.ngpus = 0"
    qmgr -c "set queue rt_HC default_chunk.resource_type = rt_HC"

    echo "Waiting for compute nodes to register..."
    sleep 15

    # Register compute nodes with resource_type labels
    for NODE in compute-hf compute-hg compute-hc; do
        qmgr -c "create node $NODE" 2>/dev/null || true
    done

    qmgr -c "set node compute-hf resources_available.resource_type = rt_HF" 2>/dev/null || true
    qmgr -c "set node compute-hf resources_available.ngpus = 1" 2>/dev/null || true
    qmgr -c "set node compute-hf queue = rt_HF" 2>/dev/null || true

    qmgr -c "set node compute-hg resources_available.resource_type = rt_HG" 2>/dev/null || true
    qmgr -c "set node compute-hg resources_available.ngpus = 1" 2>/dev/null || true
    qmgr -c "set node compute-hg queue = rt_HG" 2>/dev/null || true

    qmgr -c "set node compute-hc resources_available.resource_type = rt_HC" 2>/dev/null || true
    qmgr -c "set node compute-hc resources_available.ngpus = 0" 2>/dev/null || true
    qmgr -c "set node compute-hc queue = rt_HC" 2>/dev/null || true

    echo "PBS server ready. Queues: rt_HF, rt_HG, rt_HC"

else
    echo "Starting PBS mom on compute node ($NODE_NAME, $RESOURCE_TYPE)..."

    mkdir -p /local1 /local2
    chmod 777 /local1 /local2

    # Write pbs.conf pointing to interactive as the PBS server
    cat > /etc/pbs.conf <<EOF
PBS_SERVER=interactive
PBS_START_SERVER=0
PBS_START_SCHED=0
PBS_START_MOM=1
PBS_START_COMM=0
PBS_EXEC=/opt/pbs
PBS_HOME=/var/spool/pbs
PBS_CORE_LIMIT=unlimited
PBS_SCP=/usr/bin/scp
EOF

    # pbs_mom reads PBS_SERVER from /etc/pbs.conf; config file must exist but can be empty
    touch /var/spool/pbs/mom_priv/config

    # Wait for PBS server to be ready
    sleep 15

    echo "Starting PBS mom..."
    pbs_mom 2>&1
    echo "PBS mom ready on $NODE_NAME ($RESOURCE_TYPE)"
fi

# Keep container running
tail -f /dev/null
