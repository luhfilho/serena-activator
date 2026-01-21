#!/bin/bash
# Serena Auto-Activator Installer v2.0
#
# This script installs TWO complementary Serena automation systems:
#
# 1. HOOKS APPROACH (Default):
#    - Activates Serena PLUGIN installed in Claude Code
#    - Manages project.yml, modes, onboarding
#    - Triggers after first user prompt
#
# 2. WRAPPER APPROACH (Optional):
#    - Starts STANDALONE Serena MCP server via uvx
#    - Intercepts `claude` command before execution
#    - Per-project isolation with unique ports
#
# Usage:
#   bash install.sh              # Install BOTH hooks + wrapper (default)
#   bash install.sh --hooks      # Install hooks only
#   bash install.sh --wrapper    # Install wrapper only

set -euo pipefail

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
NC='\033[0m' # No Color

# Paths
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
CLAUDE_DIR="$HOME/.claude"
CLAUDE_SCRIPTS_DIR="$CLAUDE_DIR/scripts"
CLAUDE_FLAGS_DIR="$CLAUDE_DIR/serena-flags"
SERENA_DIR="$HOME/.serena"
SETTINGS_FILE="$CLAUDE_DIR/settings.json"
WRAPPER_BIN_DIR="$HOME/bin"

# Source files
SOURCE_HOOK_SCRIPT="$SCRIPT_DIR/serena-auto-activate.sh"
SOURCE_WRAPPER_SCRIPT="$SCRIPT_DIR/claude-wrapper.sh"

# Target files
TARGET_HOOK_SCRIPT="$CLAUDE_SCRIPTS_DIR/serena-auto-activate.sh"
TARGET_WRAPPER_SCRIPT="$WRAPPER_BIN_DIR/claude"

# Installation modes
INSTALL_HOOKS=false
INSTALL_WRAPPER=false

# Parse arguments
parse_args() {
  case "${1:-}" in
    --hooks)
      INSTALL_HOOKS=true
      ;;
    --wrapper)
      INSTALL_WRAPPER=true
      ;;
    *)
      # Default: install BOTH hooks and wrapper
      INSTALL_HOOKS=true
      INSTALL_WRAPPER=true
      ;;
  esac
}

# Print functions
print_header() {
  echo -e "\n${BLUE}╔════════════════════════════════════════════════════════════════╗${NC}"
  echo -e "${BLUE}║${NC}     ${GREEN}Serena Auto-Activator Installer v2.0${NC}                       ${BLUE}║${NC}"
  echo -e "${BLUE}╚════════════════════════════════════════════════════════════════╝${NC}\n"
}

print_step() {
  echo -e "${BLUE}➤${NC} $1"
}

print_success() {
  echo -e "  ${GREEN}✓${NC} $1"
}

print_warning() {
  echo -e "  ${YELLOW}⚠${NC} $1"
}

print_error() {
  echo -e "  ${RED}✗${NC} $1"
}

print_info() {
  echo -e "  ${CYAN}ℹ${NC} $1"
}

# Check prerequisites
check_prerequisites() {
  print_step "Checking prerequisites..."

  local errors=0

  # Check jq (required for hooks)
  if ! command -v jq &> /dev/null; then
    if [ "$INSTALL_HOOKS" = true ]; then
      print_error "jq is not installed. Required for hooks installation:"
      echo -e "    ${YELLOW}brew install jq${NC}  (macOS)"
      echo -e "    ${YELLOW}apt install jq${NC}   (Ubuntu/Debian)"
      errors=$((errors + 1))
    else
      print_warning "jq is not installed (not required for wrapper-only)"
    fi
  else
    print_success "jq is installed"
  fi

  # Check uvx (required for wrapper)
  if [ "$INSTALL_WRAPPER" = true ]; then
    if ! command -v uvx &> /dev/null; then
      print_error "uvx is not installed. Required for wrapper installation:"
      echo -e "    ${YELLOW}pip install uv${NC}  or  ${YELLOW}pipx install uv${NC}"
      errors=$((errors + 1))
    else
      print_success "uvx is installed"
    fi
  fi

  # Check Claude Code
  if ! command -v claude &> /dev/null; then
    print_warning "Claude Code CLI not found in PATH"
    print_info "Install from: https://claude.ai/code"
  else
    print_success "Claude Code CLI found"
  fi

  # Check if Claude Code directory exists
  if [ ! -d "$CLAUDE_DIR" ]; then
    print_warning "Claude Code directory not found. Will create it."
  else
    print_success "Claude Code directory exists"
  fi

  # Check source files
  if [ "$INSTALL_HOOKS" = true ] && [ ! -f "$SOURCE_HOOK_SCRIPT" ]; then
    print_error "Hook script not found: $SOURCE_HOOK_SCRIPT"
    errors=$((errors + 1))
  fi

  if [ "$INSTALL_WRAPPER" = true ] && [ ! -f "$SOURCE_WRAPPER_SCRIPT" ]; then
    print_error "Wrapper script not found: $SOURCE_WRAPPER_SCRIPT"
    errors=$((errors + 1))
  fi

  if [ $errors -gt 0 ]; then
    echo -e "\n${RED}Installation aborted due to missing prerequisites.${NC}"
    exit 1
  fi
}

