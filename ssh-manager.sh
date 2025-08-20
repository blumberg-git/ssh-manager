#!/usr/bin/env bash

# SSH Key Manager Script v3.3
# Enhanced with platform detection, comprehensive key management, and automation
# Build: 3.3.0
# Build Time: 2025-01-20 15:30:00

set -euo pipefail
IFS=$'\n\t'

# Colors - simplified and reliable
readonly RED='\033[0;31m'
readonly GREEN='\033[0;32m'
readonly YELLOW='\033[1;33m'
readonly BLUE='\033[0;34m'
readonly MAGENTA='\033[0;35m'
readonly CYAN='\033[0;36m'
readonly BOLD='\033[1m'
readonly NC='\033[0m'

# Configuration
readonly SCRIPT_VERSION="3.3.0"
readonly BUILD_TIME="$(date '+%Y-%m-%d %H:%M:%S')"
readonly SSH_DIR="$HOME/.ssh"

# Additional SSH key locations (e.g., iCloud, Dropbox, OneDrive)
# These will be checked in addition to the default ~/.ssh directory
ADDITIONAL_KEY_PATHS=(
    "$HOME/Library/Mobile Documents/com~apple~CloudDocs/.ssh_keys"  # iCloud Drive
    "$HOME/Dropbox/.ssh_keys"                                         # Dropbox
    "$HOME/OneDrive/.ssh_keys"                                        # OneDrive
    "$HOME/.ssh_shared"                                               # Custom shared location
)

# Configuration files - can also be synced via cloud
readonly CONFIG_DIR="${SSH_MANAGER_CONFIG_DIR:-$HOME/.ssh_manager}"
readonly CONFIG_FILE="$CONFIG_DIR/shortcuts"
readonly ALIAS_FILE="$CONFIG_DIR/aliases"
readonly LOG_DIR="$CONFIG_DIR/logs"
readonly LOG_FILE="$LOG_DIR/ssh_manager_$(date +%Y%m%d).log"
readonly BACKUP_DIR="$CONFIG_DIR/backups"
readonly JSON_CONFIG="$CONFIG_DIR/config.json"
readonly YAML_CONFIG="$CONFIG_DIR/config.yaml"
readonly KEY_PATHS_CONFIG="$CONFIG_DIR/key_paths.conf"
readonly TEST_RESULTS="$CONFIG_DIR/test_results.txt"

# Platform detection
CLIENT_OS=""
CLIENT_DISTRO=""
PKG_MANAGER=""

# Function to show ASCII banner
show_banner() {
    cat << 'EOF'

    ╔════════════════════════════════════════════════════════╗
    ║     _____ _____ _    _   __  __                       ║
    ║    / ____/ ____| |  | | |  \/  |                      ║
    ║   | (___| (___ | |__| | | \  / | __ _ _ __   __ _     ║
    ║    \___ \\___ \|  __  | | |\/| |/ _` | '_ \ / _` |    ║
    ║    ____) |___) | |  | | | |  | | (_| | | | | (_| |    ║
    ║   |_____/_____/|_|  |_| |_|  |_|\__,_|_| |_|\__, |    ║
    ║                                               __/ |    ║
    ║   🔐 Secure SSH Key & Connection Manager    |___/     ║
    ╚════════════════════════════════════════════════════════╝

EOF
    print_color "$CYAN" "                    Version $SCRIPT_VERSION"
    print_color "$MAGENTA" "                 Build: $BUILD_TIME"
    echo ""
}

# Trap for cleanup
trap cleanup EXIT INT TERM

cleanup() {
    local exit_code=$?
    if [ $exit_code -ne 0 ]; then
        write_log "ERROR" "Script exited with error code: $exit_code"
    fi
}

# Create directories
init_directories() {
    # Create main config directory
    mkdir -p "$CONFIG_DIR"
    
    # Create subdirectories
    for dir in "$SSH_DIR" "$LOG_DIR" "$BACKUP_DIR" "$CONFIG_DIR"; do
        if [ ! -d "$dir" ]; then
            mkdir -p "$dir"
            [ "$dir" = "$SSH_DIR" ] && chmod 700 "$dir"
            [ "$dir" = "$BACKUP_DIR" ] && chmod 700 "$dir"
        fi
    done
    
    # Load additional key paths if config exists (compatible with older Bash)
    if [ -f "$KEY_PATHS_CONFIG" ]; then
        ADDITIONAL_KEY_PATHS=()
        while IFS= read -r line; do
            ADDITIONAL_KEY_PATHS+=("$line")
        done < "$KEY_PATHS_CONFIG"
    fi
    
    # Create additional key directories if they don't exist (optional)
    for key_path in "${ADDITIONAL_KEY_PATHS[@]}"; do
        if [[ "$key_path" == *"iCloud"* ]] || [[ "$key_path" == *"Dropbox"* ]] || [[ "$key_path" == *"OneDrive"* ]]; then
            # Don't create cloud directories, they should exist if service is installed
            continue
        elif [ ! -d "$key_path" ] && [[ "$key_path" == *".ssh_shared"* ]]; then
            mkdir -p "$key_path"
            chmod 700 "$key_path"
        fi
    done
}

# Platform detection
detect_platform() {
    if [[ "$OSTYPE" == "darwin"* ]]; then
        CLIENT_OS="macos"
        CLIENT_DISTRO="darwin"
        PKG_MANAGER="brew"
    elif [[ "$OSTYPE" == "linux-gnu"* ]]; then
        CLIENT_OS="linux"
        if [ -f /etc/os-release ]; then
            . /etc/os-release
            CLIENT_DISTRO="${ID:-unknown}"
            case "$CLIENT_DISTRO" in
                ubuntu|debian) PKG_MANAGER="apt" ;;
                fedora|rhel|centos) PKG_MANAGER="yum" ;;
                arch) PKG_MANAGER="pacman" ;;
                *) PKG_MANAGER="unknown" ;;
            esac
        fi
    elif [[ -n "${WSL_DISTRO_NAME:-}" ]]; then
        CLIENT_OS="wsl"
        CLIENT_DISTRO="wsl"
        PKG_MANAGER="apt"
    else
        CLIENT_OS="unknown"
        CLIENT_DISTRO="unknown"
        PKG_MANAGER="unknown"
    fi
}

# Logging function - conflict-free
write_log() {
    local level=$1
    shift
    local message="$*"
    local timestamp=$(date '+%Y-%m-%d %H:%M:%S')
    echo "[$timestamp] [$level] $message" >> "$LOG_FILE"
    
    case $level in
        ERROR) print_color "$RED" "✗ $message" ;;
        SUCCESS) print_color "$GREEN" "✓ $message" ;;
        WARNING) print_color "$YELLOW" "⚠ $message" ;;
        INFO) print_color "$BLUE" "ℹ $message" ;;
        DEBUG) [ "${DEBUG:-0}" -eq 1 ] && print_color "$MAGENTA" "🔍 $message" ;;
        TEST) print_color "$CYAN" "🧪 $message" ;;
    esac
}

# Print colored output
print_color() {
    local color=$1
    local message=$2
    echo -e "${color}${message}${NC}"
}

# Check dependencies
check_dependencies() {
    local missing=()
    local deps=("ssh" "ssh-keygen" "ssh-copy-id" "ssh-keyscan" "ssh-add")
    
    for cmd in "${deps[@]}"; do
        if ! command -v "$cmd" &> /dev/null; then
            missing+=("$cmd")
        fi
    done
    
    if [ ${#missing[@]} -gt 0 ]; then
        print_color "$RED" "Missing required tools: ${missing[*]}"
        print_color "$YELLOW" "Would you like to install them? (y/n)"
        read -r response
        if [[ "$response" =~ ^[Yy]$ ]]; then
            install_dependencies "${missing[@]}"
        else
            print_color "$YELLOW" "⚠ Some features may not work without these tools"
            print_color "$CYAN" "Continuing anyway..."
            sleep 2
        fi
    fi
}

# Install dependencies
install_dependencies() {
    case "$PKG_MANAGER" in
        brew) brew install openssh ;;
        apt) sudo apt-get update && sudo apt-get install -y openssh-client ;;
        yum) sudo yum install -y openssh-clients ;;
        pacman) sudo pacman -S --noconfirm openssh ;;
        *) 
            print_color "$RED" "Cannot auto-install. Please install: openssh"
            exit 1
            ;;
    esac
}

# Input validation
validate_input() {
    local input=$1
    local type=$2
    
    case $type in
        hostname)
            [[ $input =~ ^[a-zA-Z0-9\.\-]+$ ]] || return 1 ;;
        username)
            [[ $input =~ ^[a-zA-Z0-9_\-]+$ ]] || return 1 ;;
        port)
            [[ $input =~ ^[0-9]+$ ]] && [ $input -ge 1 ] && [ $input -le 65535 ] || return 1 ;;
        shortcut)
            [[ $input =~ ^[a-zA-Z0-9_\-]+$ ]] || return 1 ;;
        *) return 1 ;;
    esac
    return 0
}

# Create backup
create_backup() {
    local backup_type=${1:-"manual"}
    local timestamp=$(date +%Y%m%d_%H%M%S)
    local backup_path="$BACKUP_DIR/backup_${backup_type}_${timestamp}"
    
    mkdir -p "$backup_path"
    
    # Copy important files if they exist
    for item in "$SSH_DIR" "$CONFIG_FILE" "$ALIAS_FILE" "$JSON_CONFIG" "$YAML_CONFIG"; do
        if [ -e "$item" ]; then
            cp -rp "$item" "$backup_path/" 2>/dev/null || true
        fi
    done
    
    # Create manifest
    cat > "$backup_path/manifest.txt" << EOF
Backup created: $(date)
Type: $backup_type
Version: $SCRIPT_VERSION
User: $USER
Host: $(hostname)
Platform: $CLIENT_OS/$CLIENT_DISTRO
EOF
    
    write_log "SUCCESS" "Backup created: $backup_path"
    
    # Clean old backups (older than 30 days)
    find "$BACKUP_DIR" -maxdepth 1 -type d -name "backup_*" -mtime +30 -exec rm -rf {} \; 2>/dev/null || true
    
    echo "$backup_path"
}

