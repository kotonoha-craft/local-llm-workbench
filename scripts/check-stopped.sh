#!/usr/bin/env bash
# ネットワークに戻す前に、ローカル LLM 関連のプロセスがすべて終了しているかを確認する
#
#   ./scripts/check-stopped.sh          確認だけ行う
#   ./scripts/check-stopped.sh --stop   すべて停止してから確認する
#
# verify-offline.sh と同じく、確認ごとに「確認内容」「実際に実行したコマンド」「出力と終了コード」
# 「判定」を表示し、最後に結果の一覧を表示します。NG が1つでもあれば終了コード 1 を返します。
set -uo pipefail
# shellcheck source=scripts/lib.sh
. "$(dirname "$0")/lib.sh"
load_env

DO_STOP=0
case "${1:-}" in
  --stop) DO_STOP=1 ;;
  "") ;;
  *) die "使い方: $0 [--stop]" ;;
esac

# ---------------------------------------------------------------
# 0. 停止 (--stop のときだけ)
# ---------------------------------------------------------------
if [ "${DO_STOP}" -eq 1 ]; then
  section "停止"
  run_check "Open WebUI とこのリポジトリの Ollama をすべて停止する" \
    "./scripts/stop.sh --all" \
    "rc_is 0" \
    "停止処理が完了しました" \
    "停止処理でエラーが発生しました (以降の確認で残っているものを確認してください)"
  sleep 2
fi

# ---------------------------------------------------------------
# 1. 専用の VS Code
# ---------------------------------------------------------------
section "専用の VS Code"

run_check "専用の VS Code (Cline を含む) が終了しているか" \
  "pgrep -lf -- '${VSCODE_USER_DATA_DIR}'" \
  "rc_not 0" \
  "専用の VS Code のプロセスはありません" \
  "専用の VS Code のプロセスが残っています。VS Code を終了 (Cmd+Q) してください"

# ---------------------------------------------------------------
# 2. Ollama
# ---------------------------------------------------------------
section "Ollama"

run_check "このリポジトリから起動した Ollama サーバーが残っていないか" \
  "test -f .local/ollama.pid && ps -o pid=,command= -p \"\$(cat .local/ollama.pid)\"" \
  "rc_not 0" \
  "このリポジトリの Ollama サーバーは停止しています" \
  "このリポジトリの Ollama サーバーが起動しています (./scripts/check-stopped.sh --stop で停止できます)"

run_check ".local/bin のプログラム (ollama・llama-server など) が動いていないか" \
  "pgrep -lf '${OLLAMA_BIN_DIR}/'" \
  "rc_not 0" \
  ".local/bin のプログラムは動いていません" \
  ".local/bin のプログラムが動いています"

run_check "ollama という名前のプロセスが残っていないか (このリポジトリ以外で起動したものも含む)" \
  "pgrep -lx ollama" \
  "rc_not 0" \
  "ollama のプロセスはありません" \
  "ollama のプロセスが残っています"

run_check "Ollama のメニューバーのアプリ (別にインストールしたもの) が起動していないか" \
  "pgrep -lx Ollama" \
  "rc_not 0" \
  "Ollama のアプリは起動していません" \
  "Ollama のアプリが起動しています。メニューバーから終了してください"

run_check "Ollama のポート (11434) を使っているプロセスがないか" \
  "lsof -nP -iTCP:11434 -sTCP:LISTEN" \
  "rc_not 0" \
  "11434 番ポートを使っているプロセスはありません" \
  "11434 番ポートを使っているプロセスがあります"

# ---------------------------------------------------------------
# 3. Open WebUI
# ---------------------------------------------------------------
section "Open WebUI"

# start.sh で Open WebUI を起動した記録が残っている (stop.sh で停止していない) ときだけ、
# Docker Desktop が応答しないことを NG とする。記録がなければ WARN (確認できないだけで問題はない)
if [ -f "${OPEN_WEBUI_MARKER}" ]; then
  DOCKER_LEVEL="required"
  DOCKER_NG_MSG="Docker Desktop が起動していないため、コンテナの状態を確認できません。Open WebUI を起動した記録が残っています。stop.sh を実行せずに Docker Desktop を終了した場合、次に起動したとき open-webui が自動で起動します。Docker Desktop を起動して ./scripts/check-stopped.sh --stop を実行してください"
else
  DOCKER_LEVEL="warn"
  DOCKER_NG_MSG="Docker Desktop が起動していないため、コンテナの状態を確認できません (このリポジトリから Open WebUI を起動した記録はないため、問題ありません)"
fi
run_check "Docker Desktop が応答するか (コンテナの状態を確認するために必要)" \
  "docker info --format 'Docker Engine {{.ServerVersion}}'" \
  "rc_is 0" \
  "Docker Desktop が応答しました" \
  "${DOCKER_NG_MSG}" \
  "${DOCKER_LEVEL}"

if [ "${LAST_STATUS}" = "OK" ]; then
  run_check "open-webui コンテナが残っていないか (停止中のものも含む)" \
    "docker ps -a --filter name=^open-webui\$ --format '{{.Names}}  {{.Status}}'" \
    "rc_is 0 && [ -z \"\${OUT}\" ]" \
    "open-webui コンテナはありません" \
    "open-webui コンテナが残っています (./scripts/stop.sh で削除してください)"
elif [ "${DOCKER_LEVEL}" = "warn" ]; then
  CHECK_NO=$((CHECK_NO + 1))
  echo
  hr
  printf '[確認 %d] %s\n' "${CHECK_NO}" "open-webui コンテナが残っていないか (停止中のものも含む)"
  print_status WARN "Docker Desktop が応答しないため確認できません (Open WebUI を起動した記録はありません)"
  record WARN "open-webui コンテナが残っていないか (停止中のものも含む)"
else
  skip_check "open-webui コンテナが残っていないか (停止中のものも含む)" \
    "Docker Desktop が応答しないため確認できません"
fi

run_check "Open WebUI のポート (${OPEN_WEBUI_PORT}) を使っているプロセスがないか" \
  "lsof -nP -iTCP:${OPEN_WEBUI_PORT} -sTCP:LISTEN" \
  "rc_not 0" \
  "${OPEN_WEBUI_PORT} 番ポートを使っているプロセスはありません" \
  "${OPEN_WEBUI_PORT} 番ポートを使っているプロセスがあります"

# ---------------------------------------------------------------
# 最終的な結果
# ---------------------------------------------------------------
print_summary

echo
echo "ブラウザで http://localhost:${OPEN_WEBUI_PORT} のタブを開いている場合は閉じてください (スクリプトでは確認できません)"
if [ "${NG_COUNT}" -eq 0 ]; then
  echo "ローカル LLM 関連のプロセスはすべて終了しています。ネットワークに戻して問題ありません"
else
  echo "終了していないものがあります。ネットワークに戻す前に対応してください"
  echo "  すべて停止する: ./scripts/check-stopped.sh --stop"
fi

[ "${NG_COUNT}" -eq 0 ]