# Create necessary directories
create_directories() {
  print_step "Creating directories..."

  mkdir -p "$CLAUDE_SCRIPTS_DIR"
  print_success "Created $CLAUDE_SCRIPTS_DIR"

  mkdir -p "$CLAUDE_FLAGS_DIR"
  print_success "Created $CLAUDE_FLAGS_DIR"

  mkdir -p "$SERENA_DIR"
  print_success "Created $SERENA_DIR"

  if [ "$INSTALL_WRAPPER" = true ]; then
    mkdir -p "$WRAPPER_BIN_DIR"
    print_success "Created $WRAPPER_BIN_DIR"
  fi
}

# Install hooks
install_hooks() {
  if [ "$INSTALL_HOOKS" = false ]; then
    return
  fi

  print_step "Installing hooks approach..."

  # Copy hook script
  cp "$SOURCE_HOOK_SCRIPT" "$TARGET_HOOK_SCRIPT"
  chmod +x "$TARGET_HOOK_SCRIPT"
  print_success "Installed serena-auto-activate.sh"

  # Configure hooks in settings.json
  configure_hooks
}

# Configure hooks in settings.json
configure_hooks() {
  print_step "Configuring Claude Code hooks..."

  # Create settings.json if it doesn't exist
  if [ ! -f "$SETTINGS_FILE" ]; then
    echo '{}' > "$SETTINGS_FILE"
    print_warning "Created new settings.json"
  fi

  # Backup current settings
  cp "$SETTINGS_FILE" "$SETTINGS_FILE.backup.$(date +%Y%m%d%H%M%S)"
  print_success "Backed up current settings"

  # Read current settings
  local current_settings
  current_settings=$(cat "$SETTINGS_FILE")

  # Define the hook configuration
  local hook_config='{
    "type": "command",
    "command": "bash $HOME/.claude/scripts/serena-auto-activate.sh",
    "timeout": 10
  }'

  local matcher_config="{
    \"matcher\": \"*\",
    \"hooks\": [$hook_config]
  }"

  # Add SessionStart hook
  if echo "$current_settings" | jq -e '.hooks.SessionStart' > /dev/null 2>&1; then
    local has_our_hook
    has_our_hook=$(echo "$current_settings" | jq '[.hooks.SessionStart[].hooks[].command // ""] | any(contains("serena-auto-activate"))' 2>/dev/null || echo "false")

    if [ "$has_our_hook" = "true" ]; then
      print_warning "SessionStart hook already configured"
    else
      current_settings=$(echo "$current_settings" | jq ".hooks.SessionStart += [$matcher_config]")
      print_success "Added SessionStart hook"
    fi
  else
    current_settings=$(echo "$current_settings" | jq ".hooks.SessionStart = [$matcher_config]")
    print_success "Created SessionStart hook"
  fi

  # Add UserPromptSubmit hook
  if echo "$current_settings" | jq -e '.hooks.UserPromptSubmit' > /dev/null 2>&1; then
    local has_our_hook
    has_our_hook=$(echo "$current_settings" | jq '[.hooks.UserPromptSubmit[].hooks[].command // ""] | any(contains("serena-auto-activate"))' 2>/dev/null || echo "false")

    if [ "$has_our_hook" = "true" ]; then
      print_warning "UserPromptSubmit hook already configured"
    else
      current_settings=$(echo "$current_settings" | jq ".hooks.UserPromptSubmit += [$matcher_config]")
      print_success "Added UserPromptSubmit hook"
    fi
  else
    current_settings=$(echo "$current_settings" | jq ".hooks.UserPromptSubmit = [$matcher_config]")
    print_success "Created UserPromptSubmit hook"
  fi

  # Write updated settings
  echo "$current_settings" | jq '.' > "$SETTINGS_FILE"
  print_success "Updated settings.json"
}

# Install wrapper
install_wrapper() {
  if [ "$INSTALL_WRAPPER" = false ]; then
    return
  fi

  print_step "Installing wrapper approach..."

  # Check if real claude exists and would be shadowed
  local real_claude
  real_claude=$(command -v claude 2>/dev/null || true)

  if [ -n "$real_claude" ] && [ "$real_claude" = "$TARGET_WRAPPER_SCRIPT" ]; then
    print_warning "Wrapper already installed at $TARGET_WRAPPER_SCRIPT"
  elif [ -n "$real_claude" ]; then
    print_info "Real claude found at: $real_claude"
  fi

  # Copy wrapper script
  cp "$SOURCE_WRAPPER_SCRIPT" "$TARGET_WRAPPER_SCRIPT"
  chmod +x "$TARGET_WRAPPER_SCRIPT"
  print_success "Installed claude wrapper to $TARGET_WRAPPER_SCRIPT"

  # Check PATH
  if [[ ":$PATH:" != *":$WRAPPER_BIN_DIR:"* ]]; then
    print_warning "$WRAPPER_BIN_DIR is not in PATH"
    print_info "Add to your shell config:"
    echo -e "    ${YELLOW}export PATH=\"\$HOME/bin:\$PATH\"${NC}"
  else
    print_success "$WRAPPER_BIN_DIR is in PATH"
  fi

  # Configure MCP server in claude.json
  configure_mcp_server
}