# Check SSH keys in all configured locations (fixed duplicates)
check_ssh_keys() {
    local keys=()
    local seen_keys=()
    
    # Check default SSH directory
    if [ -f "$SSH_DIR/id_ed25519" ]; then
        keys+=("ed25519:$SSH_DIR")
        seen_keys+=("$SSH_DIR/id_ed25519")
    fi
    if [ -f "$SSH_DIR/id_ecdsa" ]; then
        keys+=("ecdsa:$SSH_DIR")
        seen_keys+=("$SSH_DIR/id_ecdsa")
    fi
    if [ -f "$SSH_DIR/id_rsa" ]; then
        keys+=("rsa:$SSH_DIR")
        seen_keys+=("$SSH_DIR/id_rsa")
    fi
    
    # Check additional paths (avoid duplicates)
    for key_path in "${ADDITIONAL_KEY_PATHS[@]}"; do
        if [ -d "$key_path" ] && [ "$key_path" != "$SSH_DIR" ]; then
            # Check standard key types
            for keytype in ed25519 ecdsa rsa; do
                local keyfile="$key_path/id_$keytype"
                if [ -f "$keyfile" ]; then
                    # Check if we've already seen this file (might be symlinked)
                    local already_seen=false
                    for seen in "${seen_keys[@]}"; do
                        if [ "$(readlink -f "$keyfile" 2>/dev/null || echo "$keyfile")" = "$(readlink -f "$seen" 2>/dev/null || echo "$seen")" ]; then
                            already_seen=true
                            break
                        fi
                    done
                    
                    if [ "$already_seen" = false ]; then
                        keys+=("$keytype:$key_path")
                        seen_keys+=("$keyfile")
                    fi
                fi
            done
        fi
    done
    
    if [ ${#keys[@]} -eq 0 ]; then
        return 1
    fi
    
    # Remove duplicates and sort
    printf '%s\n' "${keys[@]}" | sort -u
    return 0
}

# Get full path to a key file
get_key_path() {
    local key_info=$1
    local key_type=$(echo "$key_info" | cut -d: -f1)
    local key_dir=$(echo "$key_info" | cut -d: -f2)
    local key_name=""
    
    if [[ "$key_type" == "custom" ]]; then
        key_name=$(echo "$key_info" | cut -d: -f3)
        echo "$key_dir/$key_name"
    else
        echo "$key_dir/id_$key_type"
    fi
}

# Multi-Machine Setup Wizard - Smart Auto-Detection Version
multi_machine_setup() {
    clear
    show_banner
    print_color "$YELLOW" "╔══════════════════════════════════════╗"
    print_color "$YELLOW" "║   🔄 Multi-Machine Setup Wizard     ║"
    print_color "$YELLOW" "╚══════════════════════════════════════╝"
    echo ""
    
    print_color "$CYAN" "Setting up SSH key sync across your devices..."
    echo ""
    
    # Step 1: Auto-detect or ask for sync location
    print_color "$BOLD" "Step 1: Checking Sync Location"
    echo "───────────────────────────────"
    
    # Check if already configured
    local sync_path=""
    if [ -f "$KEY_PATHS_CONFIG" ] && [ -s "$KEY_PATHS_CONFIG" ]; then
        sync_path=$(head -1 "$KEY_PATHS_CONFIG")
        print_color "$GREEN" "✓ Found existing sync configuration: $sync_path"
    else
        # Ask for sync location (simplified - only tested options)
        print_color "$CYAN" "Setting up cloud sync for your SSH keys..."
        
        # Default to iCloud for Mac users
        if [[ "$CLIENT_OS" == "macos" ]]; then
            sync_path="$HOME/Library/Mobile Documents/com~apple~CloudDocs/.ssh_keys"
            print_color "$GREEN" "✓ Using iCloud Drive (automatic sync across Apple devices)"
        else
            print_color "$YELLOW" "Non-Mac system detected. Enter sync path:"
            read -p "Path: " sync_path
            sync_path="${sync_path/#\~/$HOME}"
            print_color "$GREEN" "✓ Using: $sync_path"
        fi
    fi
    
    # Step 2: Auto-detect situation and take appropriate action
    echo ""
    print_color "$BOLD" "Step 2: Analyzing Your Setup"
    echo "───────────────────────────────"
    
    # Create sync directory if needed
    if [ ! -d "$sync_path" ]; then
        print_color "$BLUE" "Creating sync directory..."
        mkdir -p "$sync_path"
        chmod 700 "$sync_path"
    fi
    
    # Check what keys exist where (fixed parsing)
    local local_keys=()
    while IFS= read -r key_info; do
        if [[ "$key_info" == *":$SSH_DIR" ]]; then
            local_keys+=("$(echo "$key_info" | cut -d: -f1)")
        fi
    done < <(check_ssh_keys 2>/dev/null || true)
    
    local cloud_keys=()
    if [ -d "$sync_path" ]; then
        for keyfile in "$sync_path"/id_*; do
            if [ -f "$keyfile" ] && [[ ! "$keyfile" == *.pub ]]; then
                local keyname=$(basename "$keyfile" | sed 's/^id_//')
                cloud_keys+=("$keyname")
            fi
        done
    fi
    
    print_color "$CYAN" "Checking for SSH keys..."
    echo ""
    
    # SCENARIO 1: No keys anywhere - generate one
    if [ ${#local_keys[@]} -eq 0 ] && [ ${#cloud_keys[@]} -eq 0 ]; then
        print_color "$YELLOW" "📝 No SSH keys found on this machine or in cloud sync"
        print_color "$CYAN" "I'll generate a new SSH key for you"
        echo ""
        
        # Auto-generate Ed25519 key (best practice)
        print_color "$BLUE" "Generating secure Ed25519 key..."
        local email="${USER}@$(hostname)"
        ssh-keygen -t ed25519 -f "$SSH_DIR/id_ed25519" -N "" -C "$email" -q
        chmod 600 "$SSH_DIR/id_ed25519"
        print_color "$GREEN" "✓ Generated new SSH key"
        
        # Copy to cloud
        print_color "$BLUE" "Copying to cloud sync folder..."
        cp "$SSH_DIR/id_ed25519" "$sync_path/"
        cp "$SSH_DIR/id_ed25519.pub" "$sync_path/"
        print_color "$GREEN" "✓ Keys ready for multi-machine use!"
        
        auto_setup_complete "$sync_path" "new"
        
    # SCENARIO 2: Keys exist in cloud but not locally
    elif [ ${#local_keys[@]} -eq 0 ] && [ ${#cloud_keys[@]} -gt 0 ]; then
        print_color "$GREEN" "✓ Found SSH keys in cloud sync (from another machine)"
        print_color "$CYAN" "📥 Setting up this machine to use those keys"
        echo ""
        
        print_color "$BLUE" "Creating local symlinks to cloud keys..."
        for key in "${cloud_keys[@]}"; do
            ln -sf "$sync_path/id_$key" "$SSH_DIR/id_$key"
            [ -f "$sync_path/id_$key.pub" ] && ln -sf "$sync_path/id_$key.pub" "$SSH_DIR/id_$key.pub"
            print_color "$GREEN" "  ✓ Linked id_$key"
        done
        
        auto_setup_complete "$sync_path" "linked"
        
    # SCENARIO 3: Keys exist locally but not in cloud
    elif [ ${#local_keys[@]} -gt 0 ] && [ ${#cloud_keys[@]} -eq 0 ]; then
        print_color "$GREEN" "✓ Found local SSH keys"
        print_color "$CYAN" "📤 Setting up cloud sync for the first time"
        echo ""
        
        print_color "$BLUE" "Copying your keys to cloud sync..."
        for key in "${local_keys[@]}"; do
            cp "$SSH_DIR/id_$key" "$sync_path/"
            cp "$SSH_DIR/id_$key.pub" "$sync_path/"
            print_color "$GREEN" "  ✓ Copied id_$key"
        done
        
        print_color "$YELLOW" "\n🔄 Your keys are now in both locations"
        print_color "$CYAN" "Would you like to use cloud sync as primary? (recommended)"
        echo "  This creates symlinks so all machines use the same keys"
        read -p "Setup symlinks? (y/n) [y]: " use_symlinks
        use_symlinks=${use_symlinks:-y}
        
        if [[ $use_symlinks =~ ^[Yy]$ ]]; then
            for key in "${local_keys[@]}"; do
                mv "$SSH_DIR/id_$key" "$SSH_DIR/id_$key.backup"
                mv "$SSH_DIR/id_$key.pub" "$SSH_DIR/id_$key.pub.backup"
                ln -s "$sync_path/id_$key" "$SSH_DIR/id_$key"
                ln -s "$sync_path/id_$key.pub" "$SSH_DIR/id_$key.pub"
            done
            print_color "$GREEN" "✓ Symlinks created (originals backed up)"
        fi
        
        auto_setup_complete "$sync_path" "uploaded"
        
    # SCENARIO 4: Keys exist in both places
    else
        print_color "$YELLOW" "🔍 Found keys in both local and cloud locations"
        
        # Check if they're the same
        local same_keys=true
        for key in "${local_keys[@]}"; do
            if [ -f "$sync_path/id_$key" ]; then
                local local_sum=$(shasum -a 256 "$SSH_DIR/id_$key" 2>/dev/null | cut -d' ' -f1)
                local cloud_sum=$(shasum -a 256 "$sync_path/id_$key" 2>/dev/null | cut -d' ' -f1)
                if [ "$local_sum" != "$cloud_sum" ]; then
                    same_keys=false
                    break
                fi
            else
                same_keys=false
                break
            fi
        done
        
        if [ "$same_keys" = true ]; then
            print_color "$GREEN" "✓ Local and cloud keys are identical"
            
            # Check if already using symlinks
            if [ -L "$SSH_DIR/id_${local_keys[0]}" ]; then
                print_color "$GREEN" "✓ Already using cloud sync via symlinks"
                print_color "$CYAN" "\n✅ Everything is already set up correctly!"
            else
                print_color "$CYAN" "Would you like to switch to cloud sync? (recommended)"
                read -p "Create symlinks? (y/n) [y]: " create_links
                create_links=${create_links:-y}
                
                if [[ $create_links =~ ^[Yy]$ ]]; then
                    for key in "${local_keys[@]}"; do
                        mv "$SSH_DIR/id_$key" "$SSH_DIR/id_$key.backup"
                        mv "$SSH_DIR/id_$key.pub" "$SSH_DIR/id_$key.pub.backup"
                        ln -s "$sync_path/id_$key" "$SSH_DIR/id_$key"
                        ln -s "$sync_path/id_$key.pub" "$SSH_DIR/id_$key.pub"
                    done
                    print_color "$GREEN" "✓ Switched to cloud sync"
                fi
            fi
            
            auto_setup_complete "$sync_path" "synced"
            
        else
            # Different keys - need user decision
            print_color "$YELLOW" "⚠ Local and cloud keys are DIFFERENT"
            echo ""
            print_color "$CYAN" "This can happen if:"
            echo "  • You set up machines separately"
            echo "  • You have work vs personal keys"
            echo ""
            print_color "$BOLD" "What would you like to do?"
            echo "1) Use cloud keys (replace local with cloud)"
            echo "2) Use local keys (replace cloud with local)"
            echo "3) Keep both separately (advanced users only)"
            echo "4) Cancel"
            
            read -p "Choice [4]: " conflict_choice
            conflict_choice=${conflict_choice:-4}
            
            case $conflict_choice in
                1)
                    print_color "$BLUE" "Backing up local keys and using cloud keys..."
                    for key in "${local_keys[@]}"; do
                        mv "$SSH_DIR/id_$key" "$SSH_DIR/id_$key.local_backup"
                        mv "$SSH_DIR/id_$key.pub" "$SSH_DIR/id_$key.pub.local_backup"
                    done
                    for key in "${cloud_keys[@]}"; do
                        ln -s "$sync_path/id_$key" "$SSH_DIR/id_$key"
                        [ -f "$sync_path/id_$key.pub" ] && ln -s "$sync_path/id_$key.pub" "$SSH_DIR/id_$key.pub"
                    done
                    print_color "$GREEN" "✓ Now using cloud keys"
                    ;;
                2)
                    print_color "$BLUE" "Backing up cloud keys and using local keys..."
                    for key in "${cloud_keys[@]}"; do
                        mv "$sync_path/id_$key" "$sync_path/id_$key.cloud_backup"
                        [ -f "$sync_path/id_$key.pub" ] && mv "$sync_path/id_$key.pub" "$sync_path/id_$key.pub.cloud_backup"
                    done
                    for key in "${local_keys[@]}"; do
                        cp "$SSH_DIR/id_$key" "$sync_path/"
                        cp "$SSH_DIR/id_$key.pub" "$sync_path/"
                    done
                    print_color "$GREEN" "✓ Cloud now has your local keys"
                    ;;
                3)
                    print_color "$YELLOW" "Keeping both sets of keys separate"
                    print_color "$CYAN" "Local keys remain in: $SSH_DIR"
                    print_color "$CYAN" "Cloud keys remain in: $sync_path"
                    ;;
                4)
                    print_color "$YELLOW" "Setup cancelled"
                    return
                    ;;
            esac
        fi
    fi
    
}

# Helper function to complete auto setup
auto_setup_complete() {
    local sync_path=$1
    local setup_type=$2
    
    # Save sync path configuration
    if ! grep -q "$sync_path" "$KEY_PATHS_CONFIG" 2>/dev/null; then
        echo "$sync_path" >> "$KEY_PATHS_CONFIG"
    fi
    
    # Update ADDITIONAL_KEY_PATHS array
    ADDITIONAL_KEY_PATHS=("$sync_path" "${ADDITIONAL_KEY_PATHS[@]}")
    
    # Summary based on setup type
    echo ""
    print_color "$GREEN" "╔══════════════════════════════════════╗"
    print_color "$GREEN" "║    ✅ Setup Complete!                ║"
    print_color "$GREEN" "╚══════════════════════════════════════╝"
    echo ""
    
    case $setup_type in
        new)
            print_color "$CYAN" "✓ Generated new SSH key"
            print_color "$CYAN" "✓ Keys synced to iCloud"
            print_color "$YELLOW" "\nNext: On other Macs, run this script and choose"
            print_color "$YELLOW" "      Multi-Machine Setup - it will find these keys!"
            ;;
        linked)
            print_color "$CYAN" "✓ Connected to existing cloud keys"
            print_color "$CYAN" "✓ This machine now uses the same keys as your other devices"
            ;;
        uploaded)
            print_color "$CYAN" "✓ Your existing keys are now in cloud sync"
            print_color "$CYAN" "✓ Other devices can now use these keys"
            ;;
        synced)
            print_color "$CYAN" "✓ Already synced and configured correctly"
            ;;
    esac
    
    print_color "$BOLD" "Your sync folder: $sync_path"
}

