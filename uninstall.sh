#!/bin/bash
# Serena Auto-Activator Uninstaller v2.0
#
# This script removes the Serena auto-activation system from Claude Code.
# It removes hooks, wrapper, and scripts, but preserves your Serena configuration
# and registered projects.
#
# Usage:
#   bash uninstall.sh            # Remove all components
#   bash uninstall.sh --hooks    # Remove hooks only
#   bash uninstall.sh --wrapper  # Remove wrapper only

set -euo pipefail

# Colors for output
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
NC='\033[0m' # No Color

# Paths
CLAUDE_DIR="$HOME/.claude"
CLAUDE_SCRIPTS_DIR="$CLAUDE_DIR/scripts"
CLAUDE_FLAGS_DIR="$CLAUDE_DIR/serena-flags"
SETTINGS_FILE="$CLAUDE_DIR/settings.json"
WRAPPER_BIN_DIR="$HOME/bin"
TARGET_HOOK_SCRIPT="$CLAUDE_SCRIPTS_DIR/serena-auto-activate.sh"
TARGET_WRAPPER_SCRIPT="$WRAPPER_BIN_DIR/claude"
SERENA_CACHE_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/serena"
CLAUDE_JSON="$HOME/.claude.json"

# Uninstall modes
REMOVE_HOOKS=false
REMOVE_WRAPPER=false

# Parse arguments
parse_args() {
  case "${1:-}" in
    --hooks)
      REMOVE_HOOKS=true
      ;;
    --wrapper)
      REMOVE_WRAPPER=true
      ;;
    *)
      # Default: remove all
      REMOVE_HOOKS=true
      REMOVE_WRAPPER=true
      ;;
  esac
}

# Print functions
print_header() {
  echo -e "\n${RED}╔════════════════════════════════════════════════════════════════╗${NC}"
  echo -e "${RED}║${NC}     ${YELLOW}Serena Auto-Activator Uninstaller v2.0${NC}                      ${RED}║${NC}"
  echo -e "${RED}╚════════════════════════════════════════════════════════════════╝${NC}\n"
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

# Ask for confirmation
confirm_uninstall() {
  echo -e "${YELLOW}This will remove the Serena auto-activation system.${NC}"
  echo -e "Your Serena configuration and registered projects will be preserved.\n"

  echo -e "${CYAN}Components to remove:${NC}"
  [ "$REMOVE_HOOKS" = true ] && echo -e "  • Hooks (Plugin Activation)"
  [ "$REMOVE_WRAPPER" = true ] && echo -e "  • Wrapper (Standalone Server)"
  echo ""

  read -p "Are you sure you want to uninstall? (y/N): " response
  case "$response" in
    [yY][eE][sS]|[yY])
      return 0
      ;;
    *)
      echo -e "\n${BLUE}Uninstallation cancelled.${NC}"
      exit 0
      ;;
  esac
}

# Remove hooks components
remove_hooks() {
  if [ "$REMOVE_HOOKS" = false ]; then
    return
  fi

  print_step "Removing hooks components..."

  # Remove hook script
  if [ -f "$TARGET_HOOK_SCRIPT" ]; then
    rm "$TARGET_HOOK_SCRIPT"
    print_success "Removed serena-auto-activate.sh"
  else
    print_warning "Hook script not found (already removed?)"
  fi

  # Remove flag files
  if [ -d "$CLAUDE_FLAGS_DIR" ]; then
    rm -rf "$CLAUDE_FLAGS_DIR"
    print_success "Removed serena-flags directory"
  else
    print_warning "Flags directory not found"
  fi

  # Remove hooks from settings.json
  remove_hooks_from_settings
}

