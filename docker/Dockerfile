FROM nvidia/cuda:12.4.1-runtime-ubuntu22.04

# Prevent interactive prompts during apt installs (e.g. timezone)
ENV DEBIAN_FRONTEND=noninteractive
ENV TZ=Asia/Tokyo

# Install system packages
RUN apt-get update && apt-get install -y \
    build-essential \
    curl \
    wget \
    git \
    openssh-server \
    openssh-client \
    sudo \
    python3 \
    python3-pip \
    python3-dev \
    libhwloc-dev \
    libxml2-dev \
    libtool \
    autoconf \
    automake \
    gcc \
    g++ \
    make \
    libssl-dev \
    libpam0g-dev \
    libxt-dev \
    pkg-config \
    postgresql \
    postgresql-client \
    libpq-dev \
    libedit-dev \
    libical-dev \
    flex \
    bison \
    swig \
    tcl-dev \
    tk-dev \
    libexpat1-dev \
    && rm -rf /var/lib/apt/lists/*

# Install Python packages for inference
RUN pip install --no-cache-dir \
    torch==2.6.0 \
    torchvision==0.21.0 \
    numpy \
    pandas \
    scipy

# Install OpenPBS
RUN mkdir -p /opt/pbs && \
    cd /opt/pbs && \
    wget -q -L https://github.com/openpbs/openpbs/archive/refs/tags/v23.06.06.tar.gz -O openpbs-23.06.06.tar.gz && \
    tar -xzf openpbs-23.06.06.tar.gz && \
    cd openpbs-23.06.06 && \
    autoreconf -i && \
    ./configure --prefix=/opt/pbs --without-x && \
    make && \
    make install && \
    cd / && \
    rm -rf /opt/pbs/openpbs-23.06.06*

# Setup PBS environment
ENV PATH=/opt/pbs/bin:/opt/pbs/sbin:$PATH \
    LD_LIBRARY_PATH=/opt/pbs/lib:$LD_LIBRARY_PATH

# Initialize PostgreSQL cluster (required by pbs_server's internal dataservice)
RUN pg_createcluster 14 main --start-conf=manual || true

# Run PBS post-install to create /etc/pbs.conf and system symlinks
RUN /opt/pbs/libexec/pbs_postinstall server 2>/dev/null || true && \
    /opt/pbs/libexec/pbs_postinstall mom 2>/dev/null || true && \
    /opt/pbs/libexec/pbs_postinstall sched 2>/dev/null || true


# Create PBS user
RUN useradd -r -s /bin/bash pbsadmin || true

# Create default HPC user (present on all nodes for job execution)
RUN useradd -m -u 1000 -s /bin/bash hpcuser || true

# Generate a shared SSH key pair for hpcuser (same in all containers — dev only)
# Keys are stored in /etc/hpcuser_ssh so they survive the /home volume mount
RUN mkdir -p /etc/hpcuser_ssh && \
    ssh-keygen -t rsa -b 2048 -f /etc/hpcuser_ssh/id_rsa -N "" && \
    chmod 600 /etc/hpcuser_ssh/id_rsa && \
    chmod 644 /etc/hpcuser_ssh/id_rsa.pub

# Setup SSH
RUN mkdir -p /run/sshd && \
    ssh-keygen -A && \
    echo "PermitRootLogin yes" >> /etc/ssh/sshd_config && \
    echo "PubkeyAuthentication yes" >> /etc/ssh/sshd_config

# /etc/profile.d/modules.sh stub — matches ABCI's "source /etc/profile.d/modules.sh"
# Job scripts source this before calling "module load X"
RUN mkdir -p /etc/profile.d && \
    cat > /etc/profile.d/modules.sh <<'EOF'
# Mock module system — mirrors ABCI's Lmod interface
module() {
    local cmd="$1"
    shift
    case "$cmd" in
        load|add)       echo "[mock-modules] load $*" ;;
        unload|rm)      echo "[mock-modules] unload $*" ;;
        list)           echo "[mock-modules] No modules loaded (mock)" ;;
        avail)          echo "[mock-modules] Available: cuda/12.4 python/3.12 hpcx/2.20 gcc/13.1 intel/2024.1" ;;
        purge)          echo "[mock-modules] All modules purged (mock)" ;;
        switch|swap)    echo "[mock-modules] switch $*" ;;
        *)              echo "[mock-modules] $cmd $*" ;;
    esac
}
EOF

# Create work directories matching ABCI mount points
RUN mkdir -p /home /groups /local1 /local2 && \
    chmod 777 /home /groups /local1 /local2

# Install Node.js (LTS) and Claude Code CLI
RUN curl -fsSL https://deb.nodesource.com/setup_22.x | bash - && \
    apt-get install -y nodejs && \
    npm install -g @anthropic-ai/claude-code && \
    rm -rf /var/lib/apt/lists/* && \
    find /root/.local/bin /root/.local/share/claude/versions -maxdepth 1 -type f -name 'claude*' 2>/dev/null | head -1 | xargs -I{} cp {} /usr/local/bin/claude && \
    chmod 755 /usr/local/bin/claude

# Create entrypoint script
COPY entrypoint.sh /entrypoint.sh
RUN chmod +x /entrypoint.sh

EXPOSE 22 15001 15002 15003 15004

ENTRYPOINT ["/entrypoint.sh"]
