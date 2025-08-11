#!/usr/bin/env bash

# ====================================================================
# Setup Fedora - Instalação Automática de Ambiente
# ====================================================================

set -euo pipefail

# Cores
readonly RED='\033[0;31m'
readonly GREEN='\033[0;32m'
readonly YELLOW='\033[1;33m'
readonly BLUE='\033[0;34m'
readonly NC='\033[0m'

# Configurações
readonly SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
readonly DOTFILES_DIR="$SCRIPT_DIR/dotfiles"
readonly LOG_FILE="$HOME/.setup-fedora.log"

# ====================================================================
# Funções Utilitárias
# ====================================================================

log() { echo -e "${GREEN}[$(date '+%H:%M:%S')] $*${NC}" | tee -a "$LOG_FILE"; }
warn() { echo -e "${YELLOW}[WARN] $*${NC}" | tee -a "$LOG_FILE"; }
error() {
  echo -e "${RED}[ERRO] $*${NC}" | tee -a "$LOG_FILE"
  exit 1
}
info() { echo -e "${BLUE}[INFO] $*${NC}" | tee -a "$LOG_FILE"; }

command_exists() { command -v "$1" >/dev/null 2>&1; }

ask_yes_no() {
  local prompt="$1" default="${2:-n}"
  [[ "$default" == "y" ]] && prompt="$prompt [Y/n]: " || prompt="$prompt [y/N]: "

  while true; do
    read -rp "$prompt" answer
    case "${answer:-$default}" in
    [Yy]*) return 0 ;;
    [Nn]*) return 1 ;;
    *) echo "Responda yes ou no." ;;
    esac
  done
}

# ====================================================================
# Instalação de Pacotes Fedora
# ====================================================================

