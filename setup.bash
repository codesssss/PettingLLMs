#!/usr/bin/env bash
# Copyright (c) 2025 PettingLLMs Contributors
# SPDX-License-Identifier: MIT
#
# PettingLLMs Environment Setup Script
# 
# This script automates the setup of a Python virtual environment and installs
# all required dependencies for the PettingLLMs project, including PyTorch and
# flash-attention with proper build isolation handling.
#
# Usage:
#   bash setup.bash
#
# Requirements:
#   - Python 3.12
#   - Git (for submodule management)
#   - CUDA 12.8+ (for GPU support)
#   - At least 10GB free disk space

set -euo pipefail

# Color codes for output
readonly RED='\033[0;31m'
readonly GREEN='\033[0;32m'
readonly YELLOW='\033[1;33m'
readonly BLUE='\033[0;34m'
readonly NC='\033[0m' # No Color

# -----------------------------------------------------------------------------
# Configuration (env vars and CLI flags can override)
# -----------------------------------------------------------------------------
MODE="${MODE:-venv}"  # venv | current
PYTHON_BIN="${PYTHON_BIN:-python3.12}"  # used for venv creation or current-env installs
VENV_NAME="${VENV_NAME:-pettingllms_venv}"
REQUIREMENTS_FILE="${REQUIREMENTS_FILE:-requirements_venv.txt}"

PYTORCH_VERSION="${PYTORCH_VERSION:-2.7.1}"
TORCHVISION_VERSION="${TORCHVISION_VERSION:-0.22.1}"
TORCHAUDIO_VERSION="${TORCHAUDIO_VERSION:-2.7.1}"
FLASH_ATTN_VERSION="${FLASH_ATTN_VERSION:-2.8.3}"
CUDA_VERSION="${CUDA_VERSION:-cu128}"

INSTALL_PYTORCH=1
INSTALL_FLASH_ATTN=1

# Utility functions
log_info() {
    echo -e "${BLUE}[INFO]${NC} $*"
}

log_success() {
    echo -e "${GREEN}[SUCCESS]${NC} $*"
}

log_warning() {
    echo -e "${YELLOW}[WARNING]${NC} $*"
}

log_error() {
    echo -e "${RED}[ERROR]${NC} $*" >&2
}

print_header() {
    echo ""
    echo "========================================"
    echo "$*"
    echo "========================================"
}

print_usage() {
    cat <<EOF
Usage:
  bash setup.bash [options]

Options:
  --no-venv            Install into the current environment (e.g., conda). Does not create/activate venv.
  --python <path>      Python executable to use (default: ${PYTHON_BIN})
  --venv-name <name>   venv directory name when using venv mode (default: ${VENV_NAME})
  --requirements <file> Requirements file to install (default: ${REQUIREMENTS_FILE})
  --skip-pytorch       Skip installing PyTorch (useful if you manage it via conda)
  --skip-flash-attn    Skip installing flash-attn (often platform/CUDA specific)
  -h, --help           Show this help

Examples:
  # Default (creates venv and installs deps)
  bash setup.bash

  # Conda / already-active env
  conda create -n pettingllms python=3.12
  conda activate pettingllms
  bash setup.bash --no-venv --skip-pytorch --skip-flash-attn
EOF
}

parse_args() {
    while [[ $# -gt 0 ]]; do
        case "$1" in
            --no-venv|--use-current-env|--conda)
                MODE="current"
                shift
                ;;
            --python)
                PYTHON_BIN="${2:-}"
                shift 2
                ;;
            --venv-name)
                VENV_NAME="${2:-}"
                shift 2
                ;;
            --requirements)
                REQUIREMENTS_FILE="${2:-}"
                shift 2
                ;;
            --skip-pytorch)
                INSTALL_PYTORCH=0
                shift
                ;;
            --skip-flash-attn)
                INSTALL_FLASH_ATTN=0
                shift
                ;;
            -h|--help)
                print_usage
                exit 0
                ;;
            *)
                log_error "Unknown option: $1"
                print_usage
                exit 1
                ;;
        esac
    done
}

check_python_version() {
    local python_cmd="$1"

    if ! command -v "${python_cmd}" &> /dev/null; then
        log_error "Python not found: ${python_cmd}"
        return 1
    fi

    local major minor
    major=$("${python_cmd}" -c 'import sys; print(sys.version_info.major)')
    minor=$("${python_cmd}" -c 'import sys; print(sys.version_info.minor)')

    if [[ "${major}.${minor}" != "3.12" ]]; then
        log_error "Python 3.12 is required, but '${python_cmd}' is ${major}.${minor}"
        return 1
    fi

    return 0
}

