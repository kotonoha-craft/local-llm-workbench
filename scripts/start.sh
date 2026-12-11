#!/usr/bin/env bash
# Ollama (ホスト) と Open WebUI (Docker) を起動する
set -euo pipefail
# shellcheck source=scripts/lib.sh
. "$(dirname "$0")/lib.sh"
enable_error_report
load_env

docker info >/dev/null 2>&1 || die "Docker が起動していません。Docker Desktop を起動してください"

start_ollama

info "Open WebUI を起動します"
compose up -d
mkdir -p "${LOCAL_DIR}"
touch "${OPEN_WEBUI_MARKER}"

info "Open WebUI の起動を待っています (初回は1分ほどかかることがあります)"
for _ in $(seq 1 90); do
  if curl -fsS --max-time 2 "http://127.0.0.1:${OPEN_WEBUI_PORT}/health" >/dev/null 2>&1; then
    ok "起動しました → http://localhost:${OPEN_WEBUI_PORT}"
    echo "  モデルは「${MODEL_ALIAS}」を選んでください"
    exit 0
  fi
  sleep 2
done

warn "時間内に応答がありませんでした。ログを確認してください: docker compose logs -f open-webui"
exit 1
