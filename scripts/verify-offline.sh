#!/usr/bin/env bash
# クラウドに送信しない設定になっているか、オフラインで動作するかを確認する
#
#   ./scripts/verify-offline.sh            設定の確認 (ネットワークに接続したままでよい)
#   ./scripts/verify-offline.sh --offline  設定の確認に加えて、この Mac が外部ネットワークに
#                                          つながっていないことと、その状態で動作することを確認する
#
# 確認ごとに「何を確認するか」「実際に実行したコマンド」「コマンドの出力と終了コード」「判定」を表示し、
# 最後に結果の一覧を表示します。NG が1つでもあれば終了コード 1 を返します。
#
# 使い方 (A. チャット / B. VS Code) に合わせて、次のように動きます。
#   - Ollama が起動していない場合は、確認のために一時的に起動し、終了時に停止する
#     (start.sh や code.sh で起動済みの場合は、そのまま残す)
#   - Open WebUI を使っていない場合 (start.sh で起動した記録がなく、コンテナも動いていない) は、
#     Open WebUI の確認を「対象外」として飛ばす (NG には数えない)
#
# 各コマンドはリポジトリのディレクトリで `bash -o pipefail -c '<表示したコマンド>'` として実行します。
# 表示しているコマンドが、そのまま実行されたコマンドです。
set -uo pipefail
# shellcheck source=scripts/lib.sh
. "$(dirname "$0")/lib.sh"
load_env

OFFLINE_MODE_CHECK=0
PASSIVE_OK=1
case "${1:-}" in
  --offline) OFFLINE_MODE_CHECK=1 ;;
  "") ;;
  *) die "使い方: $0 [--offline]" ;;
esac

# ---------------------------------------------------------------
# 準備: Ollama が起動していなければ、確認のために一時的に起動する
# ---------------------------------------------------------------
STARTED_FOR_CHECK=0
stop_if_started() {
  if [ "${STARTED_FOR_CHECK}" -eq 1 ]; then
    echo
    info "確認のために一時的に起動した Ollama サーバーを停止します"
    stop_ollama
  fi
}
trap stop_if_started EXIT
trap 'exit 130' INT TERM

if [ -z "$(our_ollama_pid)" ] && ! ollama_is_up; then
  section "準備"
  info "Ollama サーバーが起動していないため、確認のために一時的に起動します (確認の終了時に停止します)"
  start_ollama
  STARTED_FOR_CHECK=1
fi

# Open WebUI を使っているか (start.sh で起動した記録がある、またはコンテナが動いている)
WEBUI_IN_USE=0
if [ -f "${OPEN_WEBUI_MARKER}" ] || docker ps --format '{{.Names}}' 2>/dev/null | grep -qx open-webui; then
  WEBUI_IN_USE=1
fi
WEBUI_NA_REASON="Open WebUI を起動していないため (VS Code で使う場合は不要です。チャットで使う場合は ./scripts/start.sh の後に実行してください)"

# ---------------------------------------------------------------
# 1. Ollama の設定
# ---------------------------------------------------------------
section "Ollama の設定"

run_check "Ollama サーバーが応答するか" \
  "curl -sS --max-time 3 ${OLLAMA_URL}/api/version" \
  'rc_is 0 && out_has "\"version\""' \
  "Ollama サーバーが応答しました" \
  "Ollama サーバーが応答しません。./scripts/start.sh を実行してください"

run_check "このリポジトリの Ollama が、決められた環境変数で起動しているか" \
  "ps -E -ww -o command= -p \"\$(cat .local/ollama.pid)\" | tr ' ' '\\n' | grep -E '^(HOME|OLLAMA_[A-Z_]+)='" \
  "out_has '^OLLAMA_NO_CLOUD=1\$' && out_has '^OLLAMA_HOST=${OLLAMA_LISTEN}\$' && out_has '^OLLAMA_MODELS=${OLLAMA_MODELS_DIR}\$' && out_has '^HOME=${OLLAMA_HOME_DIR}\$'" \
  "OLLAMA_NO_CLOUD=1 / OLLAMA_HOST / OLLAMA_MODELS / HOME がすべて想定どおりです" \
  "環境変数が想定と異なります (./scripts/stop.sh --all の後に ./scripts/start.sh で起動し直してください)"

run_check "Ollama が 127.0.0.1 だけで待ち受けているか (LAN に公開していないか)" \
  "lsof -nP -iTCP:11434 -sTCP:LISTEN" \
  "rc_is 0 && out_has '127\\.0\\.0\\.1:11434' && out_lacks '(\\*|0\\.0\\.0\\.0|\\[::\\]):11434'" \
  "127.0.0.1:11434 だけで待ち受けています" \
  "待ち受けアドレスが想定と異なるか、Ollama が起動していません"

