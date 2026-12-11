#!/usr/bin/env bash
# 指定したディレクトリを、専用の VS Code (Cline 入り) で開く
#
#   ./scripts/code.sh <開きたいディレクトリ>
#
#   1. Ollama サーバーを起動する (Open WebUI は起動しない)
#   2. 専用の VS Code を起動し、指定したディレクトリを開く
#   3. 専用の VS Code が終了するまで待つ (このターミナルは開いたままにしてください)
#   4. 専用の VS Code が終了したら、Ollama を含むすべてのプロセスを停止し、
#      check-stopped.sh で停止したことを確認する
#
#   待っている間に Ctrl+C を押した場合や、このターミナルを閉じた場合も、すべて停止します。
#   専用の VS Code がすでに起動している場合は、そのウィンドウでディレクトリを開くだけで終了します
#   (停止は、最初に code.sh を実行したターミナルが行います)。
set -euo pipefail
# shellcheck source=scripts/lib.sh
. "$(dirname "$0")/lib.sh"
enable_error_report
load_env

[ $# -eq 1 ] || die "使い方: $0 <開きたいディレクトリ>"
[ -d "$1" ] || die "ディレクトリが見つかりません: $1"
TARGET_DIR="$(cd "$1" && pwd)"

# ---------------------------------------------------------------
# 確認
# ---------------------------------------------------------------
[ -n "$(code_cli_path)" ] || die "VS Code が見つかりません。https://code.visualstudio.com からインストールしてください"
if ! ls -d "${VSCODE_EXTENSIONS_DIR}/${CLINE_EXTENSION_ID}-"* >/dev/null 2>&1; then
  die "専用の VS Code に Cline がインストールされていません。先に ./scripts/setup-vscode.sh を実行してください"
fi

# 設定ファイルは起動のたびに読み込み直す (VS Code の画面で変えた設定はここで元に戻る)
mkdir -p "$(dirname "${VSCODE_SETTINGS_DST}")" "${CLINE_HOME_DIR}"
cp "${VSCODE_SETTINGS_SRC}" "${VSCODE_SETTINGS_DST}"
ok "設定ファイルを読み込みました (config/vscode/settings.json)"

# すでに起動している場合は、そのウィンドウで開くだけ
if vscode_running; then
  info "専用の VS Code はすでに起動しています。新しいウィンドウで ${TARGET_DIR} を開きます"
  code_cmd --new-window "${TARGET_DIR}"
  ok "開きました (終了時の停止は、最初に code.sh を実行したターミナルが行います)"
  exit 0
fi

# ---------------------------------------------------------------
# 起動
# ---------------------------------------------------------------
start_ollama

info "専用の VS Code で ${TARGET_DIR} を開きます"
code_cmd --new-window "${TARGET_DIR}"

# 起動したことを確認する (最大 30 秒待つ)
STARTED=0
for _ in $(seq 1 30); do
  if vscode_running; then STARTED=1; break; fi
  sleep 1
done
if [ "${STARTED}" -ne 1 ]; then
  warn "専用の VS Code のプロセスを確認できませんでした"
  echo "    Ollama は起動したままにしています。使い終わったら次を実行してください"
  echo "      ./scripts/check-stopped.sh --stop"
  exit 1
fi
ok "専用の VS Code を起動しました"

# ---------------------------------------------------------------
# 終了を待って、すべて停止する
# ---------------------------------------------------------------
SHUTDOWN_DONE=0
shutdown_all() {
  [ "${SHUTDOWN_DONE}" -eq 0 ] || return 0
  SHUTDOWN_DONE=1
  trap - INT TERM HUP
  echo
  "${REPO_ROOT}/scripts/check-stopped.sh" --stop
}
# shellcheck disable=SC2329  # trap から呼ばれる
on_signal() {
  echo
  warn "待機を中断しました。すべて停止します"
  if vscode_running; then
    warn "専用の VS Code はまだ起動しています。停止の確認では NG になるので、VS Code を終了してから ./scripts/check-stopped.sh を実行してください"
  fi
  set +e
  shutdown_all
  exit 130
}
trap on_signal INT TERM HUP

echo
info "専用の VS Code が終了するまで待っています (このターミナルは開いたままにしてください)"
echo "    VS Code を終了すると (Cmd+Q)、Ollama を含むすべてのプロセスを停止します"
while vscode_running; do
  sleep 2
done

echo
info "専用の VS Code が終了しました。すべて停止します"
set +e
shutdown_all
exit $?
