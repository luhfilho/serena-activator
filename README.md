# Serena Auto-Activator for Claude Code

Automatic project activation for [Serena](https://github.com/serena-ai/serena) when using Claude Code. This tool provides **two complementary automation approaches** that can be used independently or together.

## Two Approaches

| Feature | Hooks Approach | Wrapper Approach |
|---------|---------------|------------------|
| **How it works** | Activates Serena PLUGIN installed in Claude Code | Starts STANDALONE Serena MCP server via uvx |
| **When Serena starts** | After first user prompt | Before Claude loads |
| **Requirement** | Serena plugin installed in Claude Code | uvx installed (pip install uv) |
| **Best for** | Existing Serena plugin users | Standalone MCP server needs |
| **Isolation** | Session-based via flag files | Per-project with unique ports |

### When to Use Each

**Use Hooks (Default)** if you:
- Already have Serena plugin installed in Claude Code
- Want automatic activation without changing PATH
- Prefer simpler setup

**Use Wrapper** if you:
- Want Serena to start BEFORE Claude Code loads
- Need standalone MCP server (not plugin)
- Work with multiple projects in different terminals
- Want per-project isolation with unique ports

**Use Both** if you:
- Want maximum flexibility
- Want fallback options
- Work in different contexts

## Features

### Hooks Approach
- **Automatic Project Detection**: Detects 17+ project types (Node.js, Python, Rust, Go, Java, etc.)
- **Smart Language Detection**: Automatically identifies the primary programming language
- **Dynamic Mode Selection**: Uses `editing+interactive` for existing projects, `onboarding+interactive` for new ones
- **Auto-Registration**: Automatically registers new projects in Serena configuration
- **Session Isolation**: Uses flag files to ensure activation happens only once per session

### Wrapper Approach
- **Pre-emptive Startup**: Serena starts BEFORE Claude loads
- **Per-Project Isolation**: Unique port per project (9000-9999 range)
- **Automatic Port Management**: Consistent port assignment based on project path hash
- **Health Monitoring**: Reuses healthy existing instances
- **Portable Locking**: mkdir-based atomic locking across platforms

## Prerequisites

### For Hooks Approach
- **Claude Code** installed and configured
- **Serena** plugin installed in Claude Code
- **jq** for JSON processing

### For Wrapper Approach
- **Claude Code** installed and configured
- **uvx** for running Serena (from uv package)
- **jq** for JSON processing (optional, for config management)

### Installing Dependencies

```bash
# macOS
brew install jq
pip install uv  # or: pipx install uv

# Ubuntu/Debian
sudo apt install jq
pip install uv

# Fedora
sudo dnf install jq
pip install uv
```

## Installation

```bash
# Clone or download this repository
git clone https://github.com/your-username/serena-activator.git
cd serena-activator

# Install BOTH hooks and wrapper (default, recommended)
bash install.sh

# Install hooks only
bash install.sh --hooks

# Install wrapper only
bash install.sh --wrapper
```

### What Gets Installed

**Hooks Installation:**
1. `~/.claude/scripts/serena-auto-activate.sh` - Hook script
2. `~/.claude/serena-flags/` - Session flag directory
3. Hooks in `~/.claude/settings.json` (SessionStart + UserPromptSubmit)
4. `~/.serena/serena_config.yml` - Default config if missing

**Wrapper Installation:**
1. `~/bin/claude` - Wrapper script (intercepts claude command)
2. `~/.claude.json` - MCP server configuration
3. `~/.cache/serena/` - Per-project cache directory

## Uninstallation

```bash
# Remove all components
bash uninstall.sh

# Remove hooks only
bash uninstall.sh --hooks

# Remove wrapper only
bash uninstall.sh --wrapper
```

This preserves your Serena configuration and registered projects while removing only the auto-activation components.

## How It Works

### Hooks Approach (Plugin Activation)

The system uses two Claude Code hooks to ensure reliable activation:

1. **SessionStart Hook**:
   - Detects if current directory is a code project
   - Analyzes project state (registered? has project.yml? language?)
   - Creates a flag file with activation instructions

2. **UserPromptSubmit Hook**:
   - Triggers when you send your first prompt
   - Reads the flag file and injects activation instructions
   - Removes the flag file (one-time activation)

```
┌─────────────────┐     ┌──────────────────┐     ┌─────────────────┐
│  SessionStart   │────>│  Create Flag     │────>│  Flag File      │
│  Hook           │     │  with Project    │     │  Created        │
└─────────────────┘     │  Analysis        │     └─────────────────┘
                        └──────────────────┘              │
                                                          ▼
┌─────────────────┐     ┌──────────────────┐     ┌─────────────────┐
│  Serena         │<────│  Inject          │<────│ UserPromptSubmit│
│  Activated      │     │  Instructions    │     │  Hook           │
└─────────────────┘     └──────────────────┘     └─────────────────┘
```

### Wrapper Approach (Standalone MCP Server)

The wrapper intercepts the `claude` command and manages a standalone Serena server:

1. **Command Interception**: `~/bin/claude` shadows the real claude binary
2. **Project Detection**: Identifies project root (git or cwd)
3. **Server Management**: Starts/reuses Serena MCP server on unique port
4. **Environment Setup**: Exports `SERENA_URL` for Claude to use
5. **Execution**: Passes control to real Claude with all arguments

```
┌─────────────────┐     ┌──────────────────┐     ┌─────────────────┐
│  User runs      │────>│  Wrapper         │────>│  Check for      │
│  `claude`       │     │  Intercepts      │     │  Healthy Server │
└─────────────────┘     └──────────────────┘     └─────────────────┘
                                                          │
                        ┌──────────────────┐              ▼
                        │  Start New       │<────[No healthy server]
                        │  Serena Server   │
                        └──────────────────┘
                                │
                                ▼
┌─────────────────┐     ┌──────────────────┐
│  Real Claude    │<────│  Export          │
│  Executes       │     │  SERENA_URL      │
└─────────────────┘     └──────────────────┘
```

**Key Technical Details:**
- Uses `/dev/tcp` for health checks (NOT curl - SSE streams never terminate!)
- mkdir-based atomic locking for concurrency safety
- Ports assigned from hash of project path (consistent across sessions)
- Automatic stale lock detection and cleanup

### Project Detection

Both approaches recognize projects by checking for these files:

| File | Technology |
|------|------------|
| `package.json` | Node.js/JavaScript |
| `tsconfig.json` | TypeScript |
| `angular.json` | Angular |
| `pyproject.toml`, `requirements.txt`, `setup.py` | Python |
| `Cargo.toml` | Rust |
| `go.mod` | Go |
| `pom.xml`, `build.gradle` | Java |
| `composer.json` | PHP |
| `Gemfile` | Ruby |
| `CMakeLists.txt` | C/C++ |
| `.git/` | Any Git repository |
| `project.yml` | Serena project |

### Activation Scenarios (Hooks)

#### Scenario 1: Registered Project
- Project is in `~/.serena/serena_config.yml`
- Activates project
- Checks onboarding status
- Sets appropriate modes

#### Scenario 2: Has project.yml but Not Registered
- Reads existing `project.yml`
- Registers project in Serena config
- Activates and sets modes

#### Scenario 3: New Project (No project.yml)
- Creates `project.yml` with detected language
- Registers project in Serena config
- Runs full onboarding sequence

## Configuration

### Serena Configuration

Located at `~/.serena/serena_config.yml`:

```yaml
language_backend: LSP
web_dashboard: true
projects:
  - /path/to/your/project1
  - /path/to/your/project2
```

### Claude Code Settings (Hooks)

Hooks are configured in `~/.claude/settings.json`:

```json
{
  "hooks": {
    "SessionStart": [
      {
        "matcher": "*",
        "hooks": [
          {
            "type": "command",
            "command": "bash $HOME/.claude/scripts/serena-auto-activate.sh",
            "timeout": 10
          }
        ]
      }
    ],
    "UserPromptSubmit": [
      {
        "matcher": "*",
        "hooks": [
          {
            "type": "command",
            "command": "bash $HOME/.claude/scripts/serena-auto-activate.sh",
            "timeout": 10
          }
        ]
      }
    ]
  }
}
```

### MCP Server Configuration (Wrapper)

Located at `~/.claude.json`:

```json
{
  "mcpServers": {
    "serena": {
      "type": "sse",
      "url": "${SERENA_URL}"
    }
  }
}
```

The `${SERENA_URL}` is dynamically set by the wrapper before launching Claude.

## Troubleshooting

### Hooks Approach Issues

**Serena Not Activating:**

1. **Check if project is detected**:
   ```bash
   # Should have one of: package.json, tsconfig.json, .git, etc.
   ls -la
   ```

2. **Check hook execution**:
   ```bash
   # Start Claude Code with debug
   claude --debug
   ```

3. **Verify flag file creation**:
   ```bash
   # After starting Claude Code, check for flag file
   ls ~/.claude/serena-flags/
   ```

### Wrapper Approach Issues

**Wrapper Not Working:**

1. **Check PATH order**:
   ```bash
   which claude
   # Should show ~/bin/claude if wrapper is active
   ```

2. **Add ~/bin to PATH** (if needed):
   ```bash
   echo 'export PATH="$HOME/bin:$PATH"' >> ~/.zshrc
   source ~/.zshrc
   ```

3. **Check Serena logs**:
   ```bash
   # Find your project's cache directory
   ls ~/.cache/serena/

   # View logs for a specific project
   cat ~/.cache/serena/<hash>/serena.log
   ```

4. **Verify uvx is installed**:
   ```bash
   which uvx
   # Should show path to uvx
   ```

**Port Conflicts:**

```bash
# Check what's using ports in Serena range
lsof -i :9000-9999

# Kill stale Serena processes
pkill -f "serena start-mcp-server"
```

### Manual Activation

If auto-activation fails, you can manually activate:

```
1. Call mcp__plugin_serena_serena__activate_project with project='/your/project/path'
2. Call mcp__plugin_serena_serena__switch_modes with modes=['editing', 'interactive']
```

### Reset Installation

```bash
# Remove and reinstall
bash uninstall.sh
bash install.sh --all
```

## File Structure

```
serena-activator/
├── README.md                    # This file
├── install.sh                   # Installation script (v2.0)
├── uninstall.sh                # Uninstallation script (v2.0)
├── serena-auto-activate.sh     # Hook script (v4.0)
└── claude-wrapper.sh           # Wrapper script (v1.0)
```

## Version History

### v2.0 (Current)
- Added wrapper approach for standalone MCP server
- Dual installation modes (hooks, wrapper, or both)
- Enhanced uninstaller for modular removal
- Based on [semikolon's gist](https://gist.github.com/semikolon/7f6791779e0f8ac07a41fd29a19eb44b)

### v1.0
- Initial release with hooks approach
- Two-phase activation (SessionStart + UserPromptSubmit)
- Flag file pattern for session isolation
- Automatic cleanup of old flag files (>1 hour)
- Dynamic mode selection based on onboarding status
- Auto-registration of new projects
- Language detection

## Contributing

Contributions are welcome! Please feel free to submit issues and pull requests.

## License

MIT License - feel free to use, modify, and distribute.

## Credits

- Wrapper approach based on [semikolon's gist](https://gist.github.com/semikolon/7f6791779e0f8ac07a41fd29a19eb44b)
- [Serena](https://github.com/oraios/serena) - Semantic code analysis for AI agents
- [Claude Code](https://claude.ai/code) - Anthropic's CLI for Claude

## Related Projects

- [Serena](https://github.com/oraios/serena) - Semantic code analysis for AI agents
- [Claude Code](https://claude.ai/code) - Anthropic's CLI for Claude