# Configure MCP server for wrapper approach
configure_mcp_server() {
  local claude_json="$HOME/.claude.json"

  print_step "Configuring MCP server..."

  if [ -f "$claude_json" ]; then
    # Backup existing config
    cp "$claude_json" "$claude_json.backup.$(date +%Y%m%d%H%M%S)"
    print_success "Backed up ~/.claude.json"

    # Check if serena is already configured
    if jq -e '.mcpServers.serena' "$claude_json" > /dev/null 2>&1; then
      print_warning "Serena MCP server already configured in ~/.claude.json"
      return
    fi

    # Add serena to existing config
    local updated_config
    updated_config=$(jq '.mcpServers.serena = {"type": "sse", "url": "${SERENA_URL}"}' "$claude_json")
    echo "$updated_config" | jq '.' > "$claude_json"
    print_success "Added Serena MCP server to ~/.claude.json"
  else
    # Create new config
    cat > "$claude_json" << 'EOF'
{
  "mcpServers": {
    "serena": {
      "type": "sse",
      "url": "${SERENA_URL}"
    }
  }
}
EOF
    print_success "Created ~/.claude.json with Serena MCP server"
  fi
}

# Create Serena config if needed
create_serena_config() {
  print_step "Checking Serena configuration..."

  local serena_config="$SERENA_DIR/serena_config.yml"

  if [ ! -f "$serena_config" ]; then
    cat > "$serena_config" << 'EOFCONFIG'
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
    print_success "Created default serena_config.yml"
  else
    print_success "Serena configuration already exists"
  fi
}

# Print completion message
print_completion() {
  echo -e "\n${GREEN}╔════════════════════════════════════════════════════════════════╗${NC}"
  echo -e "${GREEN}║${NC}     ${GREEN}Installation Complete!${NC}                                       ${GREEN}║${NC}"
  echo -e "${GREEN}╚════════════════════════════════════════════════════════════════╝${NC}\n"

  echo -e "${CYAN}Installed components:${NC}\n"

  if [ "$INSTALL_HOOKS" = true ]; then
    echo -e "  ${GREEN}✓${NC} ${BLUE}Hooks Approach${NC} (Serena Plugin Activation)"
    echo -e "    • Activates Serena plugin after first prompt"
    echo -e "    • Manages project.yml, modes, onboarding"
    echo -e "    • Works with existing Serena plugin"
    echo -e ""
  fi

  if [ "$INSTALL_WRAPPER" = true ]; then
    echo -e "  ${GREEN}✓${NC} ${BLUE}Wrapper Approach${NC} (Standalone MCP Server)"
    echo -e "    • Starts Serena server BEFORE Claude loads"
    echo -e "    • Per-project isolation with unique ports"
    echo -e "    • Requires uvx (for auto-install from git)"
    echo -e ""

    if [[ ":$PATH:" != *":$WRAPPER_BIN_DIR:"* ]]; then
      echo -e "  ${YELLOW}⚠ ACTION REQUIRED:${NC} Add ~/bin to your PATH:"
      echo -e "    ${YELLOW}echo 'export PATH=\"\$HOME/bin:\$PATH\"' >> ~/.zshrc${NC}"
      echo -e "    ${YELLOW}source ~/.zshrc${NC}"
      echo -e ""
    fi
  fi

  echo -e "${CYAN}How to test:${NC}\n"
  echo -e "  1. Restart your terminal (or source your shell config)"
  echo -e "  2. Navigate to any code project"
  echo -e "  3. Run: ${YELLOW}claude${NC}"
  echo -e "  4. Serena should activate automatically!"
  echo -e ""

  echo -e "${CYAN}Troubleshooting:${NC}\n"
  echo -e "  • Hooks logs: Check Claude Code transcript"
  echo -e "  • Wrapper logs: ${YELLOW}~/.cache/serena/<hash>/serena.log${NC}"
  echo -e ""

  echo -e "To uninstall: ${YELLOW}bash $(dirname "$0")/uninstall.sh${NC}"
}

# Main execution
main() {
  parse_args "$@"
  print_header

  echo -e "${CYAN}Installation mode:${NC}"
  [ "$INSTALL_HOOKS" = true ] && echo -e "  ${GREEN}✓${NC} Hooks (Plugin Activation)"
  [ "$INSTALL_WRAPPER" = true ] && echo -e "  ${GREEN}✓${NC} Wrapper (Standalone Server)"
  echo ""

  check_prerequisites
  create_directories
  install_hooks
  install_wrapper
  create_serena_config
  print_completion
}

main "$@"
