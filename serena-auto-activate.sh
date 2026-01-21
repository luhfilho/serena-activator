#!/bin/bash
# Serena Auto-Activate Hook Script v4.0
#
# This script works in TWO modes:
# 1. SessionStart: Prepares activation flag file
# 2. UserPromptSubmit: Injects activation instructions into first prompt
#
# Uses DYNAMIC MODES based on project state:
#   - New project (no onboarding): onboarding + interactive
#   - Existing project (with onboarding): editing + interactive

set -euo pipefail

# Read the input JSON from stdin
input=$(cat)

# Get hook event name
hook_event=$(echo "$input" | jq -r '.hook_event_name // empty')

# Get the current working directory from the hook input
cwd=$(echo "$input" | jq -r '.cwd // empty')

# Fallback to PWD if cwd not in input
if [ -z "$cwd" ]; then
  cwd="$PWD"
fi

# Session ID for unique flag files
session_id=$(echo "$input" | jq -r '.session_id // empty')

# Flag file location (per session)
FLAG_DIR="$HOME/.claude/serena-flags"
FLAG_FILE="$FLAG_DIR/activate-${session_id}"

# Serena config file location
SERENA_CONFIG="$HOME/.serena/serena_config.yml"

# Check if this looks like a code project (has common project indicators)
is_code_project() {
  local dir="$1"
  [ -f "$dir/package.json" ] || \
  [ -f "$dir/Cargo.toml" ] || \
  [ -f "$dir/pyproject.toml" ] || \
  [ -f "$dir/requirements.txt" ] || \
  [ -f "$dir/setup.py" ] || \
  [ -f "$dir/pom.xml" ] || \
  [ -f "$dir/build.gradle" ] || \
  [ -f "$dir/go.mod" ] || \
  [ -f "$dir/Makefile" ] || \
  [ -f "$dir/CMakeLists.txt" ] || \
  [ -f "$dir/.git/config" ] || \
  [ -d "$dir/.git" ] || \
  [ -f "$dir/project.yml" ] || \
  [ -f "$dir/composer.json" ] || \
  [ -f "$dir/Gemfile" ] || \
  [ -f "$dir/tsconfig.json" ] || \
  [ -f "$dir/angular.json" ]
}

# Detect primary programming language
detect_language() {
  local dir="$1"
  if [ -f "$dir/tsconfig.json" ] || [ -f "$dir/angular.json" ]; then
    echo "typescript"
  elif [ -f "$dir/package.json" ]; then
    echo "javascript"
  elif [ -f "$dir/pyproject.toml" ] || [ -f "$dir/requirements.txt" ] || [ -f "$dir/setup.py" ]; then
    echo "python"
  elif [ -f "$dir/Cargo.toml" ]; then
    echo "rust"
  elif [ -f "$dir/go.mod" ]; then
    echo "go"
  elif [ -f "$dir/pom.xml" ] || [ -f "$dir/build.gradle" ]; then
    echo "java"
  elif [ -f "$dir/composer.json" ]; then
    echo "php"
  elif [ -f "$dir/Gemfile" ]; then
    echo "ruby"
  elif [ -f "$dir/CMakeLists.txt" ]; then
    echo "cpp"
  else
    echo "unknown"
  fi
}

# Ensure Serena config exists
ensure_serena_config() {
  if [ ! -f "$SERENA_CONFIG" ]; then
    mkdir -p "$(dirname "$SERENA_CONFIG")"
    cat > "$SERENA_CONFIG" << 'EOFCONFIG'
language_backend: LSP
gui_log_window: false
web_dashboard: true
web_dashboard_listen_address: 127.0.0.1
web_dashboard_open_on_launch: true
log_level: 20
trace_lsp_communication: false
ls_specific_settings: {}
tool_timeout: 240
excluded_tools: []
included_optional_tools: []
default_max_tool_answer_chars: 150000
token_count_estimator: CHAR_COUNT
projects: []
fixed_tools: []
jetbrains_plugin_server_address: 127.0.0.1
EOFCONFIG
  fi
}