run_check "設定ファイルでクラウド機能が無効になっているか" \
  "cat .local/home/.ollama/server.json" \
  "rc_is 0 && out_has '\"disable_ollama_cloud\"[[:space:]]*:[[:space:]]*true'" \
  "disable_ollama_cloud が true です" \
  "disable_ollama_cloud が true になっていません (./scripts/setup.sh を実行してください)"

run_check "起動ログでクラウド機能の無効化が反映されているか" \
  "grep -i 'cloud disabled' .local/logs/ollama.log | tail -n 1" \
  "rc_is 0 && out_has '[Cc]loud disabled: true'" \
  "ログに「cloud disabled: true」があります" \
  "ログで確認できません (./scripts/stop.sh --all の後に ./scripts/start.sh で起動し直してください)"

run_check "ホームフォルダの ~/.ollama が作られていないか (.local の外にファイルを作っていないか)" \
  "ls -la ${HOME}/.ollama" \
  "rc_not 0" \
  "${HOME}/.ollama はありません" \
  "${HOME}/.ollama があります (以前インストールした Ollama のものなら問題ありません)" \
  warn

# ---------------------------------------------------------------
# 2. Open WebUI の設定
# ---------------------------------------------------------------
section "Open WebUI の設定"
if [ "${WEBUI_IN_USE}" -eq 1 ]; then

  run_check "open-webui コンテナが起動しているか" \
    "docker ps --filter name=^open-webui\$ --format '{{.Names}}  {{.Status}}'" \
    "rc_is 0 && out_has '^open-webui '" \
    "open-webui コンテナが起動しています" \
    "open-webui コンテナが起動していません (./scripts/start.sh を実行してください)"

  run_check "Open WebUI のポートが 127.0.0.1 だけに公開されているか" \
    "docker port open-webui 8080" \
    "rc_is 0 && out_has '^127\\.0\\.0\\.1:' && out_lacks '^(0\\.0\\.0\\.0|\\[::\\]|::):'" \
    "127.0.0.1 だけに公開されています" \
    "127.0.0.1 以外にも公開されているか、コンテナが起動していません"

  run_check "Open WebUI のオフライン・テレメトリ関連の設定" \
    "docker inspect -f '{{range .Config.Env}}{{println .}}{{end}}' open-webui | grep -E '^(OFFLINE_MODE|HF_HUB_OFFLINE|ENABLE_OPENAI_API|SCARF_NO_ANALYTICS|DO_NOT_TRACK|ANONYMIZED_TELEMETRY|ENABLE_WEB_SEARCH|ENABLE_COMMUNITY_SHARING|OLLAMA_BASE_URL)=' | sort" \
    "out_has '^OFFLINE_MODE=true\$' && out_has '^HF_HUB_OFFLINE=1\$' && out_has '^ENABLE_OPENAI_API=false\$' && out_has '^SCARF_NO_ANALYTICS=true\$' && out_has '^DO_NOT_TRACK=true\$' && out_has '^ANONYMIZED_TELEMETRY=false\$' && out_has '^ENABLE_WEB_SEARCH=false\$' && out_has '^ENABLE_COMMUNITY_SHARING=false\$'" \
    "オフライン・テレメトリ関連の設定がすべて想定どおりです" \
    "想定どおりでない設定があります (compose.yaml を確認し、./scripts/start.sh で起動し直してください)"

  run_check "Open WebUI が応答するか" \
    "curl -sS --max-time 5 http://127.0.0.1:${OPEN_WEBUI_PORT}/health" \
    "rc_is 0" \
    "Open WebUI が応答しました" \
    "Open WebUI が応答しません"

  run_check "Open WebUI のコンテナから、ホストの Ollama に接続できるか" \
    "docker exec open-webui curl -sS --max-time 5 http://host.docker.internal:11434/api/version" \
    'rc_is 0 && out_has "\"version\""' \
    "コンテナからホストの Ollama に接続できました" \
    "コンテナからホストの Ollama に接続できません"
else
  na_check "open-webui コンテナが起動しているか" "${WEBUI_NA_REASON}"
  na_check "Open WebUI のポートが 127.0.0.1 だけに公開されているか" "${WEBUI_NA_REASON}"
  na_check "Open WebUI のオフライン・テレメトリ関連の設定" "${WEBUI_NA_REASON}"
  na_check "Open WebUI が応答するか" "${WEBUI_NA_REASON}"
  na_check "Open WebUI のコンテナから、ホストの Ollama に接続できるか" "${WEBUI_NA_REASON}"
fi

