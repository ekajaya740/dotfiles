#!/usr/bin/env bash
# ─────────────────────────────────────────────────────────────
# dsh/install.sh — DeepSeek Harness desktop app (optional) + tracked config.
#
# Platform apps:
#   Linux  community Tauri build (dsh-tauri/deepseek-harness-desktop),
#          pinned AppImage, sha256-verified, wrapped so the desktop launch
#          reads ~/.config/dsh/env for provider keys.
#   macOS  official DeepSeek Harness .dmg (download.deepseek.com). Apple
#          Silicon only — DeepSeek ships no Intel or Linux desktop build.
#
# Harness config is COPIED, never stowed: dsh writes cordis.patch.yml with an
# atomic rename, which replaces a symlink instead of writing through it.
#
#   ./install.sh            install what is missing
#   ./install.sh --check    print actions, change nothing
#   ./install.sh --update   re-download the app, replace deployed config
#                           (an existing profile config is backed up first)
#   ./install.sh --web-only deploy web config and daemon; skip the desktop app
# ─────────────────────────────────────────────────────────────
set -euo pipefail

CHECK=false
UPDATE=false
WEB_ONLY=false
for arg in "$@"; do
    case "$arg" in
        --check) CHECK=true ;;
        --update) UPDATE=true ;;
        --web-only) WEB_ONLY=true ;;
        -h|--help)
            sed -n '2,20p' "$0" | sed 's/^# \{0,1\}//'
            exit 0
            ;;
        *) echo "unknown option: $arg" >&2; exit 2 ;;
    esac
done

REPO_DIR="$(cd -- "$(dirname -- "$0")/.." && pwd)"
VERSION="${DSH_TAURI_VERSION:-0.35.3}"

# sha256 of the pinned release assets, from the GitHub release page.
SHA_AMD64="55ee281ce42ddfa41e5cf3d9b6f1398d8977a44f812980ddcb6a44926f60b166"
SHA_AARCH64="adbc8a9f027319fc44231cecd8a57f77fb2a853042f54611054b64cd855c052d"

OPT_DIR="$HOME/.local/opt/deepseek-harness-desktop"
APP_IMAGE="$OPT_DIR/DeepSeek-Harness-Desktop.AppImage"
WRAPPER="$HOME/.local/bin/deepseek-harness-desktop"
ENTRY="$HOME/.local/share/applications/deepseek-harness-desktop.desktop"
ICON_DIR="$HOME/.local/share/icons/hicolor/256x256/apps"
ICON="$ICON_DIR/deepseek-harness-desktop.png"

info() { printf '\033[1;34m[INFO]\033[0m  %s\n' "$*"; }
ok()   { printf '\033[1;32m[ OK ]\033[0m  %s\n' "$*"; }
warn() { printf '\033[1;33m[WARN]\033[0m  %s\n' "$*"; }

run() {
    if $CHECK; then
        printf '  [dry-run] %s\n' "$*"
    else
        "$@"
    fi
}

download() { # download <url> <dest>
    curl -fsSL --retry 3 --connect-timeout 20 -o "$2" "$1"
}

install_linux() {
    local arch arch_name asset sha url tmp

    # The Tauri app reuses a system dsh when it finds one, but the distro CLI
    # refuses the Electron-managed `desktop` profile, so its internal plugin
    # install fails. Let the app manage its own core instead.
    if command -v pacman >/dev/null 2>&1 && pacman -Q deepseek-dsh >/dev/null 2>&1; then
        warn "the distro package deepseek-dsh conflicts with the desktop app:"
        warn "the app reuses it, and its CLI refuses the desktop profile."
        warn "remove it first:  sudo pacman -R deepseek-dsh"
        return 1
    fi

    arch=$(uname -m)
    case "$arch" in
        x86_64) arch_name=amd64; sha="$SHA_AMD64" ;;
        aarch64|arm64) arch_name=aarch64; sha="$SHA_AARCH64" ;;
        *) warn "no AppImage for architecture $arch"; return 1 ;;
    esac

    if [[ -x $APP_IMAGE ]] && ! $UPDATE; then
        ok "Linux app already installed: $APP_IMAGE"
    else
        asset="Deepseek.Harness.Desktop_${VERSION}_${arch_name}.AppImage"
        url="https://github.com/dsh-tauri/deepseek-harness-desktop/releases/download/v${VERSION}/${asset}"
        if $CHECK; then
            echo "  [dry-run] download $url -> $APP_IMAGE"
        else
            info "downloading DeepSeek Harness Desktop $VERSION ($arch_name)"
            tmp=$(mktemp)
            trap 'rm -f "$tmp"' RETURN
            download "$url" "$tmp"
            printf '%s  %s\n' "$sha" "$tmp" | sha256sum -c --quiet -
            mkdir -p "$OPT_DIR"
            mv "$tmp" "$APP_IMAGE"
            chmod +x "$APP_IMAGE"
            trap - RETURN
            ok "installed $APP_IMAGE"
        fi
    fi

    # Launcher: GUI launches do not inherit shell exports, so source the
    # machine-local env file (mode 600, never tracked) before starting the app.
    if [[ ! -f $WRAPPER ]] || $UPDATE; then
        if $CHECK; then
            echo "  [dry-run] write $WRAPPER"
        else
            mkdir -p "$(dirname "$WRAPPER")"
            cat >"$WRAPPER" <<'EOF'
