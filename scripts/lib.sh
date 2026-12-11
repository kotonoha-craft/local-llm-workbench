#!/usr/bin/env bash
# 各スクリプトから読み込む共通処理 (macOS 標準の bash 3.2 でも動くように書いています)
#
# Ollama は /Applications ではなく、このリポジトリの .local/ に置いて動かします。
#   .local/bin/ollama      Ollama 本体 (setup.sh が GitHub の公式リリースからダウンロード)
#   .local/home/.ollama/   Ollama が使う設定・鍵などの置き場所 (HOME をここに向ける)
#   .local/models/         モデル本体 (OLLAMA_MODELS)
#   .local/logs/           サーバーのログ
# .local/ は .gitignore で Git の管理外にしています。

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LOCAL_DIR="${REPO_ROOT}/.local"

OLLAMA_BIN_DIR="${LOCAL_DIR}/bin"
OLLAMA_BIN="${OLLAMA_BIN_DIR}/ollama"
OLLAMA_HOME_DIR="${LOCAL_DIR}/home"
OLLAMA_MODELS_DIR="${LOCAL_DIR}/models"
OLLAMA_LOG_DIR="${LOCAL_DIR}/logs"
OLLAMA_LOG_FILE="${OLLAMA_LOG_DIR}/ollama.log"
OLLAMA_PID_FILE="${LOCAL_DIR}/ollama.pid"
# shellcheck disable=SC2034
OLLAMA_SERVER_JSON="${OLLAMA_HOME_DIR}/.ollama/server.json"
# shellcheck disable=SC2034
OLLAMA_RELEASE_API="https://api.github.com/repos/ollama/ollama/releases"
# shellcheck disable=SC2034
OLLAMA_ASSET_NAME="ollama-darwin.tgz"

# 専用の VS Code (scripts/code.sh で起動するもの)
#   .local/vscode/user-data   設定・状態 (--user-data-dir)
#   .local/vscode/extensions  拡張機能 (--extensions-dir)
#   .local/cline              Cline の設定・作業履歴 (CLINE_DIR)
VSCODE_DIR="${LOCAL_DIR}/vscode"
VSCODE_USER_DATA_DIR="${VSCODE_DIR}/user-data"
VSCODE_EXTENSIONS_DIR="${VSCODE_DIR}/extensions"
# shellcheck disable=SC2034
VSCODE_SETTINGS_SRC="${REPO_ROOT}/config/vscode/settings.json"
# shellcheck disable=SC2034
VSCODE_SETTINGS_DST="${VSCODE_USER_DATA_DIR}/User/settings.json"
CLINE_HOME_DIR="${LOCAL_DIR}/cline"
# shellcheck disable=SC2034
CLINE_EXTENSION_ID="saoudrizwan.claude-dev"
VSCODE_APP_CLI="/Applications/Visual Studio Code.app/Contents/Resources/app/bin/code"

# start.sh で Open WebUI を起動したことの記録 (stop.sh で削除する)
# shellcheck disable=SC2034
OPEN_WEBUI_MARKER="${LOCAL_DIR}/open-webui.running"

OLLAMA_LISTEN="127.0.0.1:11434"
OLLAMA_URL="http://${OLLAMA_LISTEN}"
# shellcheck disable=SC2034
SYSTEM_OLLAMA_APP="/Applications/Ollama.app"
MODEL_ALIAS="${MODEL_ALIAS:-workbench-coder}"

info()  { printf '\033[34m[INFO]\033[0m %s\n' "$*"; }
ok()    { printf '\033[32m[ OK ]\033[0m %s\n' "$*"; }
warn()  { printf '\033[33m[WARN]\033[0m %s\n' "$*"; }
fail()  { printf '\033[31m[FAIL]\033[0m %s\n' "$*"; }
die()   { fail "$*"; exit 1; }

# .env があれば読み込む
load_env() {
  if [ -f "${REPO_ROOT}/.env" ]; then
    set -a
    # shellcheck disable=SC1091
    . "${REPO_ROOT}/.env"
    set +a
  fi
  OPEN_WEBUI_PORT="${OPEN_WEBUI_PORT:-3000}"
  EMBEDDING_MODEL="${EMBEDDING_MODEL:-nomic-embed-text}"
}

ollama_installed() {
  [ -x "${OLLAMA_BIN}" ]
}

# このリポジトリの Ollama を、このリポジトリ専用の環境変数で実行する
#   HOME          → .local/home (~/.ollama の代わりに .local/home/.ollama を使わせる)
#   OLLAMA_MODELS → .local/models
#   OLLAMA_NO_CLOUD=1 → クラウドモデル・Web 検索を無効化
#   OLLAMA_HOST   → 127.0.0.1 のみで待ち受け
ollama() {
  ollama_installed || die "Ollama がありません。先に ./scripts/setup.sh を実行してください"
  env \
    HOME="${OLLAMA_HOME_DIR}" \
    OLLAMA_MODELS="${OLLAMA_MODELS_DIR}" \
    OLLAMA_NO_CLOUD=1 \
    OLLAMA_HOST="${OLLAMA_LISTEN}" \
    "${OLLAMA_BIN}" "$@"
}

