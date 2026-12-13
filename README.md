# Local-MAGI-System（自宅MAGIシステム）

PowerShell 7.6+ とローカルLLMサーバー（LM Studio OpenAI互換API）を連携させ、LAN内の3台のPC（3ノード）へ同時に審議を提訴・並列推論・採決集計・再審議ループを行うオーケストレーションスクリプトです。

* **解説動画（寺田部チャンネル）：** https://www.youtube.com/channel/UC_FSVbuLEbxDwhXsLCD0FIw

## システム構成（アーキテクチャ）

- **制御司令塔（議長）：** PowerShell 7.6+（`ForEach-Object -Parallel` による3ノード同時並列リクエスト）
- **推論バックエンド：** LM Studio ローカルサーバー（ポート `1234` / OpenAI互換 `/v1/chat/completions`）
- **ネットワーク：** 2.5GbE 有線LAN直結（WAN遮断の完全オフライン環境で動作確認済み）

| ノード名 | 役割（思考バイアス） | 検証動画での使用モデル例 |
| :--- | :--- | :--- |
| **MELCHIOR-1** | 科学者・技術的最適解 | `qwen/qwen4-35b-a3b` |
| **BALTHASAR-2** | 最悪ケース想定・悪魔の代弁者 | `google/gemma-4-26b-a4b` |
| **CASPER-3** | 現実主義・一般ユーザー目線 | `muse-glimmer-30b` |

## 使い方

1. 3台のPC（または1台のPCの別ポート）で LM Studio のローカルサーバーを起動し、モデルをロードします。
2. `Invoke-MagiSystem.ps1` 内の `$MagiNodes` 配列にある `Endpoint`（IPアドレス）と `Model`（モデルID）をご自身の環境に合わせて書き換えます。
3. PowerShell 7 ターミナルでスクリプトを実行します。
   ```powershell
   .\Invoke-MagiSystem.ps1