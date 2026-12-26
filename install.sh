#!/usr/bin/env bash
# Installs the latest wengine release for the current user (no root needed).
#   curl -fsSL https://raw.githubusercontent.com/raltdev/wallpaper-engine-linux/master/install.sh | bash
set -euo pipefail

REPO="raltdev/wallpaper-engine-linux"
ASSET="wengine-linux-x86_64.tar.gz"
BIN_DIR="$HOME/.local/bin"
DATA_DIR="${XDG_DATA_HOME:-$HOME/.local/share}"
UNIT_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/systemd/user"

die() { echo "error: $*" >&2; exit 1; }

main() {
    [ "$(id -u)" -ne 0 ] || die "run this as your regular user, not as root"
    [ "$(uname -s)-$(uname -m)" = "Linux-x86_64" ] || die "only Linux x86_64 is supported"
    for cmd in curl tar sha256sum install; do
        command -v "$cmd" >/dev/null || die "'$cmd' is required"
    done

    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' EXIT

    local base="https://github.com/$REPO/releases/latest/download"
    echo "Downloading the latest release..."
    curl -fsSL -o "$tmp/$ASSET" "$base/$ASSET" || die "download failed"

    # Releases before 0.4.1 have no checksum file
    if curl -fsSL -o "$tmp/SHA256SUMS" "$base/SHA256SUMS" 2>/dev/null; then
        (cd "$tmp" && sha256sum --check --ignore-missing --quiet SHA256SUMS) || die "checksum mismatch"
    fi

    mkdir "$tmp/pkg"
    tar -xzf "$tmp/$ASSET" -C "$tmp/pkg"

    mkdir -p "$BIN_DIR"
    for bin in wengine wengine-layer-player wengine-web-player wengine-ui; do
        [ -f "$tmp/pkg/$bin" ] || continue
        rm -f "$BIN_DIR/$bin" # replaces symlinks and running binaries safely
        install -m755 "$tmp/pkg/$bin" "$BIN_DIR/$bin"
    done

    if [ -f "$tmp/pkg/wengine.desktop" ]; then
        mkdir -p "$DATA_DIR/applications"
        sed "s|^Exec=wengine |Exec=$BIN_DIR/wengine |" "$tmp/pkg/wengine.desktop" \
            > "$DATA_DIR/applications/wengine.desktop"
    fi
    if [ -f "$tmp/pkg/wengine.svg" ]; then
        install -Dm644 "$tmp/pkg/wengine.svg" "$DATA_DIR/icons/hicolor/scalable/apps/wengine.svg"
    fi

    local missing
    missing=$( (ldd "$BIN_DIR"/wengine* 2>/dev/null || true) | awk '/not found/ {print $1}' | sort -u)
    if [ -n "$missing" ]; then
        echo "warning: missing system libraries, install them with your package manager:" >&2
        echo "$missing" >&2
        echo "(needed: mpv, gtk3, gtk-layer-shell, webkit2gtk-4.1)" >&2
    fi

    if command -v systemctl >/dev/null && systemctl --user show-environment >/dev/null 2>&1; then
        mkdir -p "$UNIT_DIR"
        if [ -f "$tmp/pkg/wengine.service" ]; then
            install -m644 "$tmp/pkg/wengine.service" "$UNIT_DIR/wengine.service"
        else
            curl -fsSL -o "$UNIT_DIR/wengine.service" \
                "https://raw.githubusercontent.com/$REPO/master/systemd/wengine.service"
        fi
        systemctl --user daemon-reload
        systemctl --user enable --quiet wengine
        systemctl --user restart wengine
        echo "Daemon enabled and started (systemctl --user status wengine)"
    else
        echo "systemd user session not available; start the daemon with: wengine daemon"
    fi

    echo "Installed to $BIN_DIR"
    case ":$PATH:" in
        *":$BIN_DIR:"*) ;;
        *) echo "note: add $BIN_DIR to your PATH" ;;
    esac
}

# Wrapped in a function so a truncated download never runs half a script
main "$@"