ollama_is_up() {
  curl -fsS --max-time 2 "${OLLAMA_URL}/api/version" >/dev/null 2>&1
}

# このリポジトリから起動したサーバーの PID (動いていなければ空)
our_ollama_pid() {
  local pid
  [ -f "${OLLAMA_PID_FILE}" ] || return 0
  pid="$(cat "${OLLAMA_PID_FILE}")"
  if [ -n "${pid}" ] && kill -0 "${pid}" 2>/dev/null; then
    echo "${pid}"
  fi
}

# 11434 番ポートで待ち受けているプロセスの PID (いなければ空)
#   lsof は該当がないと終了コード 1 を返すため、|| true で正常終了扱いにする
#   (set -e のスクリプトから呼んでも止まらないようにするため)
port_owner_pid() {
  { lsof -nP -iTCP:11434 -sTCP:LISTEN -t 2>/dev/null || true; } | head -n1
}

# set -e のスクリプトが予期せず止まったときに、どこで止まったかを表示する
enable_error_report() {
  set -E
  trap 'fail "予期しないエラーで停止しました ($(basename "${BASH_SOURCE[0]:-$0}") ${LINENO} 行目: ${BASH_COMMAND})"' ERR
}

wait_for_ollama() {
  for _ in $(seq 1 30); do
    if ollama_is_up; then return 0; fi
    sleep 1
  done
  return 1
}

# このリポジトリの Ollama サーバーを起動する (起動済みなら何もしない)
start_ollama() {
  local pid owner
  pid="$(our_ollama_pid)"
  if [ -n "${pid}" ]; then
    wait_for_ollama || die "Ollama (PID: ${pid}) が応答しません。./scripts/stop.sh --all の後に再実行してください"
    ok "Ollama は起動しています (PID: ${pid})"
    return 0
  fi

  # 別の Ollama (/Applications の Ollama.app など) がポートを使っていないか
  owner="$(port_owner_pid)"
  if [ -n "${owner}" ]; then
    fail "11434 番ポートを別のプロセスが使っています (PID: ${owner})"
    ps -o pid=,command= -p "${owner}" 2>/dev/null | sed 's/^/    /'
    echo "    /Applications の Ollama.app などが起動している場合は、メニューバーから終了してから再実行してください"
    exit 1
  fi

  ollama_installed || die "Ollama がありません。先に ./scripts/setup.sh を実行してください"
  mkdir -p "${OLLAMA_HOME_DIR}/.ollama" "${OLLAMA_MODELS_DIR}" "${OLLAMA_LOG_DIR}"

  info "Ollama サーバーを起動します (ログ: .local/logs/ollama.log)"
  nohup env \
    HOME="${OLLAMA_HOME_DIR}" \
    OLLAMA_MODELS="${OLLAMA_MODELS_DIR}" \
    OLLAMA_NO_CLOUD=1 \
    OLLAMA_HOST="${OLLAMA_LISTEN}" \
    "${OLLAMA_BIN}" serve >> "${OLLAMA_LOG_FILE}" 2>&1 &
  echo $! > "${OLLAMA_PID_FILE}"

  wait_for_ollama || die "Ollama が起動しませんでした。ログを確認してください: ${OLLAMA_LOG_FILE}"
  ok "Ollama を起動しました (PID: $(cat "${OLLAMA_PID_FILE}"))"
}

# このリポジトリの Ollama サーバーを停止する
stop_ollama() {
  local pid
  pid="$(our_ollama_pid)"
  if [ -z "${pid}" ]; then
    rm -f "${OLLAMA_PID_FILE}"
    info "このリポジトリの Ollama は起動していません"
    return 0
  fi
  kill "${pid}" 2>/dev/null || true
  for _ in $(seq 1 15); do
    if ! kill -0 "${pid}" 2>/dev/null; then
      rm -f "${OLLAMA_PID_FILE}"
      ok "Ollama を停止しました"
      return 0
    fi
    sleep 1
  done
  warn "Ollama が終了しないため強制終了します"
  kill -9 "${pid}" 2>/dev/null || true
  rm -f "${OLLAMA_PID_FILE}"
}

# ---------------------------------------------------------------
# 確認の表示と判定 (verify-offline.sh / check-stopped.sh で共通)
#   確認ごとに「確認内容」「実際に実行したコマンド」「出力」「終了コード」「判定」を表示する
#   コマンドはリポジトリのディレクトリで bash -o pipefail -c '<表示したコマンド>' として実行する
# ---------------------------------------------------------------
# shellcheck disable=SC2034
CHECK_NO=0
RESULT_STATUS=()
RESULT_TITLE=()
OUT=""
RC=0
LAST_STATUS=""

hr() { printf '%s\n' "------------------------------------------------------------------------"; }
section() { echo; printf '\033[1m==== %s ====\033[0m\n' "$*"; }

# 判定に使う小さな関数 ($OUT と $RC を見る)
rc_is()     { [ "${RC}" -eq "$1" ]; }
rc_not()    { [ "${RC}" -ne "$1" ]; }
out_has()   { printf '%s\n' "${OUT}" | grep -Eq -- "$1"; }
out_lacks() { ! printf '%s\n' "${OUT}" | grep -Eq -- "$1"; }