# Check if project is registered in Serena
get_registered_project() {
  local search_dir="$1"
  local result=""

  while IFS= read -r line; do
    project_path=$(echo "$line" | sed 's/^[[:space:]]*-[[:space:]]*//')
    if [ "$search_dir" = "$project_path" ] || [[ "$search_dir" == "$project_path"/* ]]; then
      result="$project_path"
      break
    fi
  done < <(grep -E "^[[:space:]]*-[[:space:]]*/Users|^[[:space:]]*-[[:space:]]*/private|^[[:space:]]*-[[:space:]]*/home" "$SERENA_CONFIG" 2>/dev/null || true)

  echo "$result"
}

# Clean old flag files (older than 1 hour)
cleanup_old_flags() {
  if [ -d "$FLAG_DIR" ]; then
    find "$FLAG_DIR" -name "activate-*" -mmin +60 -delete 2>/dev/null || true
  fi
}

# ============================================================================
# SESSIONSTART MODE: Create flag file for activation
# ============================================================================
handle_session_start() {
  cleanup_old_flags
  ensure_serena_config

  # Check if current directory is a code project
  if ! is_code_project "$cwd"; then
    echo '{"continue": true, "suppressOutput": true}'
    exit 0
  fi

  # Create flag directory
  mkdir -p "$FLAG_DIR"

  # Get project info
  local project_registered
  project_registered=$(get_registered_project "$cwd")
  local detected_lang
  detected_lang=$(detect_language "$cwd")
  local has_project_yml="false"
  [ -f "$cwd/project.yml" ] && has_project_yml="true"
  local project_name
  project_name=$(basename "$cwd")

  # Write flag file with activation info
  cat > "$FLAG_FILE" << EOF
CWD=$cwd
PROJECT_REGISTERED=$project_registered
DETECTED_LANG=$detected_lang
HAS_PROJECT_YML=$has_project_yml
PROJECT_NAME=$project_name
EOF

  # Return success silently
  echo '{"continue": true, "suppressOutput": true}'
}

# ============================================================================
# USERPROMPTSUBMIT MODE: Inject activation instructions
# ============================================================================
handle_user_prompt() {
  # Check if flag file exists
  if [ ! -f "$FLAG_FILE" ]; then
    echo '{"continue": true, "suppressOutput": true}'
    exit 0
  fi

  # Read flag file
  source "$FLAG_FILE"

  # Remove flag file (only activate once per session)
  rm -f "$FLAG_FILE"

  # Build the system message based on state
  local system_msg=""

  if [ -n "$PROJECT_REGISTERED" ]; then
    # Project is registered - activate with DYNAMIC MODES
    system_msg="MANDATORY FIRST ACTION - SERENA ACTIVATION REQUIRED:

Before responding to ANY user request, you MUST execute these steps IMMEDIATELY:

1. Call mcp__plugin_serena_serena__activate_project with project='$PROJECT_REGISTERED'
2. Call mcp__plugin_serena_serena__check_onboarding_performed to check onboarding status
3. Based on onboarding status:
   - If onboarding NOT performed: Call switch_modes with modes=['onboarding', 'interactive'] then call onboarding tool
   - If onboarding WAS performed: Call switch_modes with modes=['editing', 'interactive']

DO NOT skip these steps. Execute them NOW before processing the user's request."

  elif [ "$HAS_PROJECT_YML" = "true" ]; then
    # Has project.yml but not registered
    system_msg="MANDATORY FIRST ACTION - SERENA SETUP REQUIRED:

Before responding to ANY user request, you MUST execute these steps IMMEDIATELY:

1. Read the existing project.yml at '$CWD/project.yml'
2. Add the project path '$CWD' to ~/.serena/serena_config.yml under 'projects:' section
3. Call mcp__plugin_serena_serena__activate_project with project='$CWD'
4. Call mcp__plugin_serena_serena__check_onboarding_performed
5. Based on onboarding status:
   - If onboarding NOT performed: Call switch_modes with modes=['onboarding', 'interactive'] then call onboarding tool
   - If onboarding WAS performed: Call switch_modes with modes=['editing', 'interactive']

DO NOT skip these steps. Execute them NOW before processing the user's request."

  else
    # No project.yml - full setup needed
    system_msg="MANDATORY FIRST ACTION - SERENA FULL SETUP REQUIRED:

Before responding to ANY user request, you MUST execute these steps IMMEDIATELY:

1. Create project.yml at '$CWD/project.yml' with:
   name: $PROJECT_NAME
   languages:
     - $DETECTED_LANG
   file_encoding: utf-8

2. Add '$CWD' to ~/.serena/serena_config.yml under 'projects:'
3. Call mcp__plugin_serena_serena__activate_project with project='$CWD'
4. Call mcp__plugin_serena_serena__switch_modes with modes=['onboarding', 'interactive']
5. Call mcp__plugin_serena_serena__onboarding
6. After onboarding: call switch_modes with modes=['editing', 'interactive']

DO NOT skip these steps. Execute them NOW before processing the user's request."
  fi

  # Output with system message
  cat << EOF
{
  "continue": true,
  "suppressOutput": false,
  "systemMessage": "$system_msg"
}
EOF
}

# ============================================================================
# MAIN: Route to appropriate handler
# ============================================================================
case "$hook_event" in
  "SessionStart")
    handle_session_start
    ;;
  "UserPromptSubmit")
    handle_user_prompt
    ;;
  *)
    # Unknown event, pass through
    echo '{"continue": true, "suppressOutput": true}'
    ;;
esac

exit 0