# Setup primary machine (source of keys) - SAFE VERSION
setup_primary_machine() {
    local sync_path=$1
    
    print_color "$BLUE" "\n🔧 Setting up PRIMARY machine..."
    
    # Backup current keys
    create_backup "before_multi_machine_setup"
    
    # COPY (not move) existing keys to sync folder
    local copied_count=0
    local keys_to_process=()
    
    # First, copy all keys to sync location
    for keytype in ed25519 ecdsa rsa; do
        if [ -f "$SSH_DIR/id_$keytype" ]; then
            print_color "$BLUE" "Copying id_$keytype to sync folder..."
            cp "$SSH_DIR/id_$keytype" "$sync_path/"
            cp "$SSH_DIR/id_$keytype.pub" "$sync_path/"
            keys_to_process+=("id_$keytype")
            ((copied_count++))
        fi
    done
    
    # Copy any custom named keys
    for keyfile in "$SSH_DIR"/id_*; do
        if [ -f "$keyfile" ] && [[ ! "$keyfile" == *.pub ]] && [[ ! -L "$keyfile" ]]; then
            local basename=$(basename "$keyfile")
            if [ ! -f "$sync_path/$basename" ]; then
                print_color "$BLUE" "Copying $basename to sync folder..."
                cp "$keyfile" "$sync_path/"
                [ -f "$keyfile.pub" ] && cp "$keyfile.pub" "$sync_path/"
                keys_to_process+=("$basename")
                ((copied_count++))
            fi
        fi
    done
    
    if [ $copied_count -gt 0 ]; then
        print_color "$GREEN" "✓ Copied $copied_count key(s) to sync folder"
        
        # Verify the copies worked
        echo ""
        print_color "$YELLOW" "Verifying synced keys..."
        local all_valid=true
        for key in "${keys_to_process[@]}"; do
            if [ -f "$sync_path/$key" ]; then
                print_color "$GREEN" "  ✓ $key verified in sync folder"
            else
                print_color "$RED" "  ✗ $key failed to sync"
                all_valid=false
            fi
        done
        
        if [ "$all_valid" = true ]; then
            echo ""
            print_color "$YELLOW" "🔄 Keys are now in both locations:"
            print_color "$CYAN" "  • Local: ~/.ssh/ (original)"
            print_color "$CYAN" "  • Cloud: $sync_path (backup)"
            echo ""
            print_color "$BOLD" "Choose next action:"
            echo "1) Keep both copies (safest)"
            echo "2) Replace local with symlinks (recommended after testing)"
            echo "3) Remove local copies (not recommended)"
            read -p "Choice [1]: " action_choice
            action_choice=${action_choice:-1}
            
            case $action_choice in
                2)
                    print_color "$BLUE" "Creating symlinks..."
                    for key in "${keys_to_process[@]}"; do
                        # Backup and remove original
                        mv "$SSH_DIR/$key" "$SSH_DIR/$key.backup"
                        [ -f "$SSH_DIR/$key.pub" ] && mv "$SSH_DIR/$key.pub" "$SSH_DIR/$key.pub.backup"
                        
                        # Create symlinks
                        ln -s "$sync_path/$key" "$SSH_DIR/$key"
                        [ -f "$sync_path/$key.pub" ] && ln -s "$sync_path/$key.pub" "$SSH_DIR/$key.pub"
                        
                        print_color "$GREEN" "  ✓ Symlinked $key"
                    done
                    print_color "$CYAN" "Note: Original keys backed up as .backup files"
                    ;;
                3)
                    print_color "$YELLOW" "⚠ Are you SURE? This will delete local copies! (yes/no): "
                    read confirm
                    if [ "$confirm" = "yes" ]; then
                        for key in "${keys_to_process[@]}"; do
                            rm -f "$SSH_DIR/$key" "$SSH_DIR/$key.pub"
                            # Create symlinks
                            ln -s "$sync_path/$key" "$SSH_DIR/$key"
                            [ -f "$sync_path/$key.pub" ] && ln -s "$sync_path/$key.pub" "$SSH_DIR/$key.pub"
                        done
                        print_color "$YELLOW" "Local keys removed, symlinks created"
                    else
                        print_color "$GREEN" "Keeping both copies"
                    fi
                    ;;
                *)
                    print_color "$GREEN" "✓ Keeping both copies (safest option)"
                    print_color "$CYAN" "You can manually test the synced keys first"
                    ;;
            esac
        else
            print_color "$RED" "Sync verification failed. Keeping original keys in place."
            write_log "ERROR" "Failed to verify synced keys"
        fi
    else
        print_color "$YELLOW" "No keys found to sync"
    fi
}

# Setup secondary machine (uses synced keys)
setup_secondary_machine() {
    local sync_path=$1
    
    print_color "$BLUE" "\n🔧 Setting up SECONDARY machine..."
    
    # Check if sync folder has keys
    local key_count=$(find "$sync_path" -name "id_*" -not -name "*.pub" 2>/dev/null | wc -l)
    
    if [ $key_count -eq 0 ]; then
        print_color "$YELLOW" "⚠ No keys found in sync folder yet"
        print_color "$YELLOW" "Make sure PRIMARY machine has been set up first"
        return
    fi
    
    print_color "$GREEN" "✓ Found $key_count key(s) in sync folder"
    
    # List available keys
    echo ""
    print_color "$CYAN" "Available keys:"
    for keyfile in "$sync_path"/id_*; do
        if [ -f "$keyfile" ] && [[ ! "$keyfile" == *.pub ]]; then
            local basename=$(basename "$keyfile")
            local fingerprint=""
            if [ -f "$keyfile.pub" ]; then
                fingerprint=$(ssh-keygen -lf "$keyfile.pub" 2>/dev/null | awk '{print $2}')
            fi
            echo "  • $basename ${fingerprint:+(${fingerprint:0:20}...)}"
        fi
    done
}

