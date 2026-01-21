#!/usr/bin/env bash
# Claude Code Wrapper with Automatic Serena MCP Server Management
# Based on: https://gist.github.com/semikolon/7f6791779e0f8ac07a41fd29a19eb44b
# Enhanced for serena-activator project v1.0
#
# This wrapper transparently starts exactly one Serena instance per project
# with unique ports. It intercepts all `claude` CLI calls and manages
# standalone Serena MCP servers.
#
# IMPORTANT: This is DIFFERENT from the hooks approach:
# - Hooks: Activate Serena PLUGIN installed in Claude Code
# - Wrapper: Start STANDALONE Serena MCP server via uvx
#
# Use wrapper when:
# - You want Serena to start BEFORE Claude Code loads
# - You need standalone MCP server (not plugin)
# - You work with multiple projects in different terminals
#
# USAGE: Rename this to 'claude' and place in PATH before the real claude
# CACHE: ~/.cache/serena/<project-hash>/{port,pid,serena.lock/}
# PORTS: Auto-assigned from 9000-9999 range, consistent per project

set -euo pipefail

# ============================================================================
# CONFIGURATION
# ============================================================================

# Port range for Serena servers
PORT_START=9000
PORT_END=9999

# Timeout settings
LOCK_TIMEOUT=10
HEALTH_CHECK_TIMEOUT=10
HEALTH_CHECK_INTERVAL=0.5

# Cache directory base
CACHE_BASE="${XDG_CACHE_HOME:-$HOME/.cache}/serena"

# ============================================================================
# FIND REAL CLAUDE BINARY
# ============================================================================

# Exclude our directory from PATH to find the real claude
original_path="${PATH}"
script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
filtered_path=$(echo "${PATH}" | tr ':' '\n' | grep -v "^${script_dir}$" | tr '\n' ':' | sed 's/:$//')

real_claude=$(PATH="${filtered_path}" command -v claude 2>/dev/null || true)

if [[ -z "${real_claude}" ]]; then
    echo "Error: Could not find the real claude binary in PATH" >&2
    echo "Make sure Claude Code is installed: https://claude.ai/code" >&2
    exit 1
fi

# ============================================================================
# PROJECT DETECTION
# ============================================================================

# Detect project root (prefer git, fallback to current directory)
detect_project_root() {
    git -C "${PWD}" rev-parse --show-toplevel 2>/dev/null || echo "${PWD}"
}

project_root=$(detect_project_root)
project_name=$(basename "${project_root}")

# Create cache directory based on project path hash
project_hash=$(echo -n "${project_root}" | shasum | cut -d' ' -f1)
cache_dir="${CACHE_BASE}/${project_hash}"
mkdir -p "${cache_dir}"

# Cache file paths
port_file="${cache_dir}/port"
pid_file="${cache_dir}/pid"
log_file="${cache_dir}/serena.log"
lock_dir="${cache_dir}/serena.lock"
lock_pid_file="${lock_dir}/pid"

# ============================================================================
# HEALTH CHECK (CRITICAL: Don't use curl on SSE endpoints!)
# ============================================================================

# Check if Serena is healthy on given port using /dev/tcp
# NEVER use curl on /sse endpoint - SSE streams never terminate!
check_serena_health() {
    local port=$1
    timeout 1 bash -c "echo > /dev/tcp/127.0.0.1/${port}" 2>/dev/null
}

# ============================================================================
# PORT MANAGEMENT
# ============================================================================

# Find a free port in the configured range
find_free_port() {
    for ((port=PORT_START; port<=PORT_END; port++)); do
        if ! lsof -i ":${port}" >/dev/null 2>&1; then
            echo "$port"
            return
        fi
    done
    # Fallback to random port if range is exhausted
    echo $((RANDOM + 10000))
}

# ============================================================================
# LOCKING (mkdir-based for portability)
# ============================================================================

acquire_lock() {
    local start_time=$(date +%s)

    while :; do
        # mkdir is atomic - either succeeds completely or fails
        if mkdir "$lock_dir" 2>/dev/null; then
            printf '%s\n' "$$" >"$lock_pid_file"
            trap 'release_lock' EXIT INT TERM HUP
            return 0
        fi

        # Check for stale lock
        if [[ -f "$lock_pid_file" ]]; then
            local locker_pid=$(cat "$lock_pid_file" 2>/dev/null || echo "")
            if [[ -n "$locker_pid" ]] && ! kill -0 "$locker_pid" 2>/dev/null; then
                echo "Found stale lock held by $locker_pid - removing" >&2
                rm -rf "$lock_dir"
                continue
            fi
        fi

        # Check timeout
        local now=$(date +%s)
        if [[ $((now - start_time)) -ge $LOCK_TIMEOUT ]]; then
            echo "Error: Could not acquire Serena lock after ${LOCK_TIMEOUT}s" >&2
            return 1
        fi
        sleep 0.2
    done
}

release_lock() {
    if [[ -d "$lock_dir" ]] && [[ "$(cat "$lock_pid_file" 2>/dev/null)" == "$$" ]]; then
        rm -rf "$lock_dir"
    fi
}

# ============================================================================
# SERENA SERVER MANAGEMENT
# ============================================================================

start_serena_server() {
    local port=$1

    echo "Starting Serena MCP server on port ${port} for: ${project_name}"

    # Ensure log directory exists
    mkdir -p "$(dirname "$log_file")"

    # Start Serena using uvx with nohup
    # Key: </dev/null prevents uvx from inheriting stdin
    nohup uvx --from git+https://github.com/oraios/serena serena start-mcp-server \
        --project "${project_root}" \
        --context ide-assistant \
        --transport sse \
        --port "${port}" \
        >"${log_file}" 2>&1 </dev/null &

    local serena_pid=$!
    disown  # Remove from job control

    echo "${serena_pid}" > "${pid_file}"
    echo "${port}" > "${port_file}"

    # Wait for Serena to be ready
    echo "Waiting for Serena to be ready..."
    local max_attempts=$((HEALTH_CHECK_TIMEOUT * 2))
    for ((i=1; i<=max_attempts; i++)); do
        if check_serena_health "${port}"; then
            echo "✓ Serena ready on port ${port}"
            return 0
        fi
        sleep "${HEALTH_CHECK_INTERVAL}"
    done

    echo "Warning: Serena may not be fully ready yet (check ${log_file})" >&2
    return 0
}

# ============================================================================
# MAIN LOGIC
# ============================================================================

# Acquire lock to prevent race conditions
if ! acquire_lock; then
    exit 1
fi

# Check for existing healthy Serena instance
serena_port=""
if [[ -f "${port_file}" ]]; then
    cached_port=$(cat "${port_file}")
    if check_serena_health "$cached_port"; then
        # Reuse existing healthy instance
        serena_port="$cached_port"
    else
        # Serena is not healthy, clean up stale files
        rm -f "${port_file}" "${pid_file}"
    fi
fi

# Start Serena if needed
if [[ -z "$serena_port" ]]; then
    serena_port=$(find_free_port)
    start_serena_server "$serena_port"
fi

# Export SERENA_URL for Claude to use
export SERENA_URL="http://localhost:${serena_port}/sse"

# Lock will be released by trap on exit

# Execute the real Claude with all arguments
exec "${real_claude}" "$@"