install_system_packages() {
  log "Atualizando Fedora..."
  sudo dnf upgrade -y

  # Ativando COPR
  info "Habilitando COPR ghostty..."
  sudo dnf copr enable -y scottames/ghostty

  # Habilitar RPM Fusion
  info "Habilitando RPM Fusion..."
  sudo dnf install -y \
    https://mirrors.rpmfusion.org/free/fedora/rpmfusion-free-release-$(rpm -E %fedora).noarch.rpm \
    https://mirrors.rpmfusion.org/nonfree/fedora/rpmfusion-nonfree-release-$(rpm -E %fedora).noarch.rpm

  # Pacotes essenciais
  info "Instalando pacotes do sistema..."
  sudo dnf install -y \
    btop curl wget git unzip tree \
    tor transmission-gtk obs-studio vlc \
    ghostty fish tmux neovim ripgrep \
    nodejs npm python3-pip \
    firefox libreoffice \
    @virtualization \
    gimp inkscape

install_flatpak_apps() {
  info "Instalando aplicações via Flatpak..."

  # Flatpak já vem no Fedora
  sudo flatpak remote-add --if-not-exists flathub https://flathub.org/repo/flathub.flatpakrepo

  # Apps essenciais
  flatpak install -y flathub \
    com.bitwarden.desktop \
    md.obsidian.Obsidian \
    dev.vencord.Vesktop \
    org.telegram.desktop \
    com.spotify.Client
}

install_development_tools() {
  info "Instalando ferramentas de desenvolvimento..."

  # Rust
  if ask_yes_no "Instalar Rust?" "y"; then
    curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh -s -- -y
    source ~/.cargo/env
  fi

  # Docker
  if ask_yes_no "Instalar Docker?" "y"; then
    sudo dnf config-manager --add-repo https://download.docker.com/linux/fedora/docker-ce.repo
    sudo dnf install -y docker-ce docker-ce-cli containerd.io docker-compose-plugin
    sudo systemctl enable --now docker
    sudo usermod -aG docker "$USER"
    info "Docker instalado. Faça logout/login para usar sem sudo"
  fi

  # Development packages
  sudo dnf install -y \
    gcc-c++ cmake make \
    golang
}

install_media_codecs() {
  info "Instalando codecs de mídia..."
  sudo dnf install -y \
    gstreamer1-plugins-{bad-*,good-*,base} \
    gstreamer1-plugin-openh264 \
    gstreamer1-libav \
    lame* --exclude=lame-devel
}

# ====================================================================
# Configurações
# ====================================================================

setup_configs() {
  info "Aplicando configurações..."

  # Backup e dotfiles
  if [[ -d "$DOTFILES_DIR" ]]; then
    [[ -d "$HOME/.config" ]] && cp -r "$HOME/.config" "$HOME/.config-backup-$(date +%s)"
    mkdir -p "$HOME/.config"
    find "$DOTFILES_DIR" -name ".*" -type f -exec cp {} "$HOME/" \;
    find "$DOTFILES_DIR" -mindepth 1 -maxdepth 1 -type d -exec cp -r {} "$HOME/.config/" \;
  fi

  # LazyVim
  local nvim_dir="$HOME/.config/nvim"
  if [[ ! -d "$nvim_dir" ]]; then
    git clone https://github.com/LazyVim/starter "$nvim_dir"
    rm -rf "$nvim_dir/.git"
    [[ -d "$DOTFILES_DIR/nvim" ]] && cp -r "$DOTFILES_DIR/nvim"/* "$nvim_dir/"
  fi

  # Fish shell
  local fish_path=$(command -v fish)
  grep -q "$fish_path" /etc/shells || echo "$fish_path" | sudo tee -a /etc/shells
  sudo chsh -s "$fish_path" "$USER"

  # Starship prompt
  if ask_yes_no "Instalar Starship?" "y"; then
    curl -sS https://starship.rs/install.sh | sh -s -- --yes
    mkdir -p "$HOME/.config/fish"
    echo "starship init fish | source" >>"$HOME/.config/fish/config.fish"
  fi

  # Git
  if ! git config --global user.name >/dev/null 2>&1; then
    read -rp "Git nome: " name && git config --global user.name "$name"
    read -rp "Git email: " email && git config --global user.email "$email"
    git config --global init.defaultBranch main
    git config --global pull.rebase false
  fi

  # SSH
  if [[ ! -f "$HOME/.ssh/id_ed25519" ]] && ask_yes_no "Gerar chave SSH?" "y"; then
    ssh-keygen -t ed25519 -C "$(git config --global user.email)" -f "$HOME/.ssh/id_ed25519" -N ""
    info "Chave SSH: $(cat "$HOME/.ssh/id_ed25519.pub")"
  fi
}

optimize_fedora() {
  info "Aplicando otimizações do Fedora..."

  # Fastest mirror
  echo 'fastestmirror=1' | sudo tee -a /etc/dnf/dnf.conf
  echo 'max_parallel_downloads=10' | sudo tee -a /etc/dnf/dnf.conf
  echo 'defaultyes=True' | sudo tee -a /etc/dnf/dnf.conf
  echo 'keepcache=True' | sudo tee -a /etc/dnf/dnf.conf

  # Habilitar trim para SSD
  if ask_yes_no "Habilitar TRIM para SSD?" "y"; then
    sudo systemctl enable --now fstrim.timer
  fi

  # Firewall
  if ask_yes_no "Configurar firewall?" "y"; then
    sudo firewall-cmd --set-default-zone=FedoraWorkstation
    info "Firewall configurado para Workstation"
  fi

  # Limpar cache
  sudo dnf clean all
}

download_whonix() {
  if ask_yes_no "Baixar Whonix VMs?" "n"; then
    wget "https://www.whonix.org/download/libvirt/17.3.9.9/Whonix-CLI-17.3.9.9.Intel_AMD64.qcow2.libvirt.xz" -O $HOME/Downloads/Whonix-CLI.qcow2.libvirt.xz
  fi
}

# ====================================================================
# Função Principal
# ====================================================================

main() {
  # Verificações
  [[ $EUID -eq 0 ]] && error "Não execute como root!"

  # Verificar se é Fedora
  if ! grep -q "Fedora" /etc/os-release 2>/dev/null; then
    error "Este script é específico para Fedora!"
  fi

  log "Iniciando setup do Fedora..."

  # Header
  cat <<'EOF'
======================================================================
         🎩 SETUP FEDORA - AMBIENTE DE DESENVOLVIMENTO
======================================================================
EOF
  echo "Este script instalará:"
  echo "  ✓ Pacotes essenciais + RPM Fusion"
  echo "  ✓ Apps via Flatpak (bitwarden, obsidian, vesktop...)"
  echo "  ✓ Fish shell + Starship"
  echo "  ✓ LazyVim para Neovim"
  echo "  ✓ Ferramentas de desenvolvimento (Rust, Docker)"
  echo "  ✓ Codecs de mídia"
  echo "  ✓ Otimizações específicas do Fedora"
  echo

  ask_yes_no "Continuar?" "y" || exit 0

  # Instalações
  install_system_packages
  install_flatpak_apps
  install_development_tools
  install_media_codecs

  # Configurações
  setup_configs
  optimize_fedora
  download_whonix

  # Finalização
  cat <<'EOF'

======================================================================
                        🎉 FEDORA SETUP COMPLETO!
======================================================================

Próximos passos:
  1. Reinicie o sistema para aplicar todas as mudanças
  2. Execute 'nvim' para finalizar LazyVim
  3. Configure suas aplicações Flatpak
  4. Se instalou Docker, faça logout/login

Otimizações aplicadas:
  ✓ DNF com downloads paralelos
  ✓ RPM Fusion habilitado
  ✓ Codecs de mídia instalados
  ✓ TRIM configurado (se SSD)
  ✓ Fish como shell padrão

EOF

  log "Setup Fedora concluído! Log: $LOG_FILE"
  ask_yes_no "Reiniciar agora?" "y" && sudo reboot
}

# Trap para erros
trap 'error "Script falhou! Log: $LOG_FILE"' ERR

# Executar
main "$@"