# Merge existing keys with sync folder
merge_keys_with_sync() {
    local sync_path=$1
    
    print_color "$BLUE" "\n🔧 Merging keys with sync folder..."
    
    # Copy local keys to sync folder if they don't exist there
    local merged_count=0
    for keytype in ed25519 ecdsa rsa; do
        if [ -f "$SSH_DIR/id_$keytype" ] && [ ! -f "$sync_path/id_$keytype" ]; then
            print_color "$BLUE" "Copying id_$keytype to sync folder..."
            cp "$SSH_DIR/id_$keytype" "$sync_path/"
            cp "$SSH_DIR/id_$keytype.pub" "$sync_path/"
            ((merged_count++))
        elif [ -f "$SSH_DIR/id_$keytype" ] && [ -f "$sync_path/id_$keytype" ]; then
            print_color "$YELLOW" "⚠ id_$keytype exists in both locations"
            echo "  Local: $(ssh-keygen -lf "$SSH_DIR/id_$keytype.pub" 2>/dev/null | awk '{print $2}')"
            echo "  Sync:  $(ssh-keygen -lf "$sync_path/id_$keytype.pub" 2>/dev/null | awk '{print $2}')"
            read -p "  Keep (l)ocal, (s)ync, or (b)oth? " keep_choice
            case $keep_choice in
                l)
                    cp "$SSH_DIR/id_$keytype" "$sync_path/id_$keytype.local"
                    cp "$SSH_DIR/id_$keytype.pub" "$sync_path/id_$keytype.local.pub"
                    ;;
                s)
                    # Keep sync version
                    ;;
                b)
                    cp "$SSH_DIR/id_$keytype" "$sync_path/id_$keytype.$(hostname)"
                    cp "$SSH_DIR/id_$keytype.pub" "$sync_path/id_$keytype.$(hostname).pub"
                    ;;
            esac
        fi
    done
    
    print_color "$GREEN" "✓ Merge complete ($merged_count new keys added)"
}

# Generate SSH key with user-friendly interface
generate_ssh_key() {
    clear
    show_banner
    print_color "$YELLOW" "╔══════════════════════════════════════╗"
    print_color "$YELLOW" "║      🔑 SSH Key Generation          ║"
    print_color "$YELLOW" "╚══════════════════════════════════════╝"
    echo ""
    
    # Check existing keys in all locations
    local existing_keys=($(check_ssh_keys 2>/dev/null)) || true
    if [ ${#existing_keys[@]} -gt 0 ]; then
        print_color "$GREEN" "📌 Found existing keys:"
        for key in "${existing_keys[@]}"; do
            local key_type=$(echo "$key" | cut -d: -f1)
            local key_dir=$(echo "$key" | cut -d: -f2)
            echo "  • $key_type in $key_dir"
        done
        print_color "$YELLOW" "Generate a new key? (y/n): "
        read -r response
        [[ ! $response =~ ^[Yy]$ ]] && return
        create_backup "before_keygen"
    fi
    
    # Ask where to save the key
    echo ""
    print_color "$CYAN" "Where to save the key:"
    echo "1) Default location (~/.ssh)"
    local i=2
    for path in "${ADDITIONAL_KEY_PATHS[@]}"; do
        if [ -d "$path" ] || [[ "$path" == *"iCloud"* ]] || [[ "$path" == *"Dropbox"* ]]; then
            echo "$i) $path"
            ((i++))
        fi
    done
    echo "$i) Custom location"
    read -p "Choice [1]: " location_choice
    location_choice=${location_choice:-1}
    
    local key_dir="$SSH_DIR"
    if [ "$location_choice" != "1" ]; then
        if [ "$location_choice" = "$i" ]; then
            read -p "Enter custom path: " key_dir
            key_dir="${key_dir/#\~/$HOME}"
            mkdir -p "$key_dir"
            chmod 700 "$key_dir"
        else
            local idx=$((location_choice-2))
            key_dir="${ADDITIONAL_KEY_PATHS[$idx]}"
            if [ ! -d "$key_dir" ]; then
                mkdir -p "$key_dir"
                chmod 700 "$key_dir"
            fi
        fi
    fi
    
    # Simple key type selection
    echo ""
    print_color "$CYAN" "Select key type:"
    echo "  1) Ed25519 (Recommended - Fast & Secure)"
    echo "  2) ECDSA (Good compatibility)"
    echo "  3) RSA 4096 (Legacy systems)"
    echo ""
    read -p "Choice [1]: " key_choice
    key_choice=${key_choice:-1}
    
    # Email/comment
    read -p "Email/comment [$USER@$(hostname)]: " email
    email=${email:-"$USER@$(hostname)"}
    
    # Passphrase handling
    echo ""
    print_color "$YELLOW" "🔒 Security Options:"
    echo "  1) No passphrase (convenient)"
    echo "  2) With passphrase (secure)"
    read -p "Choice [1]: " pass_choice
    pass_choice=${pass_choice:-1}
    
    local passphrase=""
    if [ "$pass_choice" = "2" ]; then
        while true; do
            read -s -p "Enter passphrase: " passphrase
            echo
            read -s -p "Confirm passphrase: " passphrase2
            echo
            [ "$passphrase" = "$passphrase2" ] && break
            print_color "$RED" "Passphrases don't match. Try again."
        done
    fi
    
    # Generate key with custom path support
    local key_file key_type
    case $key_choice in
        1) key_file="$key_dir/id_ed25519"; key_type="ed25519" ;;
        2) key_file="$key_dir/id_ecdsa"; key_type="ecdsa" ;;
        3) key_file="$key_dir/id_rsa"; key_type="rsa" ;;
        *) key_file="$key_dir/id_ed25519"; key_type="ed25519" ;;
    esac
    
    echo ""
    print_color "$BLUE" "Generating $key_type key..."
    
    case $key_type in
        ed25519) ssh-keygen -t ed25519 -C "$email" -f "$key_file" -N "$passphrase" ;;
        ecdsa) ssh-keygen -t ecdsa -b 521 -C "$email" -f "$key_file" -N "$passphrase" ;;
        rsa) ssh-keygen -t rsa -b 4096 -C "$email" -f "$key_file" -N "$passphrase" ;;
    esac
    
    if [ $? -eq 0 ]; then
        chmod 600 "$key_file"
        chmod 644 "${key_file}.pub"
        
        echo ""
        print_color "$GREEN" "╔══════════════════════════════════════╗"
        print_color "$GREEN" "║    ✅ Key Generated Successfully!    ║"
        print_color "$GREEN" "╚══════════════════════════════════════╝"
        print_color "$CYAN" "Private key: $key_file"
        print_color "$CYAN" "Public key: ${key_file}.pub"
        
        # Setup SSH agent if passphrase was set
        if [ ! -z "$passphrase" ]; then
            setup_ssh_agent "$key_file"
        fi
        
        write_log "SUCCESS" "Generated $key_type key"
    else
        print_color "$RED" "Failed to generate key"
        write_log "ERROR" "Failed to generate $key_type key"
    fi
}

# Setup SSH agent
setup_ssh_agent() {
    local key_file=${1:-""}
    
    echo ""
    print_color "$YELLOW" "🔐 Setting up SSH Agent..."
    
    # Start agent if needed
    if [ -z "${SSH_AUTH_SOCK:-}" ]; then
        eval "$(ssh-agent -s)" > /dev/null
    fi
    
    if [ -n "$key_file" ] && [ -f "$key_file" ]; then
        # Platform-specific handling
        if [[ "$CLIENT_OS" == "macos" ]]; then
            # macOS keychain integration
            ssh-add --apple-use-keychain "$key_file" 2>/dev/null || \
            ssh-add -K "$key_file" 2>/dev/null || \
            ssh-add "$key_file"
            
            # Update SSH config for keychain
            if ! grep -q "UseKeychain" "$SSH_DIR/config" 2>/dev/null; then
                cat >> "$SSH_DIR/config" << EOF

# SSH Manager - macOS Keychain Integration
Host *
    AddKeysToAgent yes
    UseKeychain yes
    IdentityFile $key_file
EOF
            fi
            print_color "$GREEN" "✓ Added to macOS Keychain"
        else
            # Linux/WSL
            ssh-add "$key_file"
            print_color "$GREEN" "✓ Added to SSH agent"
        fi
    fi
}

# Manage known_hosts with ssh-keyscan (with error handling)
manage_known_hosts() {
    local host=$1
    local port=${2:-22}
    
    print_color "$BLUE" "📡 Scanning host keys for $host..."
    
    # Backup existing known_hosts
    if [ -f "$SSH_DIR/known_hosts" ]; then
        cp "$SSH_DIR/known_hosts" "$SSH_DIR/known_hosts.backup"
    fi
    
    # Remove old entries
    ssh-keygen -R "$host" 2>/dev/null || true
    [ "$port" != "22" ] && ssh-keygen -R "[$host]:$port" 2>/dev/null || true
    
    # Test if host is reachable first
    if ! nc -z -w 5 "$host" "$port" 2>/dev/null; then
        print_color "$YELLOW" "⚠ Cannot reach $host:$port"
        print_color "$CYAN" "Proceeding anyway (host key will be added on first connect)"
        return 0
    fi
    
    # Scan and add new keys
    local scan_output=""
    if [ "$port" = "22" ]; then
        scan_output=$(ssh-keyscan -T 5 -H "$host" 2>/dev/null)
    else
        scan_output=$(ssh-keyscan -T 5 -H -p "$port" "$host" 2>/dev/null)
    fi
    
    if [ -n "$scan_output" ]; then
        echo "$scan_output" >> "$SSH_DIR/known_hosts"
        print_color "$GREEN" "✓ Host keys updated"
    else
        print_color "$YELLOW" "⚠ Could not scan host keys (will be added on first connect)"
    fi
}

