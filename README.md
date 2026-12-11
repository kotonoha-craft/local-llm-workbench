# local-llm-workbench

ソースコードをクラウドに送らずに、**Mac の中だけで動く**コーディング支援用のローカル LLM 環境です。

- 推論エンジン: [Ollama](https://ollama.com) (GitHub の公式リリースからコマンド版をこのリポジトリ内にダウンロードし、ホストで実行。Metal GPU を使用)
- チャット画面: [Open WebUI](https://github.com/open-webui/open-webui) (Docker で起動)
- エディタ: [VS Code](https://code.visualstudio.com) ＋ [Cline](https://cline.bot) (このリポジトリ専用の VS Code として起動)
- モデル: セットアップ時に選択 (標準は Qwen3-Coder)

ネットワークを遮断した状態でも動作し、ネットワークに戻ったあとに会話がクラウドへ送られる仕組みを持たないように設定しています。

セットアップでダウンロードするもの (Ollama 本体・モデル・ログ・設定、専用の VS Code の設定と拡張機能) は、すべてクローンしたディレクトリ内の `.local/` に置かれます。`/Applications` やホームフォルダの `~/.ollama` には入らないようにしています。`.local/` は Git の管理外です。

### 使い方は2通り

| | A. チャットで使う | B. VS Code (Cline) で使う |
| --- | --- | --- |
| 用途 | ブラウザでローカル LLM と会話する | 指定したディレクトリのソースコードを Cline に読ませ、修正・実装・テスト作成をさせる |
| 起動するもの | Ollama ＋ Open WebUI | Ollama ＋ 専用の VS Code (Open WebUI は起動しない) |
| 起動 | `./scripts/start.sh` | `./scripts/code.sh <ディレクトリ>` |
| 停止 | `./scripts/stop.sh --all` など | **専用の VS Code を終了すると自動ですべて停止** |
| 準備 | `./scripts/setup.sh` | `./scripts/setup.sh` ＋ `./scripts/setup-vscode.sh` ＋ Cline の初回設定 |
| Docker Desktop | 必要 | 不要 |

どちらの使い方でも、手動ですべて停止して確認するには `./scripts/check-stopped.sh --stop` を使います。

---

## 構成

```
┌─────────────────────── macOS (ホスト) ───────────────────────┐
│                                                                │
│   ブラウザ ──▶ http://localhost:3000                           │
│                     │                                          │
│   ┌──── Docker ─────▼──────┐                                   │
│   │  Open WebUI            │                                   │
│   │  (127.0.0.1 のみ公開) │                                   │
│   └─────────┬──────────────┘                                   │
│             │ host.docker.internal:11434                       │
│             ▼                                                  │
│   Ollama (127.0.0.1:11434) ──▶ Metal GPU (Apple Silicon)     │
│   本体・モデル: <リポジトリ>/.local/                           │
└────────────────────────────────────────────────────────────────┘
```

### なぜ Ollama だけホストで動かすのか

Docker Desktop for Mac はコンテナを Linux の仮想マシン内で動かすため、**コンテナから Metal GPU を使えません**。
Ollama を Docker に入れると CPU だけで推論することになり、大幅に遅くなります。

一方、Open WebUI は画面を表示するだけで推論はしないため、Docker で動かしても速度に影響はありません。
Docker にしておくと、更新や削除が簡単で、Mac 本体の環境も汚れません。

### Ollama をリポジトリ内に置く仕組み

Ollama は、GitHub の公式リリースで、Mac 用のアプリとは別にコマンドだけの `ollama-darwin.tgz` も公開しています。
このリポジトリでは、`setup.sh` がこれをダウンロードして `.local/bin/ollama` に配置し、`ollama serve` で直接サーバーを起動します。
メニューバーのアプリは使わないため、自動起動や自動更新はありません。

起動するときに次の環境変数を渡すため、設定はこのリポジトリから起動した Ollama だけに効きます。

| 環境変数 | 値 | 目的 |
| --- | --- | --- |
| `HOME` | `.local/home` | Ollama が `~/.ollama` に作る設定や鍵を `.local/home/.ollama` に作らせる |
| `OLLAMA_MODELS` | `.local/models` | モデル本体の保存先 |
| `OLLAMA_NO_CLOUD` | `1` | クラウドモデル・Web 検索を無効化 |
| `OLLAMA_HOST` | `127.0.0.1:11434` | この Mac の中だけで待ち受ける |

Ollama を操作するときは、`ollama` コマンドの代わりに `./scripts/ollama.sh` を使います (使い方は同じです)。

```bash
./scripts/ollama.sh list   # このリポジトリにダウンロードしたモデルの一覧
./scripts/ollama.sh ps     # 読み込み中のモデルと GPU 利用率
```

---

## プライバシーの設計

| 対象 | 設定 | 目的 |
| --- | --- | --- |
| Ollama | 環境変数 `OLLAMA_NO_CLOUD=1` と、`.local/home/.ollama/server.json` の `"disable_ollama_cloud": true` | クラウドモデル・Web 検索を無効化 (二重に設定) |
| Ollama | `OLLAMA_HOST=127.0.0.1:11434` | LAN の他の端末からアクセスさせない |
| Ollama | メニューバーのアプリではなく、コマンド版を使う | 自動起動・自動更新をさせず、プロセスをスクリプトで管理する |
| Open WebUI | `OFFLINE_MODE=true` / `HF_HUB_OFFLINE=1` | バージョン確認・モデルの自動ダウンロードを停止 |
| Open WebUI | `SCARF_NO_ANALYTICS` / `DO_NOT_TRACK` / `ANONYMIZED_TELEMETRY` | 解析・テレメトリを無効化 |
| Open WebUI | `ENABLE_OPENAI_API=false` / `ENABLE_WEB_SEARCH=false` / `ENABLE_COMMUNITY_SHARING=false` | 外部サービスとの連携を無効化 |
| Open WebUI | 文書の埋め込みも Ollama で実行 | Hugging Face からのダウンロードを不要にする |
| Open WebUI | ポートは `127.0.0.1` のみに公開 | LAN の他の端末からアクセスさせない |
| VS Code | 普段の VS Code と分けた専用の VS Code (`--user-data-dir` / `--extensions-dir`) | 普段の VS Code に入っているクラウド型の AI 拡張機能などを動かさない |
| VS Code | `config/vscode/settings.json` で、自動アップデート・テレメトリ・組み込みの AI 機能・オンライン検索などをオフ | VS Code から外部への通信を減らす |
| Cline | 環境変数 `DO_NOT_TRACK=1` / `CLINE_TELEMETRY_DISABLED=1`、VS Code のテレメトリもオフ | Cline の利用状況の送信 (テレメトリ) を止める |
| Cline | 接続先は Ollama (`http://127.0.0.1:11434`) だけ | ソースコードや会話は Mac の外に出ない |

設定は `scripts/verify-offline.sh` で確認できます。`--offline` を付けると、この Mac が外部ネットワークにつながっていないことと、その状態で動作することまで確認します。

> **Cline について**: Cline の公式ドキュメントによると、テレメトリを止めても、ログイン・機能フラグ (feature flags) の確認・Cline 自身のプロバイダーへのリクエストのために、Cline のサーバーへ接続することがあります。
> このリポジトリでは Ollama を使うためログインと Cline のプロバイダーは使いませんが、機能フラグの確認はネットワークにつながっていれば行われる可能性があります (コードや会話は含まれません)。
> そのため、ネットワークを遮断して使ったあとは、専用の VS Code を終了してからネットワークに戻してください (`code.sh` を使えば、VS Code の終了と同時にすべて停止します)。

> **注意**: 設定でできるのは「アプリが外部へ送信しないようにする」ことです。
> より厳密に管理したい場合は、macOS のファイアウォールアプリ (LuLu、Little Snitch など) で Ollama と Docker の外向き通信を監視・遮断することを検討してください。

---

## 動作環境

- macOS 14 以降 (Apple Silicon)
- メモリ 32GB 以上 (64GB を推奨)
- [Docker Desktop](https://www.docker.com/products/docker-desktop/) (A. チャットで使う場合)
- [VS Code](https://code.visualstudio.com) (B. VS Code で使う場合。「アプリケーション」フォルダにインストール)
- 空きディスク容量: 選ぶモデルによって 25〜60GB 程度 (すべてリポジトリの `.local/` に保存されます)

Ollama は `setup.sh` が自動でダウンロードするため、事前のインストールは不要です。

---

## セットアップ

> セットアップの間はモデルとイメージをダウンロードするため、**ネットワークに接続した状態**で行ってください。

### 1. Docker Desktop をインストールして起動する (A. チャットで使う場合)

https://www.docker.com/products/docker-desktop/ からインストールし、起動しておきます。

### 2. リポジトリを取得する

```bash
git clone git@github.com:kotonoha-craft/local-llm-workbench.git
cd local-llm-workbench
chmod +x scripts/*.sh
```

### 3. セットアップスクリプトを実行する

```bash
./scripts/setup.sh
```

スクリプトは次の処理を順に行います。

1. Docker Desktop が使えるかを確認 (使えない場合は、最後の Open WebUI のイメージ取得だけを飛ばします)
2. GitHub の公式リリース (`github.com/ollama/ollama`) から `ollama-darwin.tgz` をダウンロードし、`.local/bin` に配置
   - GitHub が公開している SHA-256 とダウンロードしたファイルを照合し、さらに Apple の署名 (`codesign`) を検証します。どちらかに失敗したら中断し、ファイルは使いません
   - 標準では最新版を取得します。バージョンを固定したい場合は、`.env` の `OLLAMA_VERSION` にタグ (例: `v0.40.21`) を指定します
3. クラウド機能を無効にする設定を `.local/home/.ollama/server.json` に作成し、モデルのダウンロードのために Ollama サーバーを一時的に起動
4. コーディング用モデルを選択し、`.local/models` にダウンロード

   | 番号 | モデル | サイズ | 説明 |
   | --- | --- | --- | --- |
   | 1 | `qwen3-coder:30b` | 約19GB | 余裕を持って動く。**最初はこれがおすすめ** |
   | 2 | `qwen3-coder-next` | 約52GB | より高性能だが、64GB のメモリではかなりぎりぎり |
   | 3 | 任意 | - | Ollama のモデル名を入力 |

5. コンテキスト長を指定し、別名モデル `workbench-coder` を作成 (`.local/Modelfile` が生成されます)
6. `.env` を作成し、Open WebUI のセッション用の署名キー (`WEBUI_SECRET_KEY`) を `openssl rand -hex 32` で生成して書き込む
7. 文書の埋め込み用モデル `nomic-embed-text` をダウンロード
8. Open WebUI のイメージを取得

> `setup.sh` が起動した Ollama サーバーは、セットアップの終了時に自動で停止します。途中でエラーになった場合や、Ctrl+C で中断した場合も同じです。
> Ollama を使うときは、次の手順の `./scripts/start.sh` で起動してください。

> `/Applications` に Ollama.app がすでにインストールされていて起動している場合、同じポート (11434) を使うため、このリポジトリの Ollama を起動できません。
> スクリプトが検出してエラーを表示するので、メニューバーからその Ollama を終了してから再実行してください。

#### `workbench-coder` という別名モデルを作る理由

Ollama のモデルは、標準ではコンテキスト長 (一度に読めるトークン数) が小さめに設定されていることがあり、ソースコードを解析すると途中で内容を忘れてしまいます。
そこで、`PARAMETER num_ctx` を指定した別名モデルを作り、Open WebUI でも、Ollama の API を使う他のツールからでも、同じ設定で使えるようにしています。

```
# .local/Modelfile (setup.sh が生成。Git の管理外)
FROM qwen3-coder:30b
PARAMETER num_ctx 32768
```

### 4. 起動する

```bash
./scripts/start.sh
```

http://localhost:3000 を開き、最初に作成したアカウントが管理者になります (データはこの Mac の中だけに保存されます)。
モデルの一覧から **`workbench-coder`** を選んでください。

### 5. オフラインで動くことを確認する

確認は `scripts/verify-offline.sh` で行います。確認ごとに次の形で表示し、最後に結果の一覧を出します。

```
[確認 12] IPv4 のデフォルトルート (外へ出る経路) がないか
$ route -n get default                              ← 実際に実行したコマンド
route: writing to routing socket: not in table      ← コマンドの出力
(終了コード: 1)
[ OK ] IPv4 のデフォルトルートはありません           ← 判定
```

表示しているコマンドは説明用の文ではなく、実際に実行したコマンドそのものです。同じコマンドを手で実行して、結果を確かめることもできます。
判定は `[ OK ]` (問題なし) ・`[ NG ]` (問題あり) ・`[WARN]` (注意。結果には影響しない) ・`[SKIP]` (条件を満たさないため実行していない) ・`[ -- ]` (今の使い方では関係がないため対象外) のいずれかで、NG か SKIP が1つでもあれば終了コード 1 を返します。

`verify-offline.sh` は、`start.sh` や `code.sh` で起動する**前**でも**後**でも実行できます。

- Ollama が起動していない場合は、確認のために一時的に起動し、確認の終了時に停止します (`start.sh` や `code.sh` で起動済みの場合は、そのまま残します)。
- Open WebUI を起動していない場合 (VS Code で使う場合や、`start.sh` の前に実行した場合) は、Open WebUI の確認を対象外 (`[ -- ]`) として飛ばします。Open WebUI の設定まで確認したいときは、`start.sh` の後に実行してください。

ネットワークを遮断して使うときは、次の順番をおすすめします。

1. ネットワークを遮断する (Wi-Fi をオフにし、有線 LAN やテザリングも外す)
2. `./scripts/verify-offline.sh --offline` で、外部ネットワークにつながっていないことを確認する (必要な場合のみ)
3. `./scripts/start.sh` (チャットで使う) または `./scripts/code.sh <ディレクトリ>` (VS Code で使う) で起動する
4. 使い終わったら、`./scripts/check-stopped.sh --stop` (VS Code で使う場合は VS Code の終了時に自動で実行) で、すべて停止したことを確認してからネットワークに戻す

#### 5-1. 設定を確認する (ネットワークに接続したままでよい)

```bash
./scripts/verify-offline.sh
```

| 対象 | 確認すること |
| --- | --- |
| Ollama | サーバーが応答するか / `OLLAMA_NO_CLOUD=1` などの環境変数で起動しているか / `127.0.0.1` だけで待ち受けているか / 設定ファイルと起動ログでクラウド機能が無効か / ホームフォルダに `~/.ollama` が作られていないか |
| Open WebUI | コンテナが起動しているか / ポートが `127.0.0.1` だけに公開されているか / オフライン・テレメトリ関連の設定 / 画面が応答するか / コンテナからホストの Ollama に接続できるか |

#### 5-2. ネットワークを遮断して確認する

Wi-Fi をオフにし、有線 LAN やテザリングも外してから実行します。

```bash
./scripts/verify-offline.sh --offline
```

5-1 の確認に加えて、次の順に確認します。

1. **外へ通信を出さずに、オフラインかどうかを確認する**
   - IPv4・IPv6 のデフォルトルート (外へ出る経路) がないか (`route -n get default`)
   - macOS がネットワークに到達できないと判断しているか (`scutil --nwi`)
   - Wi-Fi がオフか (`networksetup -getairportpower`)
   - 有線 LAN・iPhone のテザリングなど、すべてのネットワークポートが非接続か (`networksetup` と `ifconfig`)
2. **外部への接続を実際に試し、失敗することを確認する** (1 がすべて OK のときだけ実行)
   - DNS で `ollama.com` を引けないか
   - IP アドレス (`1.1.1.1:443`) を直接指定しても接続できないか
   - HTTPS で `ollama.com` に接続できないか (Mac から・Open WebUI のコンテナから)
3. **オフラインの状態で動作するかを確認する** (1 がすべて OK のときだけ実行)
   - `workbench-coder` がチャットに応答するか
   - 埋め込み用モデル `nomic-embed-text` が動くか
   - モデルが GPU (`100% GPU`) で動いているか

> 1 で1つでも NG があれば、2 と 3 は実行しません (SKIP)。オンラインのまま 2 の接続テストを行って、外へ通信が出るのを避けるためです。

#### 5-3. ブラウザで確認する

スクリプトでは確認できない、画面からの操作を確認します (ネットワークは遮断したまま)。

1. ブラウザで http://localhost:3000 を再読み込みし、画面が表示されることを確認する
2. **チャットの確認**: `workbench-coder` を選び、次のように送る

   ```
   次の関数のテストコードを Vitest で書いてください。
   function add(a, b) { return a + b; }
   ```

   テストコードが返ってくれば成功です。
3. **ファイル添付の確認**: 手元のソースコードを1つ添付し、「このファイルが何をしているか説明して」と送る。
   内容に沿った説明が返ってくれば成功です。
4. ネットワークに戻す前に、次の [「5-4. ネットワークを遮断して使うときの注意」](#5-4-ネットワークを遮断して使うときの注意) に従ってプロセスを終了する

> **この確認でわかる範囲**: わかるのは「ネットワークがなくても動く」ことまでです。
> 「ネットワークに戻ったあとに何も送信されない」ことは、クラウド機能とテレメトリを無効にする設定で防いでいますが、この確認では証明できません。
> 通信を実際に確かめたい場合は、LuLu や Little Snitch などのファイアウォールアプリで、ネットワークに戻したときの Ollama と Docker の通信を監視してください。

#### 5-4. ネットワークを遮断して使うときの注意

> **完全にネットワークを遮断した状態で使用した場合は、ネットワークに戻す前に、ローカル LLM 関連のプロセス (Ollama と Open WebUI) がすべて終了していることを確認してください。**

次のスクリプトで、停止と確認をまとめて行えます。

```bash
./scripts/check-stopped.sh --stop   # すべて停止してから確認する
./scripts/check-stopped.sh          # 確認だけ行う
```

表示の形は `verify-offline.sh` と同じで、確認ごとに実際に実行したコマンド・出力・終了コード・判定を表示し、最後に結果の一覧を出します。NG か SKIP が1つでもあれば終了コード 1 を返します。

| 対象 | 確認すること | 実行するコマンド |
| --- | --- | --- |
| VS Code | 専用の VS Code (Cline を含む) が終了しているか | `pgrep -lf` (`.local/vscode/user-data`) |
| Ollama | このリポジトリから起動したサーバーが残っていないか | `ps` (`.local/ollama.pid` の PID) |
| Ollama | `.local/bin` のプログラム (`ollama`・`llama-server` など) が動いていないか | `pgrep -lf` |
| Ollama | `ollama` という名前のプロセスが残っていないか (このリポジトリ以外のものも含む) | `pgrep -lx ollama` |
| Ollama | 別にインストールした Ollama のアプリが起動していないか | `pgrep -lx Ollama` |
| Ollama | 11434 番ポートを使っているプロセスがないか | `lsof` |
| Open WebUI | Docker Desktop が応答するか | `docker info` |
| Open WebUI | `open-webui` コンテナが残っていないか (停止中のものも含む) | `docker ps -a` |
| Open WebUI | 3000 番ポートを使っているプロセスがないか | `lsof` |

> `stop.sh` を実行せずに Docker Desktop を終了すると、次に Docker Desktop を起動したときに Open WebUI が自動で起動します。
> Docker Desktop が停止しているとコンテナの状態を確認できません。`start.sh` で Open WebUI を起動した記録 (`.local/open-webui.running`。`stop.sh` で削除) が残っている場合は `[ NG ]` になるので、Docker Desktop を起動してから `./scripts/check-stopped.sh --stop` を実行してください。
> 記録がない場合 (VS Code だけで使った場合など) は `[WARN]` になり、結果には影響しません。

---

## VS Code (Cline) で使う

指定したディレクトリを、このリポジトリ専用の VS Code で開き、Cline からローカル LLM (`workbench-coder`) を使います。
DevContainer のように、普段の VS Code とは設定も拡張機能も分かれた環境です。

### 専用の VS Code とは

`scripts/code.sh` は、内部で VS Code を次の形で起動しています (VS Code 公式のコマンドラインオプションを使用)。

> **このコマンドは仕組みの説明のために載せているもので、自分で実行する必要はありません。**
> 起動は必ず `./scripts/code.sh <ディレクトリ>` で行ってください。このコマンドを直接実行すると、Ollama の起動・設定ファイルの読み込み直し・テレメトリをオフにする環境変数の受け渡し・VS Code の終了時の自動停止が行われません。

```bash
# code.sh が内部で実行しているコマンド (説明用)
code --user-data-dir .local/vscode/user-data \
     --extensions-dir .local/vscode/extensions \
     --new-window <ディレクトリ>
```

- `--user-data-dir` を分けると、普段の VS Code とは別の VS Code として起動します。設定・状態・拡張機能はすべて `.local/vscode/` の中にあり、普段の VS Code には影響しません。
- 拡張機能は Cline だけです。普段の VS Code に GitHub Copilot などが入っていても、専用の VS Code では動きません。
- 起動時に `DO_NOT_TRACK=1` / `CLINE_TELEMETRY_DISABLED=1` (Cline のテレメトリをオフ) と、`CLINE_DIR=.local/cline` (Cline の設定・作業履歴の保存先) を渡します。

### 設定ファイル (`config/vscode/settings.json`)

専用の VS Code の設定は `config/vscode/settings.json` で管理し、**起動のたびに読み込み直します** (`.local/vscode/user-data/User/settings.json` にコピーします)。
VS Code の画面で設定を変えても次の起動時に元に戻るため、設定を変えたい場合はこのファイルを編集してください。

| 設定 | 値 | 内容 |
| --- | --- | --- |
| `update.mode` | `"none"` | VS Code 本体を自動で更新しない |
| `extensions.autoUpdate` | `"off"` | 拡張機能 (Cline) を自動で更新しない (VS Code 1.125 以降は `"on"` / `"off"` で指定する。古い書き方の `false` は VS Code が自動で `"off"` に書き換える) |
| `extensions.autoCheckUpdates` | `false` | 拡張機能の更新を確認しない |
| `telemetry.telemetryLevel` | `"off"` | VS Code のテレメトリをオフ (Cline もこの設定に従う) |
| `chat.disableAIFeatures` | `true` | VS Code 組み込みの AI 機能 (GitHub Copilot) をオフ |
| そのほか | | 実験的機能・オンラインでの設定検索・npm や JSON スキーマの取得・型定義の自動取得・Git の自動フェッチなどをオフ |

### セットアップ (初回のみ)

`./scripts/setup.sh` を実行したあとに、ネットワークに接続した状態で実行します。

```bash
./scripts/setup-vscode.sh
```

1. VS Code がインストールされているかを確認
2. 専用の VS Code 用のフォルダ (`.local/vscode`) を作り、設定ファイルを配置
3. Cline を専用の VS Code にだけインストール

Cline は標準では最新版をインストールします。バージョンを固定したい場合は、`.env` の `CLINE_VERSION` にバージョン (例: `3.40.0`) を指定します。

### Cline の初回設定

専用の VS Code を初めて起動したときに、Cline の接続先を Ollama に設定します。設定は `.local/cline` に保存され、次回からは不要です。

> **重要: 初回設定では、必ず中身が空のディレクトリを開いてください。**
> 初回設定が終わるまでは、Cline の接続先がまだ決まっていません。設定の途中で誤ってクラウドのサービスを選んでしまっても、プロジェクトの情報が外部に送られることがないよう、空のディレクトリで行います。
> 普段のプロジェクトのディレクトリでは初回設定を行わないでください。

1. **空の作業ディレクトリを用意する**: リポジトリのディレクトリで、空のディレクトリ `tmp` を作ります (`tmp/` は `.gitignore` で Git の管理外にしています)。

   ```bash
   mkdir tmp
   ls -A tmp    # 何も表示されなければ空です
   ```

   すでに `tmp` があってファイルが入っている場合は、別の名前の空のディレクトリを作ってください。

2. **専用の VS Code を起動する**: 空の作業ディレクトリを指定して起動します。

   ```bash
   ./scripts/code.sh tmp
   ```

3. **フォルダを信頼する**: 「このフォルダ内のファイルの作成者を信頼しますか？」と確認されたら、「信頼する (Yes, I trust the authors)」を選びます。
   - 信頼しないを選ぶと制限モード (Restricted Mode) で開かれ、**Cline は無効になります** (拡張機能の画面に「Enable (Workspace)」と表示されます)。
   - 制限モードで開いてしまった場合は、左下またはタイトルバーの「Restricted Mode」をクリックして「Trust」を選びます。
4. 左のアクティビティバーの Cline のアイコンを開く
5. 「How will you use Cline?」と聞かれたら、**「Bring my own API key」** を選ぶ
   - Ollama を使う場合、API キーは不要です。この選択肢は「Cline のサービスを通さず、接続先を自分で指定する」という意味です。
   - ほかの選択肢 (Absolutely Free / ClinePass / Frontier Model) は、Cline のサービスを経由してクラウドのモデルを使うものです。ソースコードや会話が外部に送られるため、選ばないでください。
6. 設定 (歯車のアイコン) で、次のように設定する

   | 項目 | 値 |
   | --- | --- |
   | API Provider | `Ollama` |
   | Base URL | `http://127.0.0.1:11434` |
   | Model | `workbench-coder` |
   | Context Window | `setup.sh` で指定したコンテキスト長 (標準は `32768`) |

7. 設定の「General」で「Allow error and usage reporting」がオフになっていることを確認する (環境変数でもオフにしていますが、念のため)
8. 設定の「Features」(機能の設定) を、次のようにする

   | 設定 | 値 | 理由 |
   | --- | --- | --- |
   | Auto Compact | ON (デフォルト) | 会話が長くなったときに内容を整理する。処理は Mac の中で完結する |
   | **Web Search** | **OFF に変更** | Cline のサービスを経由して Web を検索する機能。Ollama では使えないが、外部と通信する機能なので明示的に OFF にする |
   | Cloud | OFF (デフォルト) | Cline のクラウドとの連携。使わない |
   | Feature Tips | OFF (デフォルト) | 使い方のヒントの表示 |
   | Background Edit | OFF (デフォルト) | ON にすると差分の画面を開かずにファイルを書き換える (実験的な機能)。変更を差分で確認するため OFF のまま |
   | Checkpoints | ON (デフォルト) | Cline が変更する前の状態を保存し、あとから戻せるようにする |
   | Hooks | ON (デフォルト) | 決まったタイミングで自分で用意したスクリプトを実行する。スクリプトを置かなければ何も起きない |
   | Enable aggressive terminal reuse | ON (デフォルト) | コマンドの実行に既存のターミナルを使い回す |

   > Hooks の全体用のスクリプトは `~/Documents/Cline/Hooks/` に置かれます。以前 Cline を使ったことがある場合は、意図しないスクリプトが残っていないか確認してください。

9. **専用の VS Code を終了する**: Cmd+Q で終了します。ターミナルで停止の確認が自動で始まります。
10. **空の作業ディレクトリを削除する**:

    ```bash
    rmdir tmp
    ```

    `rmdir` は空のディレクトリしか削除しません。「Directory not empty」と表示された場合は、中に何が作られたかを確認してから削除してください。

> **ワークスペースの信頼について**: 信頼の確認は、ダウンロードしたリポジトリに含まれる設定やタスクが勝手に実行されるのを防ぐための VS Code の安全機能です。
> 設定で確認自体をオフにする (`security.workspace.trust.enabled`) こともできますが、Cline はコマンドも実行できるため、このリポジトリでは機能を残し、信頼できるフォルダだけを信頼する運用にしています。
> 信頼の設定は専用の VS Code に保存されます。普段の VS Code で信頼しているフォルダでも、専用の VS Code で初めて開くときには確認されます。

> Context Window は、`workbench-coder` を作るときに指定した `num_ctx` と同じ値にしてください。Cline はこの値をもとに、一度に送る量を調整します。値がずれていると、古い内容が知らないうちに切り捨てられることがあります。

### 起動する (ネットワークを遮断せずに使う)

初回設定が終わったら、作業したいディレクトリを指定して起動します。
ネットワークを遮断して使いたい場合は、後述の [「起動する (ネットワークを遮断して使う)」](#起動する-ネットワークを遮断して使う) を参照してください。

```bash
./scripts/code.sh ~/projects/my-app
```

1. Ollama サーバーを起動 (Open WebUI は起動しません)
2. 専用の VS Code で、指定したディレクトリを開く (初めて開くディレクトリでは、フォルダを信頼するか確認されます)
3. **専用の VS Code が終了するまで待つ** (ターミナルは開いたままにしてください)
4. 専用の VS Code が終了したら、Ollama を含むすべてのプロセスを停止し、`check-stopped.sh` で停止したことを確認する

> macOS の VS Code は、ウィンドウを閉じただけではアプリが終了しません。**Cmd+Q で VS Code を終了**してください。
> 待っている間にターミナルで Ctrl+C を押した場合や、ターミナルを閉じた場合もすべて停止します (VS Code が開いたままなら、確認結果は NG になります)。
> 専用の VS Code がすでに起動している状態で `code.sh` を実行すると、新しいウィンドウでディレクトリを開くだけで終了します。停止は最初に実行したターミナルが行います。

### 起動する (ネットワークを遮断して使う)

**専用の VS Code で開くディレクトリの情報を外部に送信したくない場合は、こちらの手順で使ってください。**
ネットワークを完全に遮断した状態で起動し、終了してプロセスがすべて停止したことを確認してから、ネットワークに戻します。

1. ネットワークを遮断する (Wi-Fi をオフにし、有線 LAN やテザリングも外す。詳しくは [「5-2. ネットワークを遮断して確認する」](#5-2-ネットワークを遮断して確認する) を参照)
2. `./scripts/verify-offline.sh --offline` で、外部ネットワークにつながっていないことを確認する (必要な場合のみ。VS Code で使う場合、Open WebUI の確認は対象外になります)
3. `./scripts/code.sh <ディレクトリ>` で、プロジェクトを専用の VS Code で開く
4. Cline で作業する
5. 使い終わったら **Cmd+Q で VS Code を終了**する (ターミナルで停止の確認が自動で始まります)
6. 停止の確認の最後に「すべての確認に通りました」と表示されたことを確かめてから、ネットワークに戻す (Docker Desktop を起動していない場合、Docker の確認は `[WARN]` になりますが問題ありません)

> セットアップと Cline の初回設定は、ネットワークに接続した状態で済ませておいてください。

手順 5 で自動的に実行される停止の確認 (`check-stopped.sh`) の内容は、[「5-4. ネットワークを遮断して使うときの注意」](#5-4-ネットワークを遮断して使うときの注意) を参照してください。

---

## 日常の使い方

| 操作 | コマンド |
| --- | --- |
| A. チャットで使う | `./scripts/start.sh` → http://localhost:3000 |
| B. VS Code (Cline) で使う | `./scripts/code.sh <ディレクトリ>` (VS Code を終了するとすべて停止) |
| Open WebUI を停止 (Ollama は残す) | `./scripts/stop.sh` |
| すべて停止してメモリを解放 | `./scripts/stop.sh --all` |
| 設定の確認 | `./scripts/verify-offline.sh` |
| オフラインでの確認 (ネットワークを遮断してから) | `./scripts/verify-offline.sh --offline` |
| すべて停止して、終了したことを確認 | `./scripts/check-stopped.sh --stop` |
| Ollama を操作する | `./scripts/ollama.sh <コマンド>` (例: `list` / `ps` / `run workbench-coder`) |
| Open WebUI のログ | `docker compose logs -f open-webui` |
| Ollama のログ | `tail -f .local/logs/ollama.log` |

> Mac の再起動やログアウトをすると、Ollama サーバーは停止します (自動では起動しません)。使うときは `./scripts/start.sh` を実行してください。

---

## メモリの注意

macOS は、GPU が使えるメモリの上限を搭載メモリの一部 (64GB の機種ではおよそ 4 分の 3) に制限しています。
`qwen3-coder-next` (約52GB) にコンテキスト分のメモリが加わると、この上限を超えて**一部が CPU で処理され、遅くなる**ことがあります。

`./scripts/ollama.sh ps` の `PROCESSOR` 列が `100% GPU` になっていない場合は、次のいずれかを試してください。

- コンテキスト長を小さくして `setup.sh` を再実行する
- 小さいモデル (`qwen3-coder:30b`) にする
- 上級者向け: GPU が使えるメモリの上限を一時的に引き上げる (再起動で元に戻ります。ほかのアプリが使えるメモリが減るため注意)

  ```bash
  sudo sysctl iogpu.wired_limit_mb=57344   # 56GB
  ```

---

## モデルを変更する

```bash
./scripts/setup.sh               # 別のモデルを選び直すと workbench-coder が上書きされる
./scripts/ollama.sh list         # ダウンロード済みのモデル一覧
./scripts/ollama.sh rm <モデル名>  # 不要になったモデルを削除
```

## 更新する

更新にはネットワークへの接続が必要です。

**Ollama**: `.local/bin` を削除して `setup.sh` を再実行すると、最新版 (または `.env` の `OLLAMA_VERSION` で指定したバージョン) がダウンロードされます。モデル (`.local/models`) はそのまま残ります。

```bash
./scripts/stop.sh --all
rm -rf .local/bin
./scripts/setup.sh
```

**Open WebUI**:

```bash
docker compose pull
./scripts/start.sh
```

> 動作を安定させたい場合は、`.env` の `OPEN_WEBUI_IMAGE_TAG` にバージョン (例: `v0.10.0`) を指定して固定してください。

**Cline**: 専用の VS Code では自動更新をオフにしているため、`setup-vscode.sh` を再実行して更新します (`.env` の `CLINE_VERSION` が空なら最新版)。

```bash
./scripts/setup-vscode.sh
```

## アンインストール

Ollama 本体・モデル・設定はすべて `.local/` にあるため、削除はリポジトリ内で完結します。

```bash
./scripts/stop.sh --all
docker compose down -v      # Open WebUI のコンテナとデータ (チャット履歴) を削除
rm -rf .local               # Ollama 本体・モデル・ログ・設定、専用の VS Code の設定と Cline を削除
```

最後にリポジトリのディレクトリごと削除すれば、何も残りません (Open WebUI のイメージは `docker image rm ghcr.io/open-webui/open-webui:main` で削除できます)。

---

## うまく動かないとき

| 症状 | 確認すること |
| --- | --- |
| 「11434 番ポートを別のプロセスが使っています」と表示される | `/Applications` の Ollama.app などが起動しています。メニューバーから終了して再実行する |
| Open WebUI にモデルが表示されない | `curl http://127.0.0.1:11434/api/version` で Ollama が応答するか。応答しなければ `./scripts/start.sh` を実行する |
| Ollama が起動しない | `.local/logs/ollama.log` を確認する |
| `compose.yaml` で `WEBUI_SECRET_KEY` のエラーが出る | `.env` がないか、キーが空です。`./scripts/setup.sh` を実行する |
| Cline のアイコンが表示されない / 拡張機能の画面に「Enable (Workspace)」と表示される | フォルダが制限モード (Restricted Mode) で開かれています。左下またはタイトルバーの「Restricted Mode」をクリックして「Trust」を選ぶ |
| `code.sh` で「Cline がインストールされていません」と表示される | `./scripts/setup-vscode.sh` を実行する |
| Cline が応答しない・接続できない | Ollama が起動しているか (`curl http://127.0.0.1:11434/api/version`)、Cline の Base URL とモデル名が合っているか |
| Cline が途中で前の内容を忘れる | Cline の Context Window と `num_ctx` が同じか。大きなリポジトリでは `setup.sh` でコンテキスト長を大きくする |
| VS Code を閉じても停止しない | ウィンドウを閉じただけではアプリが終了しません。Cmd+Q で終了する |
| 返答が極端に遅い | `./scripts/ollama.sh ps` で `100% GPU` になっているか (「メモリの注意」を参照) |

---

## ディレクトリ構成

```
local-llm-workbench/
├── README.md
├── compose.yaml             # Open WebUI (オフライン設定済み)
├── .env.example             # ポート・イメージタグ・Ollama のバージョンの設定例
├── .gitignore
├── config/
│   ├── ollama-server.json   # Ollama のクラウド機能を無効化する設定 (.local/home/.ollama にコピーされる)
│   └── vscode/
│       └── settings.json    # 専用の VS Code の設定 (起動のたびに読み込み直す)
├── scripts/
│   ├── lib.sh               # 共通処理
│   ├── setup.sh             # 初回セットアップ (Ollama のダウンロードを含む)
│   ├── setup-vscode.sh      # 専用の VS Code と Cline のセットアップ
│   ├── start.sh             # 起動 (A. チャットで使う)
│   ├── code.sh              # 起動 (B. VS Code で使う。終了時にすべて停止)
│   ├── stop.sh              # 停止
│   ├── ollama.sh            # このリポジトリの Ollama を操作する
│   ├── verify-offline.sh    # 設定の確認 (--offline でオフラインでの確認)
│   └── check-stopped.sh     # ネットワークに戻す前に、プロセスの終了を確認
└── .local/                  # setup.sh が作成 (Git の管理外)
    ├── bin/ollama           # Ollama 本体 (ollama-darwin.tgz を展開したもの)
    ├── home/.ollama/        # Ollama の設定・鍵
    ├── models/              # モデル本体
    ├── logs/ollama.log      # サーバーのログ
    ├── vscode/              # 専用の VS Code (user-data: 設定・状態 / extensions: Cline)
    ├── cline/               # Cline の設定・作業履歴
    └── Modelfile            # workbench-coder の定義
```