#!/usr/bin/env bash
# DeepSeek Harness desktop launcher: hand the app the same provider keys a
# terminal would see. The file is machine-local and must stay mode 600.
if [ -f "$HOME/.config/dsh/env" ]; then
    set -a
    . "$HOME/.config/dsh/env"
    set +a
fi
# Run from the AppImage's extracted tree: no FUSE mount is needed, and the
# extracted directory is reused across launches.
export APPIMAGE_EXTRACT_AND_RUN=1
exec "${DSH_APPIMAGE:-$HOME/.local/opt/deepseek-harness-desktop/DeepSeek-Harness-Desktop.AppImage}" "$@"
EOF
            chmod +x "$WRAPPER"
            ok "wrote $WRAPPER"
        fi
    fi

    if [[ ! -f $ENTRY ]] || $UPDATE; then
        if $CHECK; then
            echo "  [dry-run] write $ENTRY"
        else
            mkdir -p "$(dirname "$ENTRY")"
            cat >"$ENTRY" <<EOF
[Desktop Entry]
Version=1.0
Name=DeepSeek Harness
Comment=DeepSeek Harness desktop app
Exec=$WRAPPER
Icon=deepseek-harness-desktop
Terminal=false
Type=Application
Categories=Development;
StartupNotify=true
EOF
            ok "wrote $ENTRY"
        fi
    fi

    # Icon: extract from the AppImage itself; the runtime unpacks without FUSE
    # for --appimage-extract. Non-fatal — the launcher works without an icon.
    if { [[ ! -f $ICON ]] || $UPDATE; } && ! $CHECK; then
        tmp=$(mktemp -d)
        if (cd "$tmp" && "$APP_IMAGE" --appimage-extract '*.png' >/dev/null 2>&1); then
            local biggest
            biggest=$(find "$tmp/squashfs-root" -name '*.png' -printf '%s %p\n' 2>/dev/null |
                sort -n | tail -1 | cut -d' ' -f2-)
            if [[ -n $biggest ]]; then
                mkdir -p "$ICON_DIR"
                cp "$biggest" "$ICON"
                gtk-update-icon-cache "$HOME/.local/share/icons/hicolor" >/dev/null 2>&1 || true
            fi
        fi
        rm -rf "$tmp"
    fi
}

install_macos() {
    local url tmp mnt src target name

    if [[ $(uname -m) != arm64 ]]; then
        warn "DeepSeek ships the desktop app for Apple Silicon only; no Intel build"
        return 1
    fi

    if [[ -d "/Applications/DeepSeek Harness.app" ]] && ! $UPDATE; then
        ok "macOS app already installed: /Applications/DeepSeek Harness.app"
        return 0
    fi

    # The official download is a moving "latest" URL and publishes no checksum;
    # that is DeepSeek's channel, not something this repo can pin.
    url="https://download.deepseek.com/desktop/dsh-latest-macos-arm64.dmg"
    if $CHECK; then
        echo "  [dry-run] download $url, copy its .app into /Applications"
        return 0
    fi

    tmp=$(mktemp -d)
    mnt="$tmp/mnt"
    mkdir -p "$mnt"
    info "downloading the official macOS app"
    download "$url" "$tmp/dsh.dmg"
    hdiutil attach -nobrowse -readonly -mountpoint "$mnt" "$tmp/dsh.dmg" >/dev/null
    trap 'hdiutil detach "$mnt" >/dev/null 2>&1 || true; rm -rf "$tmp"' EXIT

    src=$(find "$mnt" -maxdepth 1 -name '*.app' -print -quit)
    [[ -n $src ]] || { warn "no .app inside the disk image"; return 1; }
    name=$(basename "$src")

    target=/Applications
    [[ -w $target ]] || { target="$HOME/Applications"; mkdir -p "$target"; }

    rm -rf "${target:?}/$name"
    ditto "$src" "$target/$name"
    hdiutil detach "$mnt" >/dev/null
    rm -rf "$tmp"
    trap - EXIT
    ok "installed $target/$name"
}

deploy_config() { # deploy_config <profile>
    local name="$1"
    local src="$REPO_DIR/dsh/.dsh/profiles/$name/cordis.patch.yml"
    local dst="$HOME/.dsh/profiles/$name/cordis.patch.yml"

    if [[ ! -f $src ]]; then
        warn "missing tracked config: $src"
        return 1
    fi
    if [[ -f $dst ]] && cmp -s "$src" "$dst"; then
        ok "profile $name config up to date"
        return 0
    fi
    if [[ -f $dst ]] && ! $UPDATE; then
        warn "profile $name config differs; kept local edits (use --update to replace)"
        return 0
    fi
    if $CHECK; then
        echo "  [dry-run] copy $src -> $dst"
        return 0
    fi
    mkdir -p "$(dirname "$dst")"
    if [[ -f $dst ]]; then
        cp "$dst" "$dst.bak.$(date +%Y%m%d-%H%M%S)"
    fi
    cp "$src" "$dst"
    ok "deployed profile $name config"
}

