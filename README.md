# local-llm-workbench

ソースコードをクラウドに送らずに、**Mac の中だけで動く**コーディング支援用のローカル LLM 環境です。

- 推論エンジン: [Ollama](https://ollama.com) (GitHub の公式リリースからコマンド版をこのリポジトリ内にダウンロードし、ホストで実行。Metal GPU を使用)
- チャット画面: [Open WebUI](https://github.com/open-webui/open-webui) (Docker で起動)
- モデル: セットアップ時に選択 (標準は Qwen3-Coder)

ネットワークを遮断した状態でも動作し、ネットワークに戻ったあとに会話がクラウドへ送られる仕組みを持たないように設定しています。

セットアップでダウンロードするもの (Ollama 本体・モデル・ログ・設定) は、すべてクローンしたディレクトリ内の `.local/` に置かれます。`/Applications` やホームフォルダの `~/.ollama` には入らないようにしています。`.local/` は Git の管理外です。

---

## 構成

```
┌─────────────────────── macOS (ホスト) ───────────────────────┐
│                                                             │
│   ブラウザ ──▶ http://localhost:3000                         │
│                     │                                       │
│   ┌──── Docker ─────▼──────┐                                │
│   │  Open WebUI            │                                │
│   │   (127.0.0.1 のみ公開)  │                                │
│   └─────────┬──────────────┘                                │
│             │ host.docker.internal:11434                    │
│             ▼                                               │
│   Ollama (127.0.0.1:11434)  ──▶ Metal GPU (Apple Silicon)   │
│   本体・モデル: <リポジトリ>/.local/                            │
└─────────────────────────────────────────────────────────────┘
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

設定は `scripts/verify-offline.sh` で確認できます。`--offline` を付けると、この Mac が外部ネットワークにつながっていないことと、その状態で動作することまで確認します。

> **注意**: 設定でできるのは「アプリが外部へ送信しないようにする」ことです。
> より厳密に管理したい場合は、macOS のファイアウォールアプリ (LuLu、Little Snitch など) で Ollama と Docker の外向き通信を監視・遮断することを検討してください。

---

## 動作環境

- macOS 14 以降 (Apple Silicon)
- メモリ 32GB 以上 (64GB を推奨)
- [Docker Desktop](https://www.docker.com/products/docker-desktop/)
- 空きディスク容量: 選ぶモデルによって 25〜60GB 程度 (すべてリポジトリの `.local/` に保存されます)

Ollama は `setup.sh` が自動でダウンロードするため、事前のインストールは不要です。

---

## セットアップ

> セットアップの間はモデルとイメージをダウンロードするため、**ネットワークに接続した状態**で行ってください。

### 1. Docker Desktop をインストールして起動する

https://www.docker.com/products/docker-desktop/ からインストールし、起動しておきます。

### 2. リポジトリを取得する

```bash
git clone https://github.com/<your-account>/local-llm-workbench.git
cd local-llm-workbench
chmod +x scripts/*.sh
```

### 3. セットアップスクリプトを実行する

```bash
./scripts/setup.sh
```

スクリプトは次の処理を順に行います。

1. Docker Desktop が使えるかを確認
2. GitHub の公式リリース (`github.com/ollama/ollama`) から `ollama-darwin.tgz` をダウンロードし、`.local/bin` に配置
   - GitHub が公開している SHA-256 とダウンロードしたファイルを照合し、さらに Apple の署名 (`codesign`) を検証します。どちらかに失敗したら中断し、ファイルは使いません
   - 標準では最新版を取得します。バージョンを固定したい場合は、`.env` の `OLLAMA_VERSION` にタグ (例: `v0.40.21`) を指定します
3. クラウド機能を無効にする設定を `.local/home/.ollama/server.json` に作成し、Ollama サーバーを起動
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
判定は `[ OK ]` (問題なし) ・`[ NG ]` (問題あり) ・`[WARN]` (注意。結果には影響しない) ・`[SKIP]` (条件を満たさないため実行していない) のいずれかで、NG か SKIP が1つでもあれば終了コード 1 を返します。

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

> 1 で1つでも NG があれば、2 と 3 は実行しません (SKIP) 。オンラインのまま 2 の接続テストを行って、外へ通信が出るのを避けるためです。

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
4. ネットワークに戻す前に、次の「ネットワークを遮断して使うときの注意」に従ってプロセスを終了する

> **この確認でわかる範囲**: わかるのは「ネットワークがなくても動く」ことまでです。
> 「ネットワークに戻ったあとに何も送信されない」ことは、クラウド機能とテレメトリを無効にする設定で防いでいますが、この確認では証明できません。
> 通信を実際に確かめたい場合は、LuLu や Little Snitch などのファイアウォールアプリで、ネットワークに戻したときの Ollama と Docker の通信を監視してください。

---

## ネットワークを遮断して使うときの注意

> **完全にネットワークを遮断した状態で使用した場合は、ネットワークに戻す前に、ローカル LLM 関連のプロセス (Ollama と Open WebUI) がすべて終了していることを確認してください。**

次のスクリプトで、停止と確認をまとめて行えます。

```bash
./scripts/check-stopped.sh --stop   # すべて停止してから確認する
./scripts/check-stopped.sh          # 確認だけ行う
```

表示の形は `verify-offline.sh` と同じで、確認ごとに実際に実行したコマンド・出力・終了コード・判定を表示し、最後に結果の一覧を出します。NG か SKIP が1つでもあれば終了コード 1 を返します。

| 対象 | 確認すること | 実行するコマンド |
| --- | --- | --- |
| Ollama | このリポジトリから起動したサーバーが残っていないか | `ps` (`.local/ollama.pid` の PID) |
| Ollama | `.local/bin` のプログラム (`ollama`・`llama-server` など) が動いていないか | `pgrep -lf` |
| Ollama | `ollama` という名前のプロセスが残っていないか (このリポジトリ以外のものも含む) | `pgrep -lx ollama` |
| Ollama | 別にインストールした Ollama のアプリが起動していないか | `pgrep -lx Ollama` |
| Ollama | 11434 番ポートを使っているプロセスがないか | `lsof` |
| Open WebUI | Docker Desktop が応答するか | `docker info` |
| Open WebUI | `open-webui` コンテナが残っていないか (停止中のものも含む) | `docker ps -a` |
| Open WebUI | 3000 番ポートを使っているプロセスがないか | `lsof` |

> `stop.sh` を実行せずに Docker Desktop を終了すると、次に Docker Desktop を起動したときに Open WebUI が自動で起動します。
> Docker Desktop が停止しているとコンテナの状態を確認できないため、スクリプトは `[ NG ]` を表示し、コンテナの確認は `[SKIP]` になります。その場合は Docker Desktop を起動してから `./scripts/check-stopped.sh --stop` を実行してください。

---

## 日常の使い方

| 操作 | コマンド |
| --- | --- |
| 起動 | `./scripts/start.sh` |
| Open WebUI を停止 (Ollama は残す) | `./scripts/stop.sh` |
| すべて停止してメモリを解放 | `./scripts/stop.sh --all` |
| 設定の確認 | `./scripts/verify-offline.sh` |
| オフラインでの確認 (ネットワークを遮断してから) | `./scripts/verify-offline.sh --offline` |
| すべて停止して、終了したことを確認 | `./scripts/check-stopped.sh --stop` |
| Ollama を操作する | `./scripts/ollama.sh <コマンド>` (例: `list` / `ps` / `run workbench-coder`) |
| Open WebUI のログ | `docker compose logs -f open-webui` |
| Ollama のログ | `tail -f .local/logs/ollama.log` |

> Mac の再起動やログアウトをすると、Ollama サーバーは停止します (自動では起動しません) 。使うときは `./scripts/start.sh` を実行してください。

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

## アンインストール

Ollama 本体・モデル・設定はすべて `.local/` にあるため、削除はリポジトリ内で完結します。

```bash
./scripts/stop.sh --all
docker compose down -v      # Open WebUI のコンテナとデータ (チャット履歴) を削除
rm -rf .local               # Ollama 本体・モデル・ログ・設定を削除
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
| 返答が極端に遅い | `./scripts/ollama.sh ps` で `100% GPU` になっているか (「メモリの注意」を参照)  |

---

## ディレクトリ構成

```
local-llm-workbench/
├── README.md
├── compose.yaml             # Open WebUI (オフライン設定済み)
├── .env.example             # ポート・イメージタグ・Ollama のバージョンの設定例
├── .gitignore
├── config/
│   └── ollama-server.json   # Ollama のクラウド機能を無効化する設定 (.local/home/.ollama にコピーされる)
├── scripts/
│   ├── lib.sh               # 共通処理
│   ├── setup.sh             # 初回セットアップ (Ollama のダウンロードを含む)
│   ├── start.sh             # 起動
│   ├── stop.sh              # 停止
│   ├── ollama.sh            # このリポジトリの Ollama を操作する
│   ├── verify-offline.sh    # 設定の確認 (--offline でオフラインでの確認)
│   └── check-stopped.sh     # ネットワークに戻す前に、プロセスの終了を確認
└── .local/                  # setup.sh が作成 (Git の管理外)
    ├── bin/ollama           # Ollama 本体 (ollama-darwin.tgz を展開したもの)
    ├── home/.ollama/        # Ollama の設定・鍵
    ├── models/              # モデル本体
    ├── logs/ollama.log      # サーバーのログ
    └── Modelfile            # workbench-coder の定義
```