print_status() {
  case "$1" in
    OK)   printf '\033[32m[ OK ]\033[0m %s\n' "$2" ;;
    NG)   printf '\033[31m[ NG ]\033[0m %s\n' "$2" ;;
    WARN) printf '\033[33m[WARN]\033[0m %s\n' "$2" ;;
    SKIP) printf '\033[90m[SKIP]\033[0m %s\n' "$2" ;;
    NA)   printf '\033[90m[ -- ]\033[0m %s\n' "$2" ;;
  esac
}

record() {
  RESULT_STATUS+=("$1")
  RESULT_TITLE+=("$2")
  # shellcheck disable=SC2034  # 呼び出し側のスクリプトで参照する
  LAST_STATUS="$1"
}

# run_check <確認内容> <実行するコマンド> <判定式> <OK のときの説明> <NG のときの説明> [warn]
#   判定式が成功すれば OK、失敗すれば NG (6 番目に warn を渡すと NG の代わりに WARN)
run_check() {
  local title="$1" cmd="$2" judge="$3" ok_msg="$4" ng_msg="$5" level="${6:-required}"
  CHECK_NO=$((CHECK_NO + 1))
  echo
  hr
  printf '[確認 %d] %s\n' "${CHECK_NO}" "${title}"
  printf '\033[36m$ %s\033[0m\n' "${cmd}"
  OUT="$(cd "${REPO_ROOT}" && bash -o pipefail -c "${cmd}" 2>&1)"
  RC=$?
  if [ -n "${OUT}" ]; then
    printf '%s\n' "${OUT}"
  else
    echo "(出力なし)"
  fi
  echo "(終了コード: ${RC})"
  if eval "${judge}"; then
    print_status OK "${ok_msg}"
    record OK "${title}"
  elif [ "${level}" = "warn" ]; then
    print_status WARN "${ng_msg}"
    record WARN "${title}"
  else
    print_status NG "${ng_msg}"
    record NG "${title}"
  fi
}

# skip_check <確認内容> <実行しない理由>
# na_check <確認内容> <対象外の理由>
#   今の使い方では関係のない確認。実行せず、NG にも数えない
na_check() {
  CHECK_NO=$((CHECK_NO + 1))
  echo
  hr
  printf '[確認 %d] %s\n' "${CHECK_NO}" "$1"
  print_status NA "対象外: $2"
  record NA "$1"
}

skip_check() {
  CHECK_NO=$((CHECK_NO + 1))
  echo
  hr
  printf '[確認 %d] %s\n' "${CHECK_NO}" "$1"
  print_status SKIP "$2"
  record SKIP "$1"
}

# 最終的な結果の一覧を表示する。NG と SKIP の件数を NG_COUNT に入れる
print_summary() {
  local i=0
  NG_COUNT=0
  echo
  hr
  printf '\033[1m[最終的な結果]\033[0m\n'
  while [ "${i}" -lt "${#RESULT_STATUS[@]}" ]; do
    print_status "${RESULT_STATUS[$i]}" "${RESULT_TITLE[$i]}"
    case "${RESULT_STATUS[$i]}" in NG|SKIP) NG_COUNT=$((NG_COUNT + 1)) ;; esac
    i=$((i + 1))
  done
  echo
  if [ "${NG_COUNT}" -eq 0 ]; then
    print_status OK "すべての確認に通りました"
  else
    print_status NG "NG または未実行 (SKIP) の確認が ${NG_COUNT} 件あります"
  fi
}

# VS Code のコマンド (code) の場所。PATH になければアプリ内のものを使う (見つからなければ空)
code_cli_path() {
  if command -v code >/dev/null 2>&1; then
    command -v code
  elif [ -x "${VSCODE_APP_CLI}" ]; then
    echo "${VSCODE_APP_CLI}"
  fi
}

# 専用の VS Code を、このリポジトリ用の環境変数とフォルダで実行する
#   DO_NOT_TRACK=1 / CLINE_TELEMETRY_DISABLED=1 → Cline のテレメトリをオフ
#   CLINE_DIR → Cline の設定・作業履歴を .local/cline に置く
code_cmd() {
  local cli
  cli="$(code_cli_path)"
  [ -n "${cli}" ] || die "VS Code が見つかりません。https://code.visualstudio.com からインストールしてください"
  env \
    DO_NOT_TRACK=1 \
    CLINE_TELEMETRY_DISABLED=1 \
    CLINE_DIR="${CLINE_HOME_DIR}" \
    "${cli}" \
    --user-data-dir "${VSCODE_USER_DATA_DIR}" \
    --extensions-dir "${VSCODE_EXTENSIONS_DIR}" \
    "$@"
}

# 専用の VS Code が動いているか (コマンドラインに .local/vscode/user-data を含むプロセスがあるか)
vscode_running() {
  pgrep -f -- "${VSCODE_USER_DATA_DIR}" >/dev/null 2>&1
}

compose() {
  docker compose --project-directory "${REPO_ROOT}" -f "${REPO_ROOT}/compose.yaml" "$@"
}
