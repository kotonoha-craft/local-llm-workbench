#!/usr/bin/env bash
# このリポジトリの Ollama を操作するためのコマンド
#   使い方は通常の ollama コマンドと同じです
#     ./scripts/ollama.sh list
#     ./scripts/ollama.sh ps
#     ./scripts/ollama.sh run workbench-coder
#   /Applications などにある別の Ollama ではなく、.local/ の Ollama とモデルを使います
set -euo pipefail
# shellcheck source=scripts/lib.sh
. "$(dirname "$0")/lib.sh"

ollama "$@"