# Setup server with enhanced error handling
setup_server() {
    clear
    show_banner
    print_color "$YELLOW" "╔══════════════════════════════════════╗"
    print_color "$YELLOW" "║      🖥️  Server Setup Wizard        ║"
    print_color "$YELLOW" "╚══════════════════════════════════════╝"
    echo ""
    
    # Check for keys with error handling
    local keys=()
    if ! keys=($(check_ssh_keys 2>/dev/null)); then
        write_log "ERROR" "No SSH keys found for server setup"
        print_color "$RED" "No SSH keys found!"
        print_color "$YELLOW" "Generate one first (Option 1)"
        return 1
    fi
    
    print_color "$GREEN" "Available keys: ${keys[*]}"
    echo ""
    
    # Get server details
    read -p "Server IP/hostname: " server_ip
    validate_input "$server_ip" "hostname" || { print_color "$RED" "Invalid hostname"; return 1; }
    
    # Try to resolve the hostname
    print_color "$BLUE" "Checking if $server_ip is reachable..."
    local original_hostname="$server_ip"
    
    if ! ping -c 1 -W 2 "$server_ip" &>/dev/null && ! host "$server_ip" &>/dev/null; then
        print_color "$YELLOW" "⚠ Cannot resolve hostname '$server_ip'"
        print_color "$CYAN" "This might be because:"
        echo "  • It's a local hostname not in DNS"
        echo "  • You need to add it to /etc/hosts"
        echo "  • It should be '$server_ip.local' (for Bonjour/mDNS)"
        echo "  • The server is currently offline"
        echo ""
        
        # Offer to use IP address instead
        print_color "$CYAN" "Would you like to:"
        echo "1) Enter the IP address for '$server_ip'"
        echo "2) Try '$server_ip.local' (Bonjour/mDNS)"
        echo "3) Continue with hostname anyway"
        echo "4) Cancel setup"
        
        read -p "Choice [1]: " resolution_choice
        resolution_choice=${resolution_choice:-1}
        
        case $resolution_choice in
            1)
                read -p "Enter IP address for '$original_hostname': " ip_address
                if [[ ! $ip_address =~ ^[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}\.[0-9]{1,3}$ ]]; then
                    print_color "$RED" "Invalid IP address format"
                    return 1
                fi
                
                print_color "$BLUE" "Checking if $ip_address is reachable..."
                if ping -c 1 -W 2 "$ip_address" &>/dev/null; then
                    print_color "$GREEN" "✓ IP address is reachable"
                    server_ip="$ip_address"
                    
                    # Offer to save this mapping
                    print_color "$CYAN" "Would you like to save '$original_hostname' → '$ip_address' to /etc/hosts? (requires sudo)"
                    read -p "(y/n): " save_hosts
                    if [[ $save_hosts =~ ^[Yy]$ ]]; then
                        echo "$ip_address $original_hostname" | sudo tee -a /etc/hosts >/dev/null
                        print_color "$GREEN" "✓ Added to /etc/hosts"
                    fi
                else
                    print_color "$YELLOW" "⚠ Cannot ping $ip_address - server may be blocking ICMP or offline"
                    read -p "Continue anyway? (y/n): " continue_anyway
                    if [[ ! $continue_anyway =~ ^[Yy]$ ]]; then
                        return 1
                    fi
                    server_ip="$ip_address"
                fi
                ;;
                
            2)
                local bonjour_name="${original_hostname}.local"
                print_color "$BLUE" "Checking if $bonjour_name is reachable..."
                if ping -c 1 -W 2 "$bonjour_name" &>/dev/null; then
                    print_color "$GREEN" "✓ Found via Bonjour/mDNS"
                    server_ip="$bonjour_name"
                else
                    print_color "$RED" "Cannot resolve $bonjour_name"
                    return 1
                fi
                ;;
                
            3)
                print_color "$YELLOW" "Continuing with hostname '$server_ip' (may fail)"
                ;;
                
            4)
                print_color "$YELLOW" "Setup cancelled"
                return 1
                ;;
                
            *)
                print_color "$RED" "Invalid choice"
                return 1
                ;;
        esac
    else
        print_color "$GREEN" "✓ Host is reachable"
    fi
    
    read -p "Username: " username
    validate_input "$username" "username" || { print_color "$RED" "Invalid username"; return 1; }
    
    read -p "Port [22]: " port
    port=${port:-22}
    validate_input "$port" "port" || { print_color "$RED" "Invalid port"; return 1; }
    
    echo ""
    print_color "$BLUE" "🔄 Setting up $username@$server_ip:$port..."
    
    # Backup before changes
    create_backup "before_server_setup"
    
    # Update known_hosts
    manage_known_hosts "$server_ip" "$port"
    
    # Select and copy key
    local key_to_copy=""
    if [ ${#keys[@]} -eq 1 ]; then
        # Parse the key info to get the actual path
        local key_info="${keys[0]}"
        local key_type=$(echo "$key_info" | cut -d: -f1)
        local key_dir=$(echo "$key_info" | cut -d: -f2)
        key_to_copy="$key_dir/id_${key_type}.pub"
    else
        echo "Select key to copy:"
        local i=1
        for key in "${keys[@]}"; do
            echo "  $i) $key"
            ((i++))
        done
        read -p "Choice: " key_choice
        
        # Parse the selected key info to get the actual path
        local selected_key="${keys[$((key_choice-1))]}"
        local key_type=$(echo "$selected_key" | cut -d: -f1)
        local key_dir=$(echo "$selected_key" | cut -d: -f2)
        key_to_copy="$key_dir/id_${key_type}.pub"
    fi
    
    # Verify key exists before trying to copy
    if [ ! -f "$key_to_copy" ]; then
        print_color "$RED" "Error: Key file not found: $key_to_copy"
        write_log "ERROR" "Key file not found: $key_to_copy"
        return 1
    fi
    
    # Copy key (this will prompt for password)
    echo ""
    print_color "$BLUE" "📤 Copying SSH key to server..."
    print_color "$CYAN" "Using key: $key_to_copy"
    print_color "$YELLOW" "You'll be prompted for the password for $username@$server_ip"
    echo ""
    
    if ssh-copy-id -i "$key_to_copy" -p "$port" "$username@$server_ip"; then
        print_color "$GREEN" "✓ Key copied successfully!"
        
        # Test connection
        echo ""
        print_color "$BLUE" "🧪 Testing connection..."
        if ssh -o PasswordAuthentication=no -o BatchMode=yes -p "$port" "$username@$server_ip" "echo 'Connected!'" 2>/dev/null; then
            print_color "$GREEN" "✅ SSH key authentication working!"
            
            # Offer fail2ban setup
            echo ""
            print_color "$YELLOW" "Install fail2ban for security? (y/n): "
            read -r response
            if [[ $response =~ ^[Yy]$ ]]; then
                setup_fail2ban "$username" "$server_ip" "$port"
            fi
            
            # Create shortcut
            echo ""
            print_color "$YELLOW" "Would you like to create a shortcut for quick access?"
            read -p "Create shortcut? (y/n) [y]: " create_shortcut
            create_shortcut=${create_shortcut:-y}
            if [[ $create_shortcut =~ ^[Yy]$ ]]; then
                read -p "Enter shortcut name: " shortcut_name
                if [ -n "$shortcut_name" ] && validate_input "$shortcut_name" "shortcut"; then
                    # Confirm shortcut name
                    echo ""
                    print_color "$YELLOW" "🔍 Confirm Shortcut Name:"
                    print_color "$CYAN" "Shortcut name: '$shortcut_name'"
                    print_color "$CYAN" "This will be accessible as: 'ssh $shortcut_name'"
                    echo ""
                    read -p "Save this shortcut? (y/n) [y]: " confirm_save
                    confirm_save=${confirm_save:-y}
                    if [[ $confirm_save =~ ^[Yy]$ ]]; then
                        save_shortcut "$shortcut_name" "$username" "$server_ip" "$port"
                    fi
                fi
            fi
            
            write_log "SUCCESS" "Server setup complete: $username@$server_ip"
        else
            print_color "$YELLOW" "⚠ Key auth test failed. Check server SSH config."
            write_log "WARNING" "Key auth test failed for $username@$server_ip"
        fi
    else
        print_color "$RED" "Failed to copy key"
        write_log "ERROR" "Failed to copy key to $username@$server_ip"
    fi
}

# Setup fail2ban
setup_fail2ban() {
    local user=$1
    local host=$2
    local port=$3
    
    print_color "$YELLOW" "🛡️ Installing fail2ban..."
    
    # Remote setup script
    local setup_script='
#!/bin/bash
if [ -f /etc/os-release ]; then
    . /etc/os-release
    OS_ID="${ID:-unknown}"
fi

install_fail2ban() {
    case "$OS_ID" in
        ubuntu|debian) sudo apt-get update && sudo apt-get install -y fail2ban ;;
        fedora|rhel|centos) sudo yum install -y epel-release && sudo yum install -y fail2ban ;;
        *) echo "Manual installation required"; return 1 ;;
    esac
}

if ! command -v fail2ban-client &> /dev/null; then
    echo "Installing fail2ban..."
    install_fail2ban
fi

# Configure
if [ ! -f /etc/fail2ban/jail.local ]; then
    sudo tee /etc/fail2ban/jail.local > /dev/null << "EOF"
[DEFAULT]
bantime = 3600
findtime = 600
maxretry = 5
ignoreip = 127.0.0.1/8 ::1

[sshd]
enabled = true
port = ssh
filter = sshd
logpath = /var/log/auth.log
maxretry = 3
EOF
fi

sudo systemctl enable fail2ban 2>/dev/null
sudo systemctl restart fail2ban 2>/dev/null || sudo service fail2ban restart 2>/dev/null
echo "✓ Fail2ban configured"
'
    
    if ssh -p "$port" "$user@$host" "$setup_script"; then
        print_color "$GREEN" "✓ Fail2ban installed and configured"
    else
        print_color "$YELLOW" "⚠ Fail2ban setup incomplete"
    fi
}

# Save shortcut
save_shortcut() {
    local name=$1
    local user=$2
    local host=$3
    local port=$4
    
    # Remove old entry if exists
    if [ -f "$CONFIG_FILE" ]; then
        grep -v "^$name|" "$CONFIG_FILE" > "$CONFIG_FILE.tmp" 2>/dev/null && mv "$CONFIG_FILE.tmp" "$CONFIG_FILE"
    fi
    if [ -f "$ALIAS_FILE" ]; then
        grep -v "alias ssh-$name=" "$ALIAS_FILE" > "$ALIAS_FILE.tmp" 2>/dev/null && mv "$ALIAS_FILE.tmp" "$ALIAS_FILE"
    fi
    
    # Add new entry
    echo "$name|$user|$host|$port" >> "$CONFIG_FILE"
    echo "alias ssh-$name='ssh -p $port $user@$host'" >> "$ALIAS_FILE"
    
    # Update SSH config
    if [ ! -f "$SSH_DIR/config" ]; then
        touch "$SSH_DIR/config"
        chmod 600 "$SSH_DIR/config"
    fi
    
    if ! grep -q "Host $name" "$SSH_DIR/config" 2>/dev/null; then
        cat >> "$SSH_DIR/config" << EOF

Host $name
    HostName $host
    User $user
    Port $port
EOF
    fi
    
    echo ""
    print_color "$GREEN" "╔══════════════════════════════════════╗"
    print_color "$GREEN" "║  ✅ Shortcut Successfully Created!  ║"
    print_color "$GREEN" "╚══════════════════════════════════════╝"
    echo ""
    print_color "$CYAN" "Shortcut Name: $name"
    print_color "$CYAN" "Connection: $user@$host:$port"
    echo ""
    print_color "$BOLD" "You can now connect using:"
    print_color "$GREEN" "  ssh $name"
    echo ""
    write_log "SUCCESS" "Created shortcut: $name"
}

