#!/usr/bin/env bash
# 専用の VS Code と Cline のセットアップ (ネットワークに接続した状態で実行してください)
#   先に scripts/setup.sh を実行しておく必要があります。
#
#   1. VS Code がインストールされているかを確認
#   2. 専用の VS Code 用のフォルダ (.local/vscode) を作り、設定ファイルを配置
#   3. Cline を専用の VS Code にだけインストール (.local/vscode/extensions)
#
# 普段使っている VS Code の設定や拡張機能には一切触れません。
set -euo pipefail
# shellcheck source=scripts/lib.sh
. "$(dirname "$0")/lib.sh"
enable_error_report
load_env

echo "=============================================="
echo " local-llm-workbench: VS Code (Cline) のセットアップ"
echo "=============================================="

# ---------------------------------------------------------------
# 1. 確認
# ---------------------------------------------------------------
ollama_installed || die "Ollama がありません。先に ./scripts/setup.sh を実行してください"

CODE_CLI="$(code_cli_path)"
if [ -z "${CODE_CLI}" ]; then
  fail "VS Code が見つかりません"
  echo "  https://code.visualstudio.com から VS Code をダウンロードし、「アプリケーション」フォルダに入れてから再実行してください"
  exit 1
fi
ok "VS Code (${CODE_CLI})"
ok "VS Code のバージョン: $(code_cmd --version 2>/dev/null | head -n1 || true)"

if vscode_running; then
  die "専用の VS Code が起動しています。終了してから再実行してください"
fi

# ---------------------------------------------------------------
# 2. 専用の VS Code 用のフォルダと設定ファイル
# ---------------------------------------------------------------
mkdir -p "${VSCODE_USER_DATA_DIR}/User" "${VSCODE_EXTENSIONS_DIR}" "${CLINE_HOME_DIR}"
cp "${VSCODE_SETTINGS_SRC}" "${VSCODE_SETTINGS_DST}"
ok "設定ファイルを配置しました (config/vscode/settings.json → .local/vscode/user-data/User/settings.json)"

# ---------------------------------------------------------------
# 3. Cline のインストール
# ---------------------------------------------------------------
if [ -n "${CLINE_VERSION:-}" ]; then
  EXTENSION="${CLINE_EXTENSION_ID}@${CLINE_VERSION}"
else
  EXTENSION="${CLINE_EXTENSION_ID}"
fi
info "Cline (${EXTENSION}) を専用の VS Code にインストールします"
code_cmd --install-extension "${EXTENSION}" --force

echo
info "専用の VS Code にインストールされている拡張機能"
code_cmd --list-extensions --show-versions | sed 's/^/    /'

echo
ok "VS Code (Cline) のセットアップが完了しました"
echo "  起動: ./scripts/code.sh <開きたいディレクトリ>"
echo "  初回は README の「Cline の初回設定」に従って、Cline の接続先を Ollama に設定してください"
