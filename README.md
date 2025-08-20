# SSH Manager 🔐

A powerful, user-friendly SSH key and connection manager for macOS, Linux, and WSL. Simplify your SSH workflow with easy key generation, server setup, and quick-access shortcuts.

## Features ✨

- **🔑 SSH Key Management**
  - Generate Ed25519, ECDSA, or RSA keys
  - Multi-machine sync via iCloud, Dropbox, or OneDrive
  - Automatic key backup and restoration

- **🖥️ Server Setup**
  - Automated SSH key deployment to servers
  - Fail2ban security configuration
  - Smart hostname resolution with fallback options

- **🚀 Quick Access Shortcuts**
  - Create memorable shortcuts for your servers
  - Access servers with simple `ssh shortcut` commands
  - Export/import configurations in JSON or YAML

- **☁️ Cloud Sync**
  - Seamlessly sync SSH keys across multiple machines
  - Support for iCloud Drive, Dropbox, OneDrive
  - Intelligent conflict resolution

- **🛡️ Security & Backup**
  - Automatic configuration backups
  - Secure key storage with proper permissions
  - SSH agent integration with keychain support (macOS)

## Installation 📦

### Quick Install

```bash
curl -O https://raw.githubusercontent.com/blumberg-git/ssh-manager/main/ssh-manager.sh
chmod +x ssh-manager.sh
./ssh-manager.sh
```

### Manual Install

1. Clone the repository:
```bash
git clone https://github.com/blumberg-git/ssh-manager.git
cd ssh-manager
```

2. Make the script executable:
```bash
chmod +x ssh-manager.sh
```

3. Run the manager:
```bash
./ssh-manager.sh
```

## Usage 🎯

Launch the SSH Manager:
```bash
./ssh-manager.sh
```

### Main Menu Options

1. **🔄 Setup SSH Access** - Configure multi-machine sync and add SSH to servers
2. **🔑 Generate SSH Keys** - Create new SSH keys with various algorithms
3. **🚀 SSH Shortcuts** - Manage quick-access shortcuts for your servers
4. **⚙️ Settings & Backup** - Backup, restore, and manage configurations
5. **🚪 Exit** - Close the application

### Creating a Shortcut

1. Select "SSH Shortcuts" from the main menu
2. Choose "Create New Shortcut"
3. Enter a memorable name (e.g., "webserver")
4. Provide server details (IP/hostname, username, port)
5. Connect using: `ssh webserver`

### Multi-Machine Setup

1. Select "Setup SSH Access" → "Multi-Machine Sync Setup"
2. The wizard will automatically:
   - Detect existing keys
   - Set up cloud sync (iCloud on macOS)
   - Create symlinks for seamless access
3. Run the same setup on other machines to sync

## Navigation 🧭

- **Option 0**: Return to Main Menu (available in all submenus)
- **Option 4/5**: Exit application completely
- **Enter**: Continue after operations

## Platform Support 🖥️

- ✅ macOS (with iCloud integration)
- ✅ Linux (Ubuntu, Debian, Fedora, Arch)
- ✅ WSL (Windows Subsystem for Linux)

## Requirements 📋

- Bash 4.0+
- OpenSSH client tools
- Optional: iCloud Drive, Dropbox, or OneDrive for sync

The script will automatically check for dependencies and offer to install them if missing.

## Configuration Files 📁

SSH Manager stores its configuration in:
- `~/.ssh_manager/` - Main configuration directory
- `~/.ssh_manager/shortcuts` - Server shortcuts
- `~/.ssh_manager/backups/` - Automatic backups
- `~/.ssh_manager/logs/` - Activity logs

## Security 🔒

- All SSH keys are created with secure permissions (600)
- Automatic backups before any major changes
- Support for passphrase-protected keys
- Integration with macOS Keychain (on macOS)
- Optional Fail2ban setup for servers

## Contributing 🤝

Contributions are welcome! Please feel free to submit a Pull Request.

## License 📄

MIT License - See LICENSE file for details

## Author 👨‍💻

Created with ❤️ for the developer community

---

**Note**: Never share your private SSH keys. This tool manages key locations and configurations, not the actual key content.