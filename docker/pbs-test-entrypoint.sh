#!/bin/bash
set -e

echo "=== PBS Datastore Init Test ==="

# Write a minimal pbs.conf
cat > /etc/pbs.conf <<EOF
PBS_SERVER=localhost
PBS_START_SERVER=1
PBS_START_SCHED=1
PBS_START_MOM=0
PBS_START_COMM=1
PBS_EXEC=/opt/pbs
PBS_HOME=/var/spool/pbs
PBS_CORE_LIMIT=unlimited
PBS_SCP=/usr/bin/scp
EOF

export PGSQL_BIN=/usr/lib/postgresql/$(ls /etc/postgresql/ | sort -V | tail -1)/bin
echo "PGSQL_BIN=$PGSQL_BIN"

echo ""
echo "=== Step 1: Initialize PBS datastore ==="
mkdir -p /var/spool/pbs/datastore
chown postgres:postgres /var/spool/pbs/datastore
chmod 700 /var/spool/pbs/datastore
export PBS_DATA_SERVICE_USER=postgres
/opt/pbs/libexec/pbs_db_utility install_db
echo "pbs_db_utility exit: $?"

echo ""
echo "=== Step 2: pbs_server -t create ==="
pbs_server -t create 2>&1
sleep 8

echo ""
echo "=== Step 3: Verify ==="
ls /var/spool/pbs/datastore/ 2>/dev/null && echo "DATASTORE OK" || echo "DATASTORE MISSING"
cat /var/spool/pbs/server_priv/db_user 2>/dev/null || echo "no db_user file"

echo ""
echo "=== Step 4: Stop PBS ==="
qterm -t quick 2>/dev/null || true

echo ""
echo "=== Done. Container will keep running for inspection ==="
tail -f /dev/null