# ---------------------------------------------------------------
# 専用の VS Code (setup-vscode.sh を実行している場合だけ)
# ---------------------------------------------------------------
if [ -d "${VSCODE_DIR}" ]; then
  section "専用の VS Code (Cline) の設定"

  run_check "専用の VS Code の設定ファイルが config/vscode/settings.json と同じか" \
    "diff config/vscode/settings.json .local/vscode/user-data/User/settings.json" \
    "rc_is 0" \
    "設定ファイルは同じです (自動アップデート・テレメトリはオフ)" \
    "設定ファイルが異なります (./scripts/code.sh で起動すると読み込み直されます)"

  run_check "専用の VS Code に入っている拡張機能 (Cline だけか)" \
    "ls .local/vscode/extensions | grep -v '^extensions.json\$'" \
    "rc_is 0 && out_has '^${CLINE_EXTENSION_ID}-' && out_lacks '^github\\.copilot'" \
    "Cline がインストールされていて、GitHub Copilot は入っていません" \
    "Cline がインストールされていないか、GitHub Copilot が入っています"

  run_check "ホームフォルダの ~/.cline が作られていないか (Cline の設定が .local/cline に入っているか)" \
    "ls -la ${HOME}/.cline" \
    "rc_not 0" \
    "${HOME}/.cline はありません" \
    "${HOME}/.cline があります (以前インストールした Cline のものなら問題ありません)" \
    warn
fi

