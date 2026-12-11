#!/usr/bin/env bash
# 初回セットアップ (ネットワークに接続した状態で実行してください)
#   1. 動作環境の確認 (macOS 14 以降 / Docker Desktop。Docker は Open WebUI を使う場合だけ必要) と .env の作成
#   2. Ollama (ollama-darwin.tgz) を GitHub の公式リリースからダウンロードし、
#      SHA-256 と Apple の署名を検証して .local/bin に配置
#   3. Ollama のクラウド機能を無効化して起動
#   4. モデルを選択してダウンロード、コンテキスト長を設定した別名モデルを作成
#   5. WEBUI_SECRET_KEY の生成と Open WebUI のイメージ取得
#
# Ollama のサーバーは、モデルのダウンロードのためにセットアップ中だけ一時的に起動し、
# 終了時 (成功・失敗・Ctrl+C による中断のいずれでも) に必ず停止します。
# ダウンロードしたものはすべてこのリポジトリの .local/ に置かれ、Git の管理外です。
set -euo pipefail
# shellcheck source=scripts/lib.sh
. "$(dirname "$0")/lib.sh"
enable_error_report

# 終了時の後片付け (成功・失敗・中断のいずれでも実行される)
#   - ダウンロード用の一時フォルダを削除する
#   - セットアップのために起動した Ollama サーバーを停止する
WORK_DIR=""
cleanup() {
  if [ -n "${WORK_DIR}" ]; then
    rm -rf "${WORK_DIR}"
  fi
  if [ -n "$(our_ollama_pid)" ]; then
    echo
    info "セットアップのために起動した Ollama サーバーを停止します"
    stop_ollama
  fi
}
trap cleanup EXIT
trap 'exit 130' INT TERM

echo "=============================================="
echo " local-llm-workbench セットアップ"
echo "=============================================="

# ---------------------------------------------------------------
# 1. 環境の確認と .env の作成
# ---------------------------------------------------------------
[ "$(uname -s)" = "Darwin" ] || die "このリポジトリは macOS 向けです"
if [ "$(uname -m)" != "arm64" ]; then
  warn "Apple Silicon 以外の Mac では Metal GPU による高速化が効きません"
fi
MACOS_MAJOR="$(sw_vers -productVersion | cut -d. -f1)"
[ "${MACOS_MAJOR}" -ge 14 ] || die "macOS 14 以降が必要です (現在: $(sw_vers -productVersion))"
ok "macOS $(sw_vers -productVersion)"

# Docker Desktop は Open WebUI (A. チャットで使う) にだけ必要。なければ Open WebUI の準備を飛ばす
DOCKER_OK=0
if ! command -v docker >/dev/null 2>&1; then
  warn "Docker が見つかりません。Open WebUI の準備は行いません (VS Code だけで使う場合は不要です)"
elif ! docker info >/dev/null 2>&1; then
  warn "Docker Desktop が起動していません。Open WebUI の準備は行いません (Open WebUI を使う場合は、Docker Desktop を起動して再実行してください)"
elif ! docker compose version >/dev/null 2>&1; then
  warn "docker compose が使えません。Open WebUI の準備は行いません (Docker Desktop を更新してください)"
else
  DOCKER_OK=1
  ok "Docker"
fi

if [ ! -f "${REPO_ROOT}/.env" ]; then
  cp "${REPO_ROOT}/.env.example" "${REPO_ROOT}/.env"
  ok ".env を作成しました"
fi
load_env

# ---------------------------------------------------------------
# 2. Ollama のダウンロードと配置 (.local/bin/ollama)
#    GitHub の公式リリースから ollama-darwin.tgz を取得し、
#    SHA-256 と Apple の署名を検証してから展開する
# ---------------------------------------------------------------
mkdir -p "${LOCAL_DIR}"

# JSON から値を取り出す (macOS 標準の plutil を使用。見つからなければ空)
json_get() {
  plutil -extract "$2" raw -o - "$1" 2>/dev/null || true
}

if ollama_installed; then
  ok "Ollama はダウンロード済みです (.local/bin/ollama)"