# Remove hooks from settings.json
remove_hooks_from_settings() {
  print_step "Removing hooks from settings.json..."

  if [ ! -f "$SETTINGS_FILE" ]; then
    print_warning "settings.json not found"
    return
  fi

  # Check if jq is available
  if ! command -v jq &> /dev/null; then
    print_error "jq is not installed. Cannot modify settings.json automatically."
    echo -e "    Please manually remove the serena-auto-activate hooks from:"
    echo -e "    ${YELLOW}$SETTINGS_FILE${NC}"
    return
  fi

  # Backup current settings
  cp "$SETTINGS_FILE" "$SETTINGS_FILE.backup.$(date +%Y%m%d%H%M%S)"
  print_success "Backed up current settings"

  # Read current settings
  local current_settings
  current_settings=$(cat "$SETTINGS_FILE")

  # Remove serena hooks from SessionStart
  if echo "$current_settings" | jq -e '.hooks.SessionStart' > /dev/null 2>&1; then
    current_settings=$(echo "$current_settings" | jq '
      .hooks.SessionStart = [
        .hooks.SessionStart[] |
        select(.hooks | all(.command | contains("serena-auto-activate") | not))
      ]
    ')

    # Remove empty SessionStart array
    local session_start_count
    session_start_count=$(echo "$current_settings" | jq '.hooks.SessionStart | length')
    if [ "$session_start_count" = "0" ]; then
      current_settings=$(echo "$current_settings" | jq 'del(.hooks.SessionStart)')
    fi

    print_success "Removed SessionStart hook"
  fi

  # Remove serena hooks from UserPromptSubmit
  if echo "$current_settings" | jq -e '.hooks.UserPromptSubmit' > /dev/null 2>&1; then
    current_settings=$(echo "$current_settings" | jq '
      .hooks.UserPromptSubmit = [
        .hooks.UserPromptSubmit[] |
        select(.hooks | all(.command | contains("serena-auto-activate") | not))
      ]
    ')

    # Remove empty UserPromptSubmit array
    local user_prompt_count
    user_prompt_count=$(echo "$current_settings" | jq '.hooks.UserPromptSubmit | length')
    if [ "$user_prompt_count" = "0" ]; then
      current_settings=$(echo "$current_settings" | jq 'del(.hooks.UserPromptSubmit)')
    fi

    print_success "Removed UserPromptSubmit hook"
  fi

  # Remove empty hooks object if no hooks remain
  local hooks_empty
  hooks_empty=$(echo "$current_settings" | jq '.hooks | length == 0' 2>/dev/null || echo "false")
  if [ "$hooks_empty" = "true" ]; then
    current_settings=$(echo "$current_settings" | jq 'del(.hooks)')
  fi

  # Write updated settings
  echo "$current_settings" | jq '.' > "$SETTINGS_FILE"
  print_success "Updated settings.json"
}

# Remove wrapper components
remove_wrapper() {
  if [ "$REMOVE_WRAPPER" = false ]; then
    return
  fi

  print_step "Removing wrapper components..."

  # Check if wrapper exists and is our script
  if [ -f "$TARGET_WRAPPER_SCRIPT" ]; then
    # Verify it's our wrapper (contains serena references)
    if grep -q "serena" "$TARGET_WRAPPER_SCRIPT" 2>/dev/null; then
      rm "$TARGET_WRAPPER_SCRIPT"
      print_success "Removed claude wrapper from ~/bin"
    else
      print_warning "~/bin/claude exists but doesn't appear to be our wrapper - skipping"
    fi
  else
    print_warning "Wrapper not found at $TARGET_WRAPPER_SCRIPT"
  fi

  # Remove Serena cache directory
  if [ -d "$SERENA_CACHE_DIR" ]; then
    rm -rf "$SERENA_CACHE_DIR"
    print_success "Removed Serena cache directory"
  else
    print_warning "Serena cache directory not found"
  fi

  # Remove MCP server config from claude.json
  remove_mcp_config
}

# Remove MCP server config from claude.json
remove_mcp_config() {
  print_step "Removing MCP server config..."

  if [ ! -f "$CLAUDE_JSON" ]; then
    print_warning "~/.claude.json not found"
    return
  fi

  if ! command -v jq &> /dev/null; then
    print_warning "jq not installed - cannot modify ~/.claude.json"
    return
  fi

  # Check if serena is configured
  if ! jq -e '.mcpServers.serena' "$CLAUDE_JSON" > /dev/null 2>&1; then
    print_warning "Serena MCP server not found in ~/.claude.json"
    return
  fi

  # Backup
  cp "$CLAUDE_JSON" "$CLAUDE_JSON.backup.$(date +%Y%m%d%H%M%S)"
  print_success "Backed up ~/.claude.json"

  # Remove serena from mcpServers
  local updated_config
  updated_config=$(jq 'del(.mcpServers.serena)' "$CLAUDE_JSON")

  # If mcpServers is empty, remove it too
  local mcp_count
  mcp_count=$(echo "$updated_config" | jq '.mcpServers | length')
  if [ "$mcp_count" = "0" ]; then
    updated_config=$(echo "$updated_config" | jq 'del(.mcpServers)')
  fi

  echo "$updated_config" | jq '.' > "$CLAUDE_JSON"
  print_success "Removed Serena from ~/.claude.json"
}

# Print completion message
print_completion() {
  echo -e "\n${GREEN}╔════════════════════════════════════════════════════════════════╗${NC}"
  echo -e "${GREEN}║${NC}     ${GREEN}Uninstallation Complete!${NC}                                     ${GREEN}║${NC}"
  echo -e "${GREEN}╚════════════════════════════════════════════════════════════════╝${NC}\n"

  echo -e "${CYAN}Preserved:${NC}"
  echo -e "  • ~/.serena/serena_config.yml (your project registrations)"
  echo -e "  • Project-specific project.yml files"
  echo -e ""

  echo -e "${CYAN}Removed:${NC}"
  if [ "$REMOVE_HOOKS" = true ]; then
    echo -e "  • ~/.claude/scripts/serena-auto-activate.sh"
    echo -e "  • ~/.claude/serena-flags/ directory"
    echo -e "  • Hooks from settings.json"
  fi
  if [ "$REMOVE_WRAPPER" = true ]; then
    echo -e "  • ~/bin/claude wrapper"
    echo -e "  • ~/.cache/serena/ directory"
    echo -e "  • Serena MCP config from ~/.claude.json"
  fi
  echo -e ""

  echo -e "To reinstall: ${YELLOW}bash install.sh${NC}"
}

# Main execution
main() {
  parse_args "$@"
  print_header
  confirm_uninstall
  remove_hooks
  remove_wrapper
  print_completion
}

main "$@"