# Check prerequisites
check_prerequisites() {
    log_info "Checking prerequisites..."
    
    # Check Python and version
    if ! check_python_version "${PYTHON_BIN}"; then
        log_info "If you're on Ubuntu/Debian, you may need: sudo apt install python3.12 python3.12-venv"
        exit 1
    fi
    
    # Check if git is available
    if ! command -v git &> /dev/null; then
        log_error "Git is not installed or not in PATH"
        log_info "Please install Git: sudo apt install git"
        exit 1
    fi
    
    local python_version
    python_version=$(${PYTHON_BIN} --version | awk '{print $2}')
    log_info "Found Python ${python_version} via '${PYTHON_BIN}'"
    
    # Check if requirements.txt exists
    if [[ ! -f "${REQUIREMENTS_FILE}" ]]; then
        log_error "Requirements file not found: ${REQUIREMENTS_FILE}"
        exit 1
    fi
    
    log_success "Prerequisites check passed"
}
# Create virtual environment
setup_venv() {
    print_header "Step 1/6: Setting up virtual environment"
    
    log_info "Creating virtual environment: ${VENV_NAME}"
    rm -rf "${VENV_NAME}"
    ${PYTHON_BIN} -m venv "${VENV_NAME}"
    source "${VENV_NAME}/bin/activate"
    log_success "Virtual environment created and activated"
}

use_current_env() {
    print_header "Step 1/6: Using current Python environment"

    if [[ -n "${CONDA_PREFIX:-}" ]]; then
        log_info "Detected conda env: ${CONDA_PREFIX}"
    fi

    log_info "Using current environment Python: ${PYTHON_BIN}"
    log_success "Current environment selected"
}
# Initialize and update git submodules and install verl
init_submodules() {
    print_header "Step 2/6: Initializing git submodules and installing verl"
    
    log_info "Initializing and updating git submodules..."
    git submodule update --init --recursive
    log_success "Git submodules updated successfully"
    
    log_info "Installing verl in editable mode..."
    cd verl
    ${PYTHON_BIN} -m pip install -e .
    cd ..
    log_success "Successfully installed verl"
}



# Upgrade pip tools
upgrade_pip() {
    print_header "Step 3/6: Upgrading pip tools"
    
    log_info "Upgrading pip, setuptools, and wheel..."
    ${PYTHON_BIN} -m pip install --upgrade pip setuptools wheel --quiet
    log_success "pip tools upgraded"
}

# Install PyTorch
install_pytorch() {
    print_header "Step 4/6: Installing PyTorch"
    
    log_info "Installing PyTorch ${PYTORCH_VERSION} with CUDA ${CUDA_VERSION}"
    ${PYTHON_BIN} -m pip install \
        "torch==${PYTORCH_VERSION}" \
        "torchvision==${TORCHVISION_VERSION}" \
        "torchaudio==${TORCHAUDIO_VERSION}" \
        --index-url "https://download.pytorch.org/whl/${CUDA_VERSION}"
    log_success "PyTorch installation completed"
}

# Install flash-attn
install_flash_attn() {
    print_header "Step 5/6: Installing flash-attn"
    
    log_info "Installing flash-attn ${FLASH_ATTN_VERSION}"
    ${PYTHON_BIN} -m pip install ninja --quiet || true
    ${PYTHON_BIN} -m pip install "flash-attn==${FLASH_ATTN_VERSION}" --no-build-isolation
    log_success "flash-attn installation completed"
}

# Install remaining requirements
install_requirements() {
    print_header "Step 6/6: Installing project dependencies"
    
    log_info "Installing dependencies from ${REQUIREMENTS_FILE}"
    ${PYTHON_BIN} -m pip install -r "${REQUIREMENTS_FILE}"
    log_success "All dependencies installed successfully"
}

# Print completion message
print_completion() {
    print_header "Installation Complete"
    
    echo ""
    log_success "Environment setup completed successfully!"
    echo ""
    if [[ "${MODE}" == "venv" ]]; then
        echo "To activate the virtual environment, run:"
        echo "  source ${VENV_NAME}/bin/activate"
        echo ""
    else
        echo "You installed into the current environment."
        echo ""
    fi
    echo "To verify the installation, run:"
    echo "  ${PYTHON_BIN} -c 'import torch; print(torch.__version__)'"
    echo ""
}

# Error handler
error_handler() {
    local exit_code=$?
    log_error "Setup failed with exit code ${exit_code}"
    echo ""
    echo "Common fixes:"
    echo "  sudo apt install python3.12 python3.12-venv git"
    echo "  git submodule update --init --recursive"
    echo ""
    exit "${exit_code}"
}

# Main function
main() {
    trap error_handler ERR
    
    print_header "PettingLLMs Environment Setup"
    parse_args "$@"
    check_prerequisites

    if [[ "${MODE}" == "venv" ]]; then
        setup_venv
        # Once venv is activated, use its python
        PYTHON_BIN="python"
    else
        use_current_env
    fi

    init_submodules
    upgrade_pip
    if [[ "${INSTALL_PYTORCH}" -eq 1 ]]; then
        install_pytorch
    else
        log_warning "Skipping PyTorch installation (--skip-pytorch)"
    fi
    if [[ "${INSTALL_FLASH_ATTN}" -eq 1 ]]; then
        install_flash_attn
    else
        log_warning "Skipping flash-attn installation (--skip-flash-attn)"
    fi
    install_requirements
    ${PYTHON_BIN} -m pip install -e .
    print_completion
}

# Run main function
main "$@"