# List shortcuts with nice formatting
list_shortcuts() {
    clear
    show_banner
    print_color "$YELLOW" "╔══════════════════════════════════════╗"
    print_color "$YELLOW" "║      📋 SSH Shortcuts               ║"
    print_color "$YELLOW" "╚══════════════════════════════════════╝"
    echo ""
    
    if [ ! -f "$CONFIG_FILE" ] || [ ! -s "$CONFIG_FILE" ]; then
        print_color "$YELLOW" "No shortcuts configured yet."
        return
    fi
    
    print_color "$CYAN" "Your shortcuts:"
    echo ""
    printf "${BOLD}%-15s %-20s %-25s %s${NC}\n" "Shortcut" "User" "Host" "Port"
    echo "────────────────────────────────────────────────────────────"
    
    while IFS='|' read -r name user host port; do
        printf "%-15s %-20s %-25s %s\n" "$name" "$user" "$host" "$port"
    done < "$CONFIG_FILE"
    
    echo ""
    print_color "$GREEN" "Usage: ssh <shortcut-name>"
}

# Export/Import configurations
manage_configs() {
    clear
    show_banner
    print_color "$YELLOW" "╔══════════════════════════════════════╗"
    print_color "$YELLOW" "║    📦 Export/Import Config          ║"
    print_color "$YELLOW" "╚══════════════════════════════════════╝"
    echo ""
    
    echo "1) Export to JSON"
    echo "2) Export to YAML"
    echo "3) Import from file"
    echo "4) Back"
    read -p "Choice: " choice
    
    case $choice in
        1) export_json ;;
        2) export_yaml ;;
        3) import_config ;;
        4) return ;;
    esac
}

# Export to JSON
export_json() {
    local json='{"version":"'$SCRIPT_VERSION'","shortcuts":['
    local first=true
    
    if [ -f "$CONFIG_FILE" ]; then
        while IFS='|' read -r name user host port; do
            [ "$first" = false ] && json+=','
            json+='{"name":"'$name'","user":"'$user'","host":"'$host'","port":'$port'}'
            first=false
        done < "$CONFIG_FILE"
    fi
    json+=']}'
    
    echo "$json" > "$JSON_CONFIG"
    print_color "$GREEN" "✓ Exported to: $JSON_CONFIG"
}

# Export to YAML
export_yaml() {
    cat > "$YAML_CONFIG" << EOF
version: $SCRIPT_VERSION
build: $BUILD_TIME
shortcuts:
EOF
    
    if [ -f "$CONFIG_FILE" ]; then
        while IFS='|' read -r name user host port; do
            cat >> "$YAML_CONFIG" << EOF
  - name: $name
    user: $user
    host: $host
    port: $port
EOF
        done < "$CONFIG_FILE"
    fi
    
    print_color "$GREEN" "✓ Exported to: $YAML_CONFIG"
}

# Import configuration
import_config() {
    echo "Import from:"
    echo "1) JSON file"
    echo "2) YAML file"
    echo "3) CSV file"
    read -p "Choice: " import_choice
    
    case $import_choice in
        1)
            if [ -f "$JSON_CONFIG" ]; then
                # Basic JSON parsing
                grep -o '"name":"[^"]*","user":"[^"]*","host":"[^"]*","port":[0-9]*' "$JSON_CONFIG" | \
                    sed 's/"name":"\([^"]*\)","user":"\([^"]*\)","host":"\([^"]*\)","port":\([0-9]*\)/\1|\2|\3|\4/' > "$CONFIG_FILE"
                print_color "$GREEN" "✓ Imported from JSON"
            else
                print_color "$RED" "JSON file not found"
            fi
            ;;
        2)
            if [ -f "$YAML_CONFIG" ]; then
                # Basic YAML parsing
                awk '/^  - name:/{name=$3} /^    user:/{user=$2} /^    host:/{host=$2} /^    port:/{print name"|"user"|"host"|"$2}' "$YAML_CONFIG" > "$CONFIG_FILE"
                print_color "$GREEN" "✓ Imported from YAML"
            else
                print_color "$RED" "YAML file not found"
            fi
            ;;
        3)
            read -p "CSV file path: " csv_file
            if [ -f "$csv_file" ]; then
                tr ',' '|' < "$csv_file" > "$CONFIG_FILE"
                print_color "$GREEN" "✓ Imported from CSV"
            else
                print_color "$RED" "CSV file not found"
            fi
            ;;
    esac
    
    # Regenerate aliases
    > "$ALIAS_FILE"
    while IFS='|' read -r name user host port; do
        echo "alias ssh-$name='ssh -p $port $user@$host'" >> "$ALIAS_FILE"
    done < "$CONFIG_FILE"
}

# Revert Cloud Sync - Remove symlinks and restore local keys
revert_cloud_sync() {
    clear
    show_banner
    print_color "$YELLOW" "╔══════════════════════════════════════╗"
    print_color "$YELLOW" "║    🔙 Revert Cloud Sync              ║"
    print_color "$YELLOW" "╚══════════════════════════════════════╝"
    echo ""
    
    print_color "$CYAN" "This will remove cloud sync and restore local keys"
    echo ""
    
    # Check for symlinks in SSH directory
    local found_symlinks=false
    local symlinked_keys=()
    
    for keyfile in "$SSH_DIR"/id_*; do
        if [ -L "$keyfile" ]; then
            found_symlinks=true
            symlinked_keys+=("$(basename "$keyfile")")
        fi
    done
    
    if [ "$found_symlinks" = false ]; then
        print_color "$YELLOW" "No symlinked keys found. Nothing to revert."
        return
    fi
    
    print_color "$CYAN" "Found symlinked keys:"
    for key in "${symlinked_keys[@]}"; do
        echo "  • $key → $(readlink "$SSH_DIR/$key")"
    done
    
    echo ""
    print_color "$YELLOW" "Options:"
    echo "1) Restore from .backup files (if they exist)"
    echo "2) Copy cloud keys to local (make them independent)"
    echo "3) Remove symlinks only (keys will be inaccessible!)"
    echo "4) Cancel"
    
    read -p "Choice [1]: " revert_choice
    revert_choice=${revert_choice:-1}
    
    case $revert_choice in
        1)
            # Restore from backups
            print_color "$BLUE" "Restoring from backup files..."
            local restored=0
            
            for key in "${symlinked_keys[@]}"; do
                if [ -f "$SSH_DIR/${key}.backup" ]; then
                    rm -f "$SSH_DIR/$key"
                    mv "$SSH_DIR/${key}.backup" "$SSH_DIR/$key"
                    chmod 600 "$SSH_DIR/$key"
                    print_color "$GREEN" "  ✓ Restored $key"
                    ((restored++))
                else
                    print_color "$YELLOW" "  ⚠ No backup found for $key"
                fi
            done
            
            if [ $restored -gt 0 ]; then
                print_color "$GREEN" "✓ Restored $restored key(s) from backup"
            fi
            ;;
            
        2)
            # Copy cloud keys to local
            print_color "$BLUE" "Copying cloud keys to local..."
            
            for key in "${symlinked_keys[@]}"; do
                local target=$(readlink "$SSH_DIR/$key")
                if [ -f "$target" ]; then
                    rm -f "$SSH_DIR/$key"
                    cp "$target" "$SSH_DIR/$key"
                    chmod 600 "$SSH_DIR/$key"
                    print_color "$GREEN" "  ✓ Copied $key to local"
                fi
            done
            
            print_color "$GREEN" "✓ Cloud keys copied to local (no longer synced)"
            ;;
            
        3)
            # Remove symlinks only
            print_color "$RED" "⚠ WARNING: This will remove access to keys!"
            read -p "Are you sure? (yes/no): " confirm
            if [ "$confirm" = "yes" ]; then
                for key in "${symlinked_keys[@]}"; do
                    rm -f "$SSH_DIR/$key"
                    print_color "$YELLOW" "  Removed symlink: $key"
                done
            else
                print_color "$GREEN" "Cancelled"
            fi
            ;;
            
        4)
            print_color "$GREEN" "Cancelled"
            return
            ;;
    esac
    
    # Update SSH config to use all available keys
    update_ssh_config_for_all_keys
}

# Update SSH config to try all available keys
update_ssh_config_for_all_keys() {
    local ssh_config="$SSH_DIR/config"
    
    print_color "$BLUE" "Updating SSH config to use all available keys..."
    
    # Backup existing config
    if [ -f "$ssh_config" ]; then
        cp "$ssh_config" "$ssh_config.backup.$(date +%Y%m%d_%H%M%S)"
    fi
    
    # Check if we already have the multi-key config
    if grep -q "# SSH Manager - Multiple Key Support" "$ssh_config" 2>/dev/null; then
        print_color "$GREEN" "✓ SSH config already set up for multiple keys"
        return
    fi
    
    # Add multi-key configuration
    cat >> "$ssh_config" << 'EOF'

# SSH Manager - Multiple Key Support
Host *
    IdentitiesOnly no
    AddKeysToAgent yes
EOF
    
    # Add all available keys
    local keys=($(check_ssh_keys 2>/dev/null)) || true
    local added_keys=()
    
    for key_info in "${keys[@]}"; do
        local key_type=$(echo "$key_info" | cut -d: -f1)
        local key_dir=$(echo "$key_info" | cut -d: -f2)
        local key_file="$key_dir/id_$key_type"
        
        # Avoid duplicates
        local already_added=false
        for added in "${added_keys[@]}"; do
            if [ "$added" = "$key_file" ]; then
                already_added=true
                break
            fi
        done
        
        if [ "$already_added" = false ] && [ -f "$key_file" ]; then
            echo "    IdentityFile $key_file" >> "$ssh_config"
            added_keys+=("$key_file")
            print_color "$GREEN" "  ✓ Added $key_file"
        fi
    done
    
    print_color "$GREEN" "✓ SSH config updated to try all available keys"
}