else
  if [ -n "${OLLAMA_VERSION:-}" ]; then
    RELEASE_URL="${OLLAMA_RELEASE_API}/tags/${OLLAMA_VERSION}"
    info "Ollama ${OLLAMA_VERSION} のリリース情報を取得します"
  else
    RELEASE_URL="${OLLAMA_RELEASE_API}/latest"
    info "Ollama の最新リリースの情報を取得します"
  fi

  WORK_DIR="$(mktemp -d /tmp/ollama-download.XXXXXX)"
  RELEASE_JSON="${WORK_DIR}/release.json"
  curl -fsSL -H "Accept: application/vnd.github+json" -o "${RELEASE_JSON}" "${RELEASE_URL}" \
    || die "リリース情報を取得できませんでした (${RELEASE_URL})"

  TAG="$(json_get "${RELEASE_JSON}" tag_name)"
  ASSET_URL=""
  ASSET_DIGEST=""
  i=0
  while :; do
    NAME="$(json_get "${RELEASE_JSON}" "assets.${i}.name")"
    [ -n "${NAME}" ] || break
    if [ "${NAME}" = "${OLLAMA_ASSET_NAME}" ]; then
      ASSET_URL="$(json_get "${RELEASE_JSON}" "assets.${i}.browser_download_url")"
      ASSET_DIGEST="$(json_get "${RELEASE_JSON}" "assets.${i}.digest")"
      break
    fi
    i=$((i + 1))
  done
  [ -n "${ASSET_URL}" ] || die "${TAG} のリリースに ${OLLAMA_ASSET_NAME} が見つかりませんでした"

  info "${OLLAMA_ASSET_NAME} (${TAG}) をダウンロードします"
  ARCHIVE="${WORK_DIR}/${OLLAMA_ASSET_NAME}"
  curl -fL --progress-bar -o "${ARCHIVE}" "${ASSET_URL}"

  # SHA-256 の照合 (GitHub がリリースの添付ファイルごとに公開している値と比べる)
  case "${ASSET_DIGEST}" in
    sha256:*)
      EXPECTED="${ASSET_DIGEST#sha256:}"
      ACTUAL="$(shasum -a 256 "${ARCHIVE}" | awk '{print $1}')"
      [ "${EXPECTED}" = "${ACTUAL}" ] || die "SHA-256 が一致しません。ダウンロードを中止しました"
      ok "SHA-256 を照合しました (${ACTUAL})"
      ;;
    *)
      warn "このリリースには SHA-256 の情報がないため、照合を省略します (署名の検証は行います)"
      ;;
  esac

  # 展開して Apple の署名を検証する
  EXTRACT_DIR="${WORK_DIR}/extract"
  mkdir -p "${EXTRACT_DIR}"
  tar -xzf "${ARCHIVE}" -C "${EXTRACT_DIR}"
  [ -f "${EXTRACT_DIR}/ollama" ] || die "アーカイブの中に ollama が見つかりませんでした"

  if ! codesign --verify --strict "${EXTRACT_DIR}/ollama" 2>/dev/null; then
    die "署名の検証に失敗しました。ダウンロードしたファイルは使用しません"
  fi
  TEAM_ID="$(codesign -dv "${EXTRACT_DIR}/ollama" 2>&1 | awk -F= '/^TeamIdentifier=/ {print $2}' || true)"
  ok "Apple の署名を確認しました (TeamIdentifier: ${TEAM_ID:-不明})"

  # 検証が済んだものだけを .local/bin に配置する (アーカイブの中身をそのまま置く)
  mkdir -p "${OLLAMA_BIN_DIR}"
  cp -R "${EXTRACT_DIR}/." "${OLLAMA_BIN_DIR}/"
  chmod +x "${OLLAMA_BIN}"
  ok "Ollama ${TAG} を .local/bin に配置しました"
fi
ok "Ollama ($(ollama --version 2>/dev/null | tail -n1 || true))"

# ---------------------------------------------------------------
# 3. クラウド機能の無効化と起動
# ---------------------------------------------------------------
# 起動時の環境変数 OLLAMA_NO_CLOUD=1 に加え、設定ファイルでも無効化しておく
mkdir -p "$(dirname "${OLLAMA_SERVER_JSON}")"
if [ ! -f "${OLLAMA_SERVER_JSON}" ]; then
  cp "${REPO_ROOT}/config/ollama-server.json" "${OLLAMA_SERVER_JSON}"
  ok "クラウド機能を無効化する設定を作成しました (.local/home/.ollama/server.json)"