deploy_env_example() {
    local src="$REPO_DIR/dsh/.config/dsh/env.example"
    local dst="$HOME/.config/dsh/env.example"
    if [[ -f $dst ]] && cmp -s "$src" "$dst"; then
        return 0
    fi
    if $CHECK; then
        echo "  [dry-run] copy $src -> $dst"
        return 0
    fi
    mkdir -p "$(dirname "$dst")"
    cp "$src" "$dst"
}

deploy_daemon() {
    local unit_src="$REPO_DIR/dsh/systemd/dsh-web.service"
    local unit="$HOME/.config/systemd/user/dsh-web.service"
    local helper_src="$REPO_DIR/dsh/bin/dsh-web-url"
    local helper="$HOME/.local/bin/dsh-web-url"

    # The unit's ExecStart is the mise shim installed by bootstrap's pin.
    # Deploying it without that binary would only produce a failing unit.
    if [[ ! -x "$HOME/.local/share/mise/shims/dsh" ]]; then
        warn "dsh CLI not found at ~/.local/share/mise/shims/dsh; skipping dsh-web"
        warn "install it with: mise use -g npm:@deepseek-ai/dsh@0.3.0-rc.4"
        return 0
    fi

    if [[ -f $unit ]] && cmp -s "$unit_src" "$unit" && ! $UPDATE; then
        ok "dsh-web.service up to date"
    elif $CHECK; then
        echo "  [dry-run] copy $unit_src -> $unit"
    else
        mkdir -p "$(dirname "$unit")"
        cp "$unit_src" "$unit"
        ok "deployed dsh-web.service"
    fi

    if [[ -f $helper ]] && cmp -s "$helper_src" "$helper" && ! $UPDATE; then
        :
    elif $CHECK; then
        echo "  [dry-run] copy $helper_src -> $helper"
    else
        mkdir -p "$(dirname "$helper")"
        cp "$helper_src" "$helper"
        chmod +x "$helper"
    fi

    if $CHECK; then
        echo "  [dry-run] systemctl --user daemon-reload"
    elif command -v systemctl >/dev/null 2>&1; then
        systemctl --user daemon-reload || warn "systemctl --user daemon-reload failed"
    fi
}

deploy_archive() {
    local src dst mode spec rest

    for spec in \
        "$REPO_DIR/dsh/bin/ai-session-archive:$HOME/.local/bin/ai-session-archive:755" \
        "$REPO_DIR/dsh/bin/ai-session-notion.py:$HOME/.local/bin/ai-session-notion.py:755" \
        "$REPO_DIR/dsh/systemd/ai-session-archive.service:$HOME/.config/systemd/user/ai-session-archive.service:644" \
        "$REPO_DIR/dsh/systemd/ai-session-archive.timer:$HOME/.config/systemd/user/ai-session-archive.timer:644"; do
        src="${spec%%:*}"
        rest="${spec#*:}"
        dst="${rest%:*}"
        mode="${rest##*:}"

        if [[ -f $dst ]] && cmp -s "$src" "$dst" && ! $UPDATE; then
            ok "$(basename "$dst") up to date"
        elif $CHECK; then
            echo "  [dry-run] copy $src -> $dst"
        else
            mkdir -p "$(dirname "$dst")"
            cp "$src" "$dst"
            chmod "$mode" "$dst"
            ok "deployed $(basename "$dst")"
        fi
    done

    if $CHECK; then
        echo "  [dry-run] systemctl --user daemon-reload"
    elif command -v systemctl >/dev/null 2>&1; then
        systemctl --user daemon-reload || warn "systemctl --user daemon-reload failed"
    fi
}

if $WEB_ONLY; then
    info "web-only: skipping the desktop app and its profile"
else
    case "$(uname -s)" in
        Linux) install_linux ;;
        Darwin) install_macos ;;
        *)
            warn "unsupported platform: $(uname -s)"
            exit 1
            ;;
    esac

    deploy_config desktop
fi

deploy_config web
deploy_env_example
deploy_daemon
deploy_archive

if ! $CHECK; then
    echo
    if ! $WEB_ONLY; then
        info "first launch downloads the Harness runtime; sign in with a DeepSeek"
        info "account or put OPENCODE_API_KEY in ~/.config/dsh/env (mode 600)."
    fi
    info "web daemon (optional): systemctl --user enable --now dsh-web, then dsh-web-url"
    info "session archive (optional): systemctl --user enable --now ai-session-archive.timer"
fi