# Enhanced Multi-Machine Setup with key naming
setup_named_cloud_keys() {
    local sync_path=$1
    local key_suffix=${2:-""}
    
    print_color "$CYAN" "Setting up named cloud keys..."
    
    # If we have local keys, offer to add them with a suffix
    local local_keys=($(check_ssh_keys 2>/dev/null | grep "^[^:]*:$SSH_DIR$" | cut -d: -f1)) || true
    
    if [ ${#local_keys[@]} -gt 0 ]; then
        print_color "$YELLOW" "Would you like to:"
        echo "1) Replace local keys with cloud symlinks"
        echo "2) Keep both with different names (local + cloud)"
        echo "3) Use cloud keys with custom suffix"
        
        read -p "Choice [2]: " naming_choice
        naming_choice=${naming_choice:-2}
        
        case $naming_choice in
            1)
                # Standard symlink replacement (existing behavior)
                return 1
                ;;
                
            2)
                # Keep both with suffixes
                print_color "$BLUE" "Creating named symlinks for cloud keys..."
                
                for key in "${local_keys[@]}"; do
                    local cloud_key="$sync_path/id_$key"
                    if [ -f "$cloud_key" ]; then
                        # Create symlink with _cloud suffix
                        ln -sf "$cloud_key" "$SSH_DIR/id_${key}_cloud"
                        ln -sf "${cloud_key}.pub" "$SSH_DIR/id_${key}_cloud.pub"
                        print_color "$GREEN" "  ✓ Created id_${key}_cloud → cloud"
                    fi
                done
                
                # Update SSH config to use both
                update_ssh_config_for_all_keys
                
                print_color "$GREEN" "✓ You now have:"
                print_color "$CYAN" "  • id_ed25519 (local)"
                print_color "$CYAN" "  • id_ed25519_cloud (synced)"
                return 0
                ;;
                
            3)
                # Custom suffix
                read -p "Enter suffix for cloud keys (e.g., 'work'): " custom_suffix
                
                for key in "${local_keys[@]}"; do
                    local cloud_key="$sync_path/id_$key"
                    if [ -f "$cloud_key" ]; then
                        ln -sf "$cloud_key" "$SSH_DIR/id_${key}_${custom_suffix}"
                        ln -sf "${cloud_key}.pub" "$SSH_DIR/id_${key}_${custom_suffix}.pub"
                        print_color "$GREEN" "  ✓ Created id_${key}_${custom_suffix}"
                    fi
                done
                
                update_ssh_config_for_all_keys
                return 0
                ;;
        esac
    fi
    
    return 1
}

# Create SSH shortcut function
create_shortcut() {
    print_color "$YELLOW" "╔══════════════════════════════════════╗"
    print_color "$YELLOW" "║      ➕ Create Shortcut             ║"
    print_color "$YELLOW" "╚══════════════════════════════════════╝"
    echo ""
    
    print_color "$CYAN" "This creates a quick access command for your server."
    print_color "$CYAN" "Example: If you name it 'webserver', you can connect with: ssh webserver"
    echo ""
    
    read -p "Enter a shortcut name (e.g., 'webserver', 'dev', 'prod'): " name
    if ! validate_input "$name" "shortcut"; then
        print_color "$RED" "Invalid shortcut name (use only letters, numbers, dash, underscore)"
        return 1
    fi
    
    # Confirm shortcut name with user
    echo ""
    print_color "$YELLOW" "🔍 Confirm Shortcut Name:"
    print_color "$CYAN" "Shortcut name: '$name'"
    print_color "$CYAN" "This will be accessible as: 'ssh $name'"
    echo ""
    read -p "Continue with this name? (y/n) [y]: " confirm_name
    confirm_name=${confirm_name:-y}
    if [[ ! $confirm_name =~ ^[Yy]$ ]]; then
        print_color "$YELLOW" "Shortcut creation cancelled"
        return 1
    fi
    
    read -p "Server IP or hostname (e.g., '192.168.1.100' or 'example.com'): " host
    if ! validate_input "$host" "hostname"; then
        print_color "$RED" "Invalid hostname or IP address"
        return 1
    fi
    
    read -p "Username to connect as (e.g., 'root', 'ubuntu', your username): " user
    if ! validate_input "$user" "username"; then
        print_color "$RED" "Invalid username"
        return 1
    fi
    
    read -p "SSH Port [press Enter for default 22]: " port
    port=${port:-22}
    if ! validate_input "$port" "port"; then
        print_color "$RED" "Invalid port number (must be 1-65535)"
        return 1
    fi
    
    save_shortcut "$name" "$user" "$host" "$port"
}

# Delete shortcut function
delete_shortcut() {
    if [ ! -f "$CONFIG_FILE" ] || [ ! -s "$CONFIG_FILE" ]; then
        print_color "$YELLOW" "No shortcuts configured yet."
        return
    fi
    
    list_shortcuts
    echo ""
    read -p "Enter shortcut name to delete: " name
    
    if grep -q "^$name|" "$CONFIG_FILE"; then
        grep -v "^$name|" "$CONFIG_FILE" > "$CONFIG_FILE.tmp" && mv "$CONFIG_FILE.tmp" "$CONFIG_FILE"
        grep -v "alias ssh-$name=" "$ALIAS_FILE" > "$ALIAS_FILE.tmp" 2>/dev/null && mv "$ALIAS_FILE.tmp" "$ALIAS_FILE"
        
        # Remove from SSH config
        if [ -f "$SSH_DIR/config" ]; then
            sed -i.bak "/^Host $name$/,/^$/d" "$SSH_DIR/config" 2>/dev/null
        fi
        
        print_color "$GREEN" "✓ Deleted shortcut: $name"
        write_log "SUCCESS" "Deleted shortcut: $name"
    else
        print_color "$RED" "Shortcut '$name' not found"
    fi
}