# ---------------------------------------------------------------
# 3. 外部ネットワークにつながっていないか (--offline のときだけ)
# ---------------------------------------------------------------
if [ "${OFFLINE_MODE_CHECK}" -eq 1 ]; then
  section "外部ネットワークにつながっていないか (外へ通信を出さない確認)"


  run_check "IPv4 のデフォルトルート (外へ出る経路) がないか" \
    "route -n get default" \
    "rc_not 0 || out_has 'not in table'" \
    "IPv4 のデフォルトルートはありません" \
    "IPv4 のデフォルトルートがあります (外部ネットワークにつながっている可能性があります)"
  [ "${LAST_STATUS}" = "OK" ] || PASSIVE_OK=0

  run_check "IPv6 のデフォルトルート (外へ出る経路) がないか" \
    "route -n get -inet6 default" \
    "rc_not 0 || out_has 'not in table'" \
    "IPv6 のデフォルトルートはありません" \
    "IPv6 のデフォルトルートがあります (外部ネットワークにつながっている可能性があります)"
  [ "${LAST_STATUS}" = "OK" ] || PASSIVE_OK=0

  run_check "macOS がネットワークに到達できないと判断しているか" \
    "scutil --nwi" \
    "rc_is 0 && out_lacks '\\(Reachable'" \
    "IPv4・IPv6 とも「Not Reachable」です" \
    "macOS は外部ネットワークに到達できると判断しています"
  [ "${LAST_STATUS}" = "OK" ] || PASSIVE_OK=0

  run_check "Wi-Fi がオフになっているか" \
    "networksetup -getairportpower \"\$(networksetup -listallhardwareports | awk '/^Hardware Port: Wi-Fi\$/ {getline; print \$2}')\"" \
    "rc_is 0 && out_has ': Off\$'" \
    "Wi-Fi はオフです" \
    "Wi-Fi がオンです"
  [ "${LAST_STATUS}" = "OK" ] || PASSIVE_OK=0

  run_check "有線 LAN・iPhone のテザリングなど、すべてのネットワークポートが非接続か" \
    "networksetup -listallhardwareports | awk '/^Hardware Port:/ {sub(/^Hardware Port: /, \"\"); port=\$0} /^Device:/ {print \$2 \"\\t\" port}' | while IFS=\$'\\t' read -r dev port; do printf '%-8s %-28s %s\\n' \"\$dev\" \"\$port\" \"\$(ifconfig \"\$dev\" 2>/dev/null | awk '/status:/ {print \$2}')\"; done" \
    "rc_is 0 && out_lacks '[[:space:]]active\$'" \
    "接続中 (active) のネットワークポートはありません" \
    "接続中 (active) のネットワークポートがあります"
  [ "${LAST_STATUS}" = "OK" ] || PASSIVE_OK=0

  section "外部への接続を実際に試す確認"
  if [ "${PASSIVE_OK}" -eq 1 ]; then
    run_check "DNS で外部のホスト名を引けないか" \
      "dscacheutil -q host -a name ollama.com" \
      "out_lacks 'ip_address'" \
      "名前解決できませんでした (DNS に到達できません)" \
      "名前解決できました (外部の DNS に到達できる可能性があります)"

    run_check "IP アドレスを直接指定しても外部に接続できないか (ホストから)" \
      "nc -z -G 5 1.1.1.1 443" \
      "rc_not 0" \
      "接続できませんでした" \
      "接続できました (外部ネットワークにつながっています)"

    run_check "HTTPS で ollama.com に接続できないか (ホストから)" \
      "curl -sS --max-time 5 -o /dev/null -w '%{http_code}\\n' https://ollama.com" \
      "rc_not 0" \
      "接続できませんでした" \
      "接続できました (外部ネットワークにつながっています)"

    if [ "${WEBUI_IN_USE}" -eq 1 ]; then
      run_check "HTTPS で ollama.com に接続できないか (Open WebUI のコンテナから)" \
        "docker exec open-webui curl -sS --max-time 5 -o /dev/null -w '%{http_code}\\n' https://ollama.com" \
        "rc_not 0" \
        "コンテナからも接続できませんでした" \
        "コンテナから接続できました (外部ネットワークにつながっています)"
    else
      na_check "HTTPS で ollama.com に接続できないか (Open WebUI のコンテナから)" "${WEBUI_NA_REASON}"
    fi
  else
    for t in "DNS で外部のホスト名を引けないか" \
             "IP アドレスを直接指定しても外部に接続できないか (ホストから)" \
             "HTTPS で ollama.com に接続できないか (ホストから)" \
             "HTTPS で ollama.com に接続できないか (Open WebUI のコンテナから)"; do
      skip_check "${t}" "前の確認でオフラインになっていないため、外へ通信が出ないよう実行しません"
    done
  fi

  # -------------------------------------------------------------
  # 4. オフラインの状態で動作するか
  # -------------------------------------------------------------
  section "オフラインの状態で動作するか"
  if [ "${PASSIVE_OK}" -eq 1 ]; then
    run_check "${MODEL_ALIAS} がチャットに応答するか (初回はモデルの読み込みに時間がかかります)" \
      "curl -sS --max-time 600 ${OLLAMA_URL}/api/chat -d '{\"model\":\"${MODEL_ALIAS}\",\"stream\":false,\"messages\":[{\"role\":\"user\",\"content\":\"Reply with only the word: OK\"}]}'" \
      "rc_is 0 && out_has '\"done\":[[:space:]]*true'" \
      "オフラインの状態で応答が返りました" \
      "応答が返りませんでした"

    run_check "埋め込み用モデル ${EMBEDDING_MODEL} が動くか (出力は先頭 300 文字だけ表示)" \
      "curl -sS --max-time 120 ${OLLAMA_URL}/api/embed -d '{\"model\":\"${EMBEDDING_MODEL}\",\"input\":\"offline test\"}' | head -c 300; echo" \
      "rc_is 0 && out_has '\"embeddings\"'" \
      "オフラインの状態で埋め込みを作成できました" \
      "埋め込みを作成できませんでした"

    run_check "モデルが GPU で動いているか" \
      "env HOME=.local/home OLLAMA_HOST=${OLLAMA_LISTEN} .local/bin/ollama ps" \
      "rc_is 0 && out_has '100% GPU'" \
      "GPU で動いています" \
      "一部が CPU で動いているか、モデルが読み込まれていません (README の「メモリの注意」を参照)" \
      warn
  else
    for t in "${MODEL_ALIAS} がチャットに応答するか" \
             "埋め込み用モデル ${EMBEDDING_MODEL} が動くか" \
             "モデルが GPU で動いているか"; do
      skip_check "${t}" "オフラインになっていないため実行しません (Wi-Fi をオフにして再実行してください)"
    done
  fi
fi

# ---------------------------------------------------------------
# 最終的な結果
# ---------------------------------------------------------------
print_summary

if [ "${OFFLINE_MODE_CHECK}" -eq 0 ]; then
  cat <<EOF

次の手順: Wi-Fi をオフにし、有線 LAN も外してから、次を実行してください
  ./scripts/verify-offline.sh --offline
EOF
elif [ "${PASSIVE_OK}" -eq 0 ]; then
  cat <<EOF

この Mac はまだ外部ネットワークにつながっている可能性があります。
Wi-Fi をオフにし、有線 LAN やテザリングも外してから、もう一度実行してください
  ./scripts/verify-offline.sh --offline
EOF
else
  if [ "${WEBUI_IN_USE}" -eq 1 ]; then
    echo
    echo "ブラウザでの確認 (ファイルを添付した質問など) は README の手順で行ってください。"
  fi
  cat <<EOF

ネットワークに戻す前に、次を実行してプロセスを終了してください
  ./scripts/check-stopped.sh --stop
EOF
fi

[ "${NG_COUNT}" -eq 0 ]
