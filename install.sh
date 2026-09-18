#!/bin/bash
set -euo pipefail

REPO="$(cd "$(dirname "$(readlink -f "$0")")" && pwd)"
USERNAME=ai_user
GROUP_NAME=ai_group
LEGACY_PATH="$HOME/workspace/docker-cibersecurity-config"

echo "==> Installing AI Agent Sandbox from: $REPO"

if ! command -v docker >/dev/null 2>&1; then
  echo "Error: docker not found in PATH." >&2
  exit 1
fi

echo "==> Ensuring container user/group ($USERNAME:$GROUP_NAME)"
if getent group "$GROUP_NAME" >/dev/null; then
  echo "    group $GROUP_NAME already exists"
else
  sudo addgroup "$GROUP_NAME"
  sudo adduser --ingroup "$GROUP_NAME" "$USERNAME"
fi
sudo usermod -aG "$GROUP_NAME" "$USER"

GROUP_ID="$(getent group "$GROUP_NAME" | cut -d: -f3)"
USER_ID="$(id -u "$USERNAME")"

if [ ! -d "$REPO/.llxprt-config" ] && [ -d "$REPO/.llxprt-config.example" ]; then
  echo "==> Creating .llxprt-config from example (edit your API key before first run)"
  cp -r "$REPO/.llxprt-config.example" "$REPO/.llxprt-config"
fi

if [ ! -d "$REPO/.opencode-config" ]; then
  echo "==> Creating .opencode-config"
  mkdir -p "$REPO/.opencode-config"
fi

echo "==> Setting config ownership"
sudo chown -R "$USER_ID:$GROUP_ID" "$REPO/.llxprt-config" "$REPO/.claude-config" "$REPO/.opencode-config"

echo "==> Building container image"
docker compose --file "$REPO/docker-compose.yml" build \
  --build-arg HOST_UID="$USER_ID" \
  --build-arg HOST_GID="$GROUP_ID"

if [ "$REPO" != "$LEGACY_PATH" ]; then
  echo "==> Linking $LEGACY_PATH -> $REPO (used by internal scripts)"
  mkdir -p "$(dirname "$LEGACY_PATH")"
  if [ -L "$LEGACY_PATH" ] || [ ! -e "$LEGACY_PATH" ]; then
    ln -sfn "$REPO" "$LEGACY_PATH"
  elif [ "$(readlink -f "$LEGACY_PATH")" != "$REPO" ]; then
    echo "Warning: $LEGACY_PATH exists and is not a link to this repo; leaving it untouched." >&2
  fi
fi

if [ -w /usr/local/bin ]; then
  BIN_DIR=/usr/local/bin
  SUDO=""
elif sudo -n true 2>/dev/null; then
  BIN_DIR=/usr/local/bin
  SUDO="sudo"
else
  BIN_DIR="$HOME/.local/bin"
  SUDO=""
  mkdir -p "$BIN_DIR"
fi

SHORTCUT="$BIN_DIR/sandbox-llm"
echo "==> Installing shortcut: $SHORTCUT"
TMP_SHORTCUT="$(mktemp)"
cat > "$TMP_SHORTCUT" <<EOF
#!/bin/bash
exec "$REPO/llxprt-terminal-script.sh" "\$@"
EOF
chmod +x "$TMP_SHORTCUT"
$SUDO install -m 0755 "$TMP_SHORTCUT" "$SHORTCUT"
rm -f "$TMP_SHORTCUT"

echo ""
echo "Done. Installed 'sandbox-llm' -> $SHORTCUT"
case ":$PATH:" in
  *":$BIN_DIR:"*) ;;
  *)
    echo ""
    echo "Note: $BIN_DIR is not on your PATH. Add this to your shell rc:"
    echo "    export PATH=\"$BIN_DIR:\$PATH\""
    ;;
esac
echo ""
echo "Usage:"
echo "    sandbox-llm                       # llxprt on current dir"
echo "    sandbox-llm ~/projects/my-app     # llxprt on a project"
echo "    sandbox-llm ~/projects/my-app -m claude"
echo "    sandbox-llm ~/projects/my-app -m opencode"
echo ""
echo "Re-login or run 'newgrp $GROUP_NAME' so group membership takes effect."