# Restore from backup function
restore_backup() {
    print_color "$YELLOW" "╔══════════════════════════════════════╗"
    print_color "$YELLOW" "║      📂 Restore from Backup         ║"
    print_color "$YELLOW" "╚══════════════════════════════════════╝"
    echo ""
    
    if [ ! -d "$BACKUP_DIR" ] || [ -z "$(ls -A "$BACKUP_DIR" 2>/dev/null)" ]; then
        print_color "$YELLOW" "No backups found."
        return
    fi
    
    echo "Available backups:"
    local i=1
    local backups=()
    
    while IFS= read -r backup; do
        backups+=("$backup")
        local backup_name=$(basename "$backup")
        local backup_date=$(date -r "$backup" "+%Y-%m-%d %H:%M" 2>/dev/null || echo "Unknown date")
        printf "  %2d) %s (Created: %s)\n" $i "$backup_name" "$backup_date"
        ((i++))
    done < <(find "$BACKUP_DIR" -maxdepth 1 -type d -name "backup_*" | sort -r)
    
    echo ""
    read -p "Select backup to restore (1-${#backups[@]}) or 0 to cancel: " choice
    
    if [ "$choice" -eq 0 ] || [ "$choice" -gt "${#backups[@]}" ]; then
        print_color "$YELLOW" "Restore cancelled"
        return
    fi
    
    local selected="${backups[$((choice-1))]}"
    
    print_color "$YELLOW" "⚠ This will overwrite current configuration!"
    read -p "Are you sure? (yes/no): " confirm
    
    if [ "$confirm" != "yes" ]; then
        print_color "$YELLOW" "Restore cancelled"
        return
    fi
    
    # Create backup of current state
    create_backup "before_restore"
    
    # Restore files
    if [ -d "$selected/.ssh" ]; then
        cp -rp "$selected/.ssh"/* "$SSH_DIR/" 2>/dev/null || true
    fi
    
    for file in shortcuts aliases config.json config.yaml; do
        if [ -f "$selected/$file" ]; then
            cp -p "$selected/$file" "$CONFIG_DIR/" 2>/dev/null || true
        fi
    done
    
    print_color "$GREEN" "✓ Configuration restored from backup"
    write_log "SUCCESS" "Restored from backup: $selected"
}

# Check and install dependencies
check_dependencies() {
    local missing=()
    
    for cmd in ssh ssh-keygen ssh-copy-id ssh-add; do
        if ! command -v "$cmd" &> /dev/null; then
            missing+=("$cmd")
        fi
    done
    
    if [ ${#missing[@]} -gt 0 ]; then
        print_color "$YELLOW" "Missing commands: ${missing[*]}"
        print_color "$CYAN" "Please install OpenSSH"
        
        if [[ "$CLIENT_OS" == "macos" ]]; then
            print_color "$CYAN" "Run: brew install openssh"
        elif [[ "$CLIENT_OS" == "linux" ]]; then
            print_color "$CYAN" "Run: sudo apt install openssh-client"
        fi
        
        return 1
    fi
    
    return 0
}

# Run unit tests
run_tests() {
    clear
    show_banner
    print_color "$CYAN" "╔══════════════════════════════════════╗"
    print_color "$CYAN" "║      🧪 Running Unit Tests          ║"
    print_color "$CYAN" "╚══════════════════════════════════════╝"
    echo ""
    
    local passed=0
    local failed=0
    
    # Test 1: Platform detection
    write_log "TEST" "Testing platform detection"
    if [ -n "$CLIENT_OS" ]; then
        print_color "$GREEN" "✓ Platform detection: $CLIENT_OS"
        ((passed++))
    else
        print_color "$RED" "✗ Platform detection failed"
        ((failed++))
    fi
    
    # Test 2: Directory creation
    write_log "TEST" "Testing directory creation"
    if [ -d "$SSH_DIR" ] && [ -d "$LOG_DIR" ] && [ -d "$BACKUP_DIR" ]; then
        print_color "$GREEN" "✓ Directory creation"
        ((passed++))
    else
        print_color "$RED" "✗ Directory creation failed"
        ((failed++))
    fi
    
    # Test 3: SSH commands
    write_log "TEST" "Testing SSH commands"
    local all_found=true
    for cmd in ssh ssh-keygen ssh-copy-id ssh-keyscan; do
        command -v "$cmd" &> /dev/null || all_found=false
    done
    if [ "$all_found" = true ]; then
        print_color "$GREEN" "✓ SSH commands available"
        ((passed++))
    else
        print_color "$RED" "✗ SSH commands missing"
        ((failed++))
    fi
    
    # Test 4: Input validation
    write_log "TEST" "Testing input validation"
    if validate_input "example.com" "hostname" && \
       validate_input "user123" "username" && \
       validate_input "22" "port" && \
       ! validate_input "bad host!" "hostname"; then
        print_color "$GREEN" "✓ Input validation"
        ((passed++))
    else
        print_color "$RED" "✗ Input validation failed"
        ((failed++))
    fi
    
    # Test 5: Logging
    write_log "TEST" "Testing logging"
    if [ -f "$LOG_FILE" ]; then
        print_color "$GREEN" "✓ Logging system"
        ((passed++))
    else
        print_color "$RED" "✗ Logging failed"
        ((failed++))
    fi
    
    # Summary
    echo ""
    print_color "$BOLD" "═══════════════════════════════════════"
    print_color "$GREEN" "Passed: $passed"
    print_color "$RED" "Failed: $failed"
    
    if [ $failed -eq 0 ]; then
        print_color "$GREEN" "🎉 All tests passed!"
    else
        print_color "$YELLOW" "⚠ Some tests failed"
    fi
    
    # Save results
    cat > "$TEST_RESULTS" << EOF
Test Run: $(date)
Platform: $CLIENT_OS/$CLIENT_DISTRO
Passed: $passed
Failed: $failed
EOF
}

# System information
show_info() {
    clear
    show_banner
    print_color "$YELLOW" "╔══════════════════════════════════════╗"
    print_color "$YELLOW" "║      📊 System Information          ║"
    print_color "$YELLOW" "╚══════════════════════════════════════╝"
    echo ""
    
    print_color "$CYAN" "System:"
    echo "  OS: $CLIENT_OS"
    echo "  Distro: $CLIENT_DISTRO"
    echo "  Package Manager: $PKG_MANAGER"
    echo "  User: $USER"
    echo "  Hostname: $(hostname)"
    
    echo ""
    print_color "$CYAN" "SSH Manager:"
    echo "  Version: $SCRIPT_VERSION"
    echo "  Build: $BUILD_TIME"
    echo "  Config: $CONFIG_FILE"
    echo "  Logs: $LOG_DIR"
    echo "  Backups: $BACKUP_DIR"
    
    echo ""
    print_color "$CYAN" "SSH Keys:"
    local keys=($(check_ssh_keys 2>/dev/null)) || true
    if [ ${#keys[@]} -gt 0 ]; then
        for key in "${keys[@]}"; do
            local key_file="$SSH_DIR/id_$key"
            if [ -f "${key_file}.pub" ]; then
                local fingerprint=$(ssh-keygen -lf "${key_file}.pub" 2>/dev/null | awk '{print $2}')
                echo "  $key: ${fingerprint:0:20}..."
            fi
        done
    else
        echo "  No keys found"
    fi
    
    echo ""
    print_color "$CYAN" "Statistics:"
    local shortcut_count=0
    [ -f "$CONFIG_FILE" ] && shortcut_count=$(wc -l < "$CONFIG_FILE" 2>/dev/null || echo 0)
    echo "  Shortcuts: $shortcut_count"
    
    local backup_count=$(find "$BACKUP_DIR" -maxdepth 1 -type d -name "backup_*" 2>/dev/null | wc -l)
    echo "  Backups: $backup_count"
}

# Server Setup Submenu
server_setup_menu() {
    while true; do
        clear
        cat << 'EOF'

    ╔═══════════════════════════════════════╗
    ║         🖥️  SERVER SETUP              ║
    ║    ___________________________        ║
    ║   [_][_][_][_][_][_][_][_][_]        ║
    ║    Connect to Your Servers           ║
    ╚═══════════════════════════════════════╝

EOF
        print_color "$CYAN" "    Version $SCRIPT_VERSION | Build: $BUILD_TIME"
        echo ""
        
        print_color "$BOLD" "═══════════════════════════════════════"
        print_color "$CYAN" " 1) 🔄 Multi-Machine Sync Setup"
        print_color "$CYAN" " 2) ➕ Add SSH to New Server"
        print_color "$CYAN" " 3) 🔌 Test Server Connection"
        print_color "$CYAN" " 0) 🏠 Main Menu"
        print_color "$CYAN" " 4) 🚪 Exit Application"
        print_color "$BOLD" "═══════════════════════════════════════"
        echo ""
        read -p "Select [0-4]: " choice
        
        case $choice in
            1) multi_machine_setup ;;
            2) setup_server ;;
            3) 
                read -p "Enter hostname or shortcut: " target
                test_connection "$target"
                ;;
            0) return ;;
            4|exit|EXIT|Exit)
                print_color "$GREEN" "👋 Goodbye!"
                write_log "INFO" "SSH Manager exited normally"
                exit 0
                ;;
            *)
                print_color "$RED" "Invalid option"
                ;;
        esac
        
        [ "$choice" != "0" ] && [ "$choice" != "4" ] && { echo ""; read -p "Press Enter to continue..."; }
    done
}

# SSH Shortcuts Submenu
shortcuts_menu() {
    while true; do
        clear
        cat << 'EOF'

    ╔═══════════════════════════════════════╗
    ║         🚀 QUICK ACCESS               ║
    ║     >>---shortcut---->                ║
    ║      Fast Server Connections          ║
    ╚═══════════════════════════════════════╝

EOF
        print_color "$CYAN" "    Version $SCRIPT_VERSION | Build: $BUILD_TIME"
        echo ""
        
        print_color "$BOLD" "═══════════════════════════════════════"
        print_color "$CYAN" " 1) ➕ Create New Shortcut"
        print_color "$CYAN" " 2) 📋 List All Shortcuts"
        print_color "$CYAN" " 3) 🗑️  Delete Shortcut"
        print_color "$CYAN" " 0) 🏠 Main Menu"
        print_color "$CYAN" " 4) 🚪 Exit Application"
        print_color "$BOLD" "═══════════════════════════════════════"
        echo ""
        read -p "Select [0-4]: " choice
        
        case $choice in
            1) create_shortcut ;;
            2) list_shortcuts ;;
            3) delete_shortcut ;;
            0) return ;;
            4|exit|EXIT|Exit)
                print_color "$GREEN" "👋 Goodbye!"
                write_log "INFO" "SSH Manager exited normally"
                exit 0
                ;;
            *)
                print_color "$RED" "Invalid option"
                ;;
        esac
        
        [ "$choice" != "0" ] && [ "$choice" != "4" ] && { echo ""; read -p "Press Enter to continue..."; }
    done
}

# Settings & Backup Submenu
settings_menu() {
    while true; do
        clear
        cat << 'EOF'

    ╔═══════════════════════════════════════╗
    ║         ⚙️  SETTINGS & BACKUP         ║
    ║     [backup] [restore] [reset]        ║
    ║       Manage Your Configuration       ║
    ╚═══════════════════════════════════════╝

EOF
        print_color "$CYAN" "    Version $SCRIPT_VERSION | Build: $BUILD_TIME"
        echo ""
        
        print_color "$BOLD" "═══════════════════════════════════════"
        print_color "$CYAN" " 1) 💾 Backup Configuration"
        print_color "$CYAN" " 2) 📂 Restore from Backup"
        print_color "$CYAN" " 3) 🔙 Revert Cloud Sync"
        print_color "$CYAN" " 4) 🔄 Reset to Defaults"
        print_color "$CYAN" " 5) 📊 System Information"
        print_color "$CYAN" " 6) 📦 Export/Import Config"
        print_color "$CYAN" " 0) 🏠 Main Menu"
        print_color "$CYAN" " 7) 🚪 Exit Application"
        print_color "$BOLD" "═══════════════════════════════════════"
        echo ""
        read -p "Select [0-7]: " choice
        
        case $choice in
            1) 
                backup_path=$(create_backup "manual")
                print_color "$GREEN" "✓ Backup created: $backup_path"
                ;;
            2) restore_backup ;;
            3) revert_cloud_sync ;;
            4) 
                print_color "$YELLOW" "⚠ This will reset all settings!"
                read -p "Are you sure? (yes/no): " confirm
                if [ "$confirm" = "yes" ]; then
                    create_backup "before_reset"
                    rm -f "$CONFIG_FILE" "$ALIAS_FILE" "$KEY_PATHS_CONFIG"
                    rm -f "$HOME/.ssh_manager_initialized"
                    print_color "$GREEN" "✓ Reset complete (backup created)"
                fi
                ;;
            5) show_info ;;
            6) manage_configs ;;
            0) return ;;
            7|exit|EXIT|Exit)
                print_color "$GREEN" "👋 Goodbye!"
                write_log "INFO" "SSH Manager exited normally"
                exit 0
                ;;
            *)
                print_color "$RED" "Invalid option"
                ;;
        esac
        
        [ "$choice" != "0" ] && [ "$choice" != "7" ] && { echo ""; read -p "Press Enter to continue..."; }
    done
}

# Test connection helper
test_connection() {
    local target=$1
    if grep -q "^$target|" "$CONFIG_FILE" 2>/dev/null; then
        IFS='|' read -r name user host port <<< "$(grep "^$target|" "$CONFIG_FILE")"
        print_color "$BLUE" "Testing $user@$host:$port..."
        ssh -o ConnectTimeout=10 -p "$port" "$user@$host" "echo 'Connection successful!'"
    else
        print_color "$BLUE" "Testing $target..."
        ssh -o ConnectTimeout=10 "$target" "echo 'Connection successful!'"
    fi
}

# Main menu (simplified)
main_menu() {
    while true; do
        clear
        show_banner
        
        print_color "$BOLD" "╔══════════════════════════════════════╗"
        print_color "$BOLD" "║           MAIN MENU                  ║"
        print_color "$BOLD" "╚══════════════════════════════════════╝"
        echo ""
        print_color "$CYAN" " 1) 🔄 Setup SSH Access"
        print_color "$CYAN" " 2) 🔑 Generate SSH Keys"
        print_color "$CYAN" " 3) 🚀 SSH Shortcuts"
        print_color "$CYAN" " 4) ⚙️  Settings & Backup"
        print_color "$CYAN" " 5) 🚪 Exit"
        echo ""
        print_color "$BOLD" "═══════════════════════════════════════"
        read -p "Select [1-5]: " choice
        
        case $choice in
            1) server_setup_menu ;;
            2) generate_ssh_key ;;
            3) shortcuts_menu ;;
            4) settings_menu ;;
            5|exit|EXIT|Exit|quit|QUIT|Quit)
                print_color "$GREEN" "👋 Goodbye!"
                write_log "INFO" "SSH Manager exited normally"
                exit 0
                ;;
            *)
                print_color "$RED" "Invalid option. Please select 1-5"
                ;;
        esac
        
        echo ""
        read -p "Press Enter to continue..."
    done
}

# Initialize
init_directories
detect_platform

# Check dependencies on first run
if [ ! -f "$HOME/.ssh_manager_initialized" ]; then
    check_dependencies
    
    # Setup bash integration
    if ! grep -q "$ALIAS_FILE" "$HOME/.bashrc" 2>/dev/null; then
        echo "[ -f \"$ALIAS_FILE\" ] && source \"$ALIAS_FILE\"" >> "$HOME/.bashrc"
    fi
    
    touch "$HOME/.ssh_manager_initialized"
fi

# Source aliases
[ -f "$ALIAS_FILE" ] && source "$ALIAS_FILE"

write_log "INFO" "SSH Manager started v$SCRIPT_VERSION"

# Start
main_menu