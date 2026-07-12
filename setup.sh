#!/usr/bin/env bash

set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
cd "$ROOT"

fail() {
    printf 'Setup stopped: %s\n' "$1" >&2
    exit 1
}

need() {
    command -v "$1" >/dev/null 2>&1 || fail "$2"
}

[[ "$(uname -s)" == "Darwin" ]] || fail "Post in X currently supports macOS only."
[[ "$(uname -m)" == "arm64" ]] || fail "Post in X requires an Apple Silicon Mac."

MACOS_VERSION="$(sw_vers -productVersion)"
MACOS_MAJOR="${MACOS_VERSION%%.*}"
(( MACOS_MAJOR >= 14 )) || fail "macOS 14 or newer is required. Found $MACOS_VERSION."

xcode-select -p >/dev/null 2>&1 || fail "Install Xcode Command Line Tools with: xcode-select --install"
need git "Install Git before continuing."
need swift "Swift is missing. Install Xcode or Xcode Command Line Tools."
need python3 "Python 3 is missing. Install it before continuing."

printf 'Creating Python environment...\n'
python3 -m venv venv
./venv/bin/python -m pip install --upgrade pip
./venv/bin/python -m pip install -r requirements.txt

printf 'Installing Playwright Chromium...\n'
./venv/bin/playwright install chromium

if [[ ! -f voice/examples_master.jsonl ]]; then
    cp voice/examples_master.example.jsonl voice/examples_master.jsonl
    printf 'Created voice/examples_master.jsonl from the public example.\n'
fi

printf 'Running Python tests...\n'
./venv/bin/python -m unittest discover -s tests -v

printf 'Building the macOS app...\n'
swift build --package-path app -c release

cat <<'STEPS'

Setup finished.

Next:
  1. Authenticate a caption provider:
       codex login
       codex login status

     Or configure one of the API providers described in README.md.

  2. Create the local X browser profile:
       ./venv/bin/python login.py

  3. Install the development app:
       bash app/quick_install_dev.sh

  4. Launch it yourself from Applications when ready.
STEPS
