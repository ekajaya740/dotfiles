#!/usr/bin/env bash
# pi-roam/install.sh — install Pi Roam and its wrapper, optionally.
#
# Pi Roam (Earendil) runs on Node, not Bun: its session workers and stores use
# Node-only APIs, and the CLI refuses any runtime reporting Node below 26.15.1
# (Bun reports 26.12 on 1.5). So this installs a pinned Node through mise and
# runs the package with it, never with the `node` a login shell happens to find.
set -euo pipefail

PI_ROAM_NODE_VERSION="${PI_ROAM_NODE_VERSION:-26.15.1}"
PI_ROAM_PACKAGE="${PI_ROAM_PACKAGE:-@earendil-works/pi-roam@1.12.0}"

info() { printf '\033[1;34m[INFO]\033[0m  %s\n' "$*"; }
ok()   { printf '\033[1;32m[ OK ]\033[0m  %s\n' "$*"; }
warn() { printf '\033[1;33m[WARN]\033[0m  %s\n' "$*"; }
err()  { printf '\033[1;31m[ERR ]\033[0m  %s\n' "$*" >&2; }

if ! command -v mise >/dev/null 2>&1; then
    err "mise is required to pin Node $PI_ROAM_NODE_VERSION"
    exit 1
fi

info "ensuring Node $PI_ROAM_NODE_VERSION via mise"
mise install "node@$PI_ROAM_NODE_VERSION" >/dev/null
NODE_DIR="$(mise where "node@$PI_ROAM_NODE_VERSION")"
NODE_BIN="$NODE_DIR/bin/node"
NPM_BIN="$NODE_DIR/bin/npm"
[[ -x "$NODE_BIN" ]] || { err "no node at $NODE_BIN"; exit 1; }
[[ -x "$NPM_BIN" ]] || { err "no npm at $NPM_BIN"; exit 1; }

info "installing $PI_ROAM_PACKAGE with $("$NODE_BIN" --version)"
# An inherited npm_config_prefix (vite-plus sets one) would install elsewhere;
# pin this one command to the Node we just resolved.
env -u npm_config_prefix -u NPM_CONFIG_PREFIX \
    "$NPM_BIN" install -g --prefix "$NODE_DIR" --allow-scripts=esbuild,protobufjs "$PI_ROAM_PACKAGE" >/dev/null
NPM_ROOT="$(env -u npm_config_prefix -u NPM_CONFIG_PREFIX "$NPM_BIN" root -g --prefix "$NODE_DIR" 2>/dev/null)"
case "$NPM_ROOT" in
    "$NODE_DIR"/*) ;;
    *)
        err "npm installed outside the pinned Node: root is $NPM_ROOT, wanted under $NODE_DIR"
        exit 1
        ;;
esac
ENTRY="$NPM_ROOT/@earendil-works/pi-roam/dist/pi-roam.js"
if [[ ! -f "$ENTRY" ]]; then
    err "package entry not found at $ENTRY"
    exit 1
fi

mkdir -p "$HOME/.local/bin"
WRAPPER="$HOME/.local/bin/pi-roam"
cat > "$WRAPPER" <<EOF
#!/bin/sh
# Managed by dotfiles/pi-roam/install.sh — Pi Roam needs Node >= $PI_ROAM_NODE_VERSION.
exec "$NODE_BIN" "$ENTRY" "\$@"
EOF
chmod +x "$WRAPPER"
ok "pi-roam wrapper at $WRAPPER (Node $("$NODE_BIN" --version))"

info "Pi Roam config: stow the pi-roam package (bootstrap does this)"
info "start it with: pi-roam"