fi

# モデルのダウンロードにはサーバーが必要なため、ここで一時的に起動する (終了時に cleanup で停止)
# すでに起動している場合は、設定を確実に反映するため起動し直す
if [ -n "$(our_ollama_pid)" ]; then
  stop_ollama
fi
info "モデルのダウンロードのため、Ollama サーバーを一時的に起動します (セットアップの終了時に停止します)"
start_ollama

if grep -qi "cloud disabled: true" "${OLLAMA_LOG_FILE}" 2>/dev/null; then
  ok "ログでクラウド無効化を確認しました"
else
  warn "ログでクラウド無効化を確認できませんでした。後で scripts/verify-offline.sh を実行してください"
fi

# ---------------------------------------------------------------
# 4. モデルの選択とダウンロード (.local/models に保存)
# ---------------------------------------------------------------
echo
echo "使用するコーディング用モデルを選んでください (メモリ 64GB を想定)"
echo "  1) qwen3-coder:30b    約19GB  余裕を持って動く。最初はこれがおすすめ"
echo "  2) qwen3-coder-next   約52GB  より高性能。メモリはかなりぎりぎり (README の注意を参照)"
echo "  3) その他 (Ollama のモデル名を入力)"
printf '番号を入力 [1]: '
read -r choice
case "${choice:-1}" in
  1) BASE_MODEL="qwen3-coder:30b" ;;
  2) BASE_MODEL="qwen3-coder-next" ;;
  3) printf 'モデル名: '; read -r BASE_MODEL ;;
  *) die "1〜3 で選んでください" ;;
esac
[ -n "${BASE_MODEL}" ] || die "モデル名が空です"

echo
echo "コンテキスト長 (一度に扱えるトークン数) を入力してください"
echo "  大きいほど多くのコードを読めますが、メモリを多く使います"
echo "  目安: 32768 (標準) / 65536 (大きめ。30b モデル向け)"
printf 'コンテキスト長 [32768]: '
read -r NUM_CTX
NUM_CTX="${NUM_CTX:-32768}"
case "${NUM_CTX}" in
  ''|*[!0-9]*) die "数字で入力してください" ;;
esac

info "${BASE_MODEL} をダウンロードします (サイズが大きいため時間がかかります)"
ollama pull "${BASE_MODEL}"

# コンテキスト長を固定した別名モデルを作る (Open WebUI などからはこの名前で選ぶ)
MODELFILE="${LOCAL_DIR}/Modelfile"
cat > "${MODELFILE}" <<EOF
FROM ${BASE_MODEL}
PARAMETER num_ctx ${NUM_CTX}
EOF
ollama create "${MODEL_ALIAS}" -f "${MODELFILE}"
ok "モデル ${MODEL_ALIAS} (元: ${BASE_MODEL} / num_ctx: ${NUM_CTX}) を作成しました"

# ---------------------------------------------------------------
# 5. WEBUI_SECRET_KEY の生成と Open WebUI の準備
# ---------------------------------------------------------------
if ! grep -Eq '^WEBUI_SECRET_KEY=.+' "${REPO_ROOT}/.env"; then
  SECRET="$(openssl rand -hex 32)"
  if grep -q '^WEBUI_SECRET_KEY=' "${REPO_ROOT}/.env"; then
    sed -i '' "s/^WEBUI_SECRET_KEY=.*/WEBUI_SECRET_KEY=${SECRET}/" "${REPO_ROOT}/.env"
  else
    printf '\nWEBUI_SECRET_KEY=%s\n' "${SECRET}" >> "${REPO_ROOT}/.env"
  fi
  ok "WEBUI_SECRET_KEY を生成して .env に書き込みました"
fi
load_env

info "文書の埋め込み用モデル ${EMBEDDING_MODEL} をダウンロードします"
ollama pull "${EMBEDDING_MODEL}"

if [ "${DOCKER_OK}" -eq 1 ]; then
  info "Open WebUI のイメージを取得します"
  compose pull
else
  warn "Docker Desktop が使えないため、Open WebUI のイメージの取得を飛ばしました"
fi

echo
ok "セットアップが完了しました"
echo "  起動:           ./scripts/start.sh"
echo "  オフライン確認: ./scripts/verify-offline.sh"
# この後、終了時の cleanup で Ollama サーバーを停止する
