#!/usr/bin/env bash
# Open WebUI を停止する。--all を付けると Ollama も停止する
#   ./scripts/stop.sh        Open WebUI のみ停止 (Ollama は他のツールから使えるよう残す)
#   ./scripts/stop.sh --all  このリポジトリの Ollama も停止してメモリを解放する
set -euo pipefail
# shellcheck source=scripts/lib.sh
. "$(dirname "$0")/lib.sh"
enable_error_report
load_env

if docker info >/dev/null 2>&1; then
  info "Open WebUI を停止します"
  compose down
  rm -f "${OPEN_WEBUI_MARKER}"
  ok "Open WebUI を停止しました (チャット履歴は Docker ボリュームに残ります)"
else
  warn "Docker Desktop が起動していないため、Open WebUI の停止を行えません"
fi

if [ "${1:-}" = "--all" ]; then
  stop_ollama
fi
