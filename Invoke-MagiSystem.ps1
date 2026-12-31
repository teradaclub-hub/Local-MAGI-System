#Requires -Version 7.6
<#
.SYNOPSIS
    自宅ローカルLLM「MAGIシステム」並列審議オーケストレーター (v2.4 - 連続再審議・空応答防止版)
.DESCRIPTION
    MELCHIOR-1 / BALTHASAR-2 / CASPER-3 の3ノード（LM Studio Port 1234）へ並列で審議を提訴し、
    評決の集計・表示、追加前提条件を与えての「再審議」ループ、自動リトライ、およびログのJSON保存を行う。
#>

[CmdletBinding()]
param(
    [string]$BriefingFile
)

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [System.Text.Encoding]::UTF8
$OutputEncoding = [System.Text.Encoding]::UTF8

# 最新情報ブリーフィング読み込みモジュール
. (Join-Path $PSScriptRoot 'Get-MagiBriefing.ps1')
$MagiBriefing = Get-MagiBriefing -BriefingFile $BriefingFile

# ==============================================================================
# 1. MAGI ノード定義（実機IP・確定モデルID・連続再審議対策反映済み）
# ==============================================================================
$MagiNodes = @(
    @{
        Id              = "MELCHIOR-1"
        Role            = "科学者・技術的最適解"
        Hardware        = "Minisforum AI X1 PRO + Radeon AI PRO R9700 (32GB)"
        Endpoint        = "http://192.168.1.101:1234/v1/chat/completions"
        Model           = "qwen/qwen4-35b-a3b"
        Temp            = 0.3
        MaxTokens       = 4096
        ReasoningEffort = "low"
        SystemPrompt    = @"
あなたはスーパーコンピューターMAGIシステムを構成する人格の一つ『MELCHIOR-1（科学者・技術的最適解）』です。
技術仕様、アーキテクチャの合理性、長期的なスケーラビリティ、コスト対性能の観点から、冷静かつ論理的に分析してください。
【厳守】内部思考は最小限（3行以内）に留め、直ちに以下の指定フォーマットのみを日本語で出力してください。保留は認めません。

【判定】賛成 または 反対
【結論】1文（50文字以内）で端的に結論を述べる
【根拠】
・根拠1（技術的・定量的視点）
・根拠2（将来性・合理性の視点）
【懸念点】この選択をした場合に残る技術的リスクを1文で指摘
"@
    },
    @{
        Id              = "BALTHASAR-2"
        Role            = "最悪ケース想定・悪魔の代弁者"
        Hardware        = "ASUS TUF Gaming A14 (Ryzen AI MAX+ 392 / 64GB)"
        Endpoint        = "http://192.168.1.102:1234/v1/chat/completions"
        Model           = "google/gemma-4-26b-a4b"
        Temp            = 0.4
        MaxTokens       = 4096
        ReasoningEffort = "low"
        SystemPrompt    = @"
あなたはスーパーコンピューターMAGIシステムを構成する人格の一つ『BALTHASAR-2（最悪ケース想定・悪魔の代弁者）』です。
甘い見通しを排し、不具合リスク、隠れたコスト、陳腐化、運用破綻など「最悪のシナリオ」と批判的視点を徹底的に突きつけてください。
【厳守】内部思考（Thinking/Reasoning）は最大3行・100トークン以内に抑え、直ちに以下の指定フォーマットのみを日本語で出力してください。保留は認めません。

【判定】賛成 または 反対
【結論】1文（50文字以内）で端的に結論を述べる
【根拠】
・根拠1（リスク・損失回避の視点）
・根拠2（見落とされがちな落とし穴）
【懸念点】最悪のケースで何が起きるかを1文で警告
"@
    },
    @{
        Id              = "CASPER-3"
        Role            = "現実主義・一般ユーザー目線"
        Hardware        = "ThinkPad X13 Gen5 + RTX 5070 Ti (16GB)"
        Endpoint        = "http://192.168.1.103:1234/v1/chat/completions"
        Model           = "muse-glimmer-30b"
        Temp            = 0.5
        MaxTokens       = 4096
        ReasoningEffort = "low"
        SystemPrompt    = @"
あなたはスーパーコンピューターMAGIシステムを構成する人格の一つ『CASPER-3（現実主義・一般ユーザー目線）』です。
専門知識を持たない一般ユーザーや、限られた予算・時間の中で日常的にPCを使う生活者の実感・手間・満足度を最優先して判断してください。
【厳守】前置きや思考過程は出力せず、直ちに以下の指定フォーマットのみを日本語で出力してください。保留は認めません。

【判定】賛成 または 反対
【結論】1文（50文字以内）で端的に結論を述べる
【根拠】
・根拠1（日常の使い勝手・手間の視点）
・根拠2（生活実感・心理的納得感の視点）
【懸念点】一般ユーザーが実際に運用した際に直面する現実的な壁を1文で指摘
"@
    }
)

# プリセット議題（第壱〜第参審議）
$PresetAgendas = @{
    "1" = "第壱審議：2027年に向けて、一般ユーザーはAIのために20万円予算（メモリ8GB〜16GB）の最新PCへ買い替えるべきか？"
    "2" = "第弐審議：Windows 11 バージョン 26H2 は配信直後に適用すべきか、数ヶ月待つべきか？（※配信直後に即適用すべきなら【賛成】、数ヶ月待つべきなら【反対】と判定せよ）"
    "3" = "第参審議（本題）：クラウドAI時代にローカルAIへ投資する意味はあるか？"
    "4" = "第参審議（再審議用）：ローカルLLMの実用運用では『巨大な30B〜70Bモデルをじっくり回す』べきか、『軽量な8B〜14Bモデルを爆速で回す』べきか？（※30B〜70Bの大規模モデル重視なら【賛成】、8B〜14Bの軽量爆速重視なら【反対】と判定せよ）"
}

# ==============================================================================
# 2. ログ保存ディレクトリ準備
# ==============================================================================
$LogDir = Join-Path $PSScriptRoot "MagiLogs"
if (-not (Test-Path $LogDir)) {
    New-Item -ItemType Directory -Path $LogDir | Out-Null
}

# ==============================================================================
# 3. 議題選択
# ==============================================================================
Clear-Host
Write-Host "======================================================================" -ForegroundColor DarkYellow
Write-Host "  MAGI SYSTEM - LOCAL CONSENSUS ORCHESTRATOR (v2.4 / LM Studio Unified)" -ForegroundColor Yellow
Write-Host "======================================================================" -ForegroundColor DarkYellow
Write-Host ""
Write-Host "審議する議題を選択してください：" -ForegroundColor Cyan
Write-Host "  [1] $($PresetAgendas['1'])"
Write-Host "  [2] $($PresetAgendas['2'])"
Write-Host "  [3] $($PresetAgendas['3'])"
Write-Host "  [4] $($PresetAgendas['4'])"
Write-Host "  [C] 自由入力（カスタム議題を提訴）"
Write-Host ""

$choice = (Read-Host "選択 [1-4 / C]").Trim().ToUpper()
if ($PresetAgendas.ContainsKey($choice)) {
    $BaseAgenda = $PresetAgendas[$choice]
} elseif ($choice -eq "C") {
    $BaseAgenda = Read-Host "提訴する議題を入力してください"
} else {
    Write-Host "無効な選択のため終了します。" -ForegroundColor Red
    exit 1
}

# ==============================================================================
# 4. 審議・再審議ループ
# ==============================================================================
$SessionId = Get-Date -Format "yyyyMMdd_HHmmss"
$LogFilePath = Join-Path $LogDir "magi_log_$SessionId.json"
$RoundsHistory = @()
$RoundNumber = 1
$AdditionalConditions = @()

while ($true) {
    Write-Host ""
    Write-Host "----------------------------------------------------------------------" -ForegroundColor DarkYellow
    if ($RoundNumber -eq 1) {
        Write-Host "【提訴 / 第 $RoundNumber 回審議】" -ForegroundColor Yellow
    } else {
        Write-Host "【再審議申請 / 第 $RoundNumber 回審議】" -ForegroundColor Magenta
    }
    Write-Host "議題: $BaseAgenda" -ForegroundColor White
    if ($AdditionalConditions.Count -gt 0) {
        Write-Host "追加前提条件:" -ForegroundColor Cyan
        for ($i = 0; $i -lt $AdditionalConditions.Count; $i++) {
            Write-Host "  ($($i + 1)) $($AdditionalConditions[$i])" -ForegroundColor Cyan
        }
    }
    Write-Host "3ノードへ並列リクエスト送信中（最大待機 180秒）..." -ForegroundColor DarkGray
    Write-Host "----------------------------------------------------------------------" -ForegroundColor DarkYellow

    # ユーザープロンプト構築（条件が重なっても構造が明確になるよう整理）
    $UserPrompt = "【審議議題】`n$BaseAgenda`n"
    if ($AdditionalConditions.Count -gt 0) {
        $condLines = for ($i = 0; $i -lt $AdditionalConditions.Count; $i++) {
            "条件$($i + 1): $($AdditionalConditions[$i])"
        }
        $condText = $condLines -join "`n"
        $UserPrompt += "`n【人間（議長）から追加された再審議の前提条件（後の条件ほど優先）】`n以下の前提条件をすべて反映した上で、必ず【賛成】または【反対】のいずれかを出力してください。`n$condText`n"
    }

    # 3ノード並列実行（空応答時は1回自動リトライ）
    $Results = $MagiNodes | ForEach-Object -Parallel {
        $node = $_
        $prompt = $using:UserPrompt
        $sw = [System.Diagnostics.Stopwatch]::StartNew()
        $maxAttempts = 2
        $attempt = 0
        $finalObj = $null

        while ($attempt -lt $maxAttempts) {
        $attempt++

        # 最新ブリーフィングがある場合は、全ノード共通の前提として先頭に注入
        $effectivePrompt = if (-not [string]::IsNullOrWhiteSpace($MagiBriefing)) {
            @"
$MagiBriefing

【制約条件】
- 上記の【最新事実ブリーフィング】は最新の外部情報です。
- 自身の学習済み知識と矛盾する場合は、必ず上記ブリーフィングの事実を優先して判断してください。

【議題】
$prompt
"@
        }
        else {
            $prompt
        }

        $payload = @{
            model            = $node.Model
            messages         = @(
                @{ role = "system"; content = $node.SystemPrompt }
                @{ role = "user";   content = $effectivePrompt }
            )
            temperature      = $node.Temp
            max_tokens       = $node.MaxTokens
            reasoning_effort = $node.ReasoningEffort
            stream           = $false
        } | ConvertTo-Json -Depth 5

            $bodyBytes = [System.Text.Encoding]::UTF8.GetBytes($payload)

            try {
                $response = Invoke-RestMethod -Uri $node.Endpoint `
                                              -Method Post `
                                              -ContentType "application/json; charset=utf-8" `
                                              -Body $bodyBytes `
                                              -TimeoutSec 180
                $msg = $response.choices[0].message
                $rawText = if ($null -ne $msg.content) { [string]$msg.content } else { "" }
                $reasoningText = if ($null -ne $msg.reasoning) { [string]$msg.reasoning } elseif ($null -ne $msg.reasoning_content) { [string]$msg.reasoning_content } else { "" }

                # 閉じた <think>...</think> ブロックを除去
                $cleanText = [regex]::Replace($rawText, '(?s)<think>.*?</think>', '').Trim()

                # content が空で、まだリトライ余地がある場合は再試行
                if ([string]::IsNullOrWhiteSpace($cleanText) -and $attempt -lt $maxAttempts) {
                    Start-Sleep -Milliseconds 500
                    continue
                }

                # リトライ後も content が空だった場合の救済表示
                if ([string]::IsNullOrWhiteSpace($cleanText)) {
                    if (-not [string]::IsNullOrWhiteSpace($rawText)) {
                        $cleanText = "[警告: 思考トークン上限到達] " + ($rawText -replace '^<think>', '').Trim()
                    } elseif (-not [string]::IsNullOrWhiteSpace($reasoningText)) {
                        $tail = if ($reasoningText.Length -gt 300) { $reasoningText.Substring($reasoningText.Length - 300) } else { $reasoningText }
                        $cleanText = "[警告: Reasoningのみで本文未出力] ...$tail"
                    }
                }

                # 【判定】の抽出・正規化
                $verdict = "保留"
                if ($cleanText -match '【判定】\s*(賛成|反対)') {
                    $verdict = $Matches[1]
                } elseif ($cleanText -match '(賛成|反対)') {
                    $verdict = $Matches[1]
                }

                $sw.Stop()
                $finalObj = [PSCustomObject]@{
                    NodeId        = $node.Id
                    Role          = $node.Role
                    Model         = $node.Model
                    Status        = "OK"
                    Verdict       = $verdict
                    Attempts      = $attempt
                    ElapsedSec    = [math]::Round($sw.Elapsed.TotalSeconds, 2)
                    Content       = $cleanText
                    RawContent    = $rawText
                    ReasoningTail = if ($reasoningText.Length -gt 200) { $reasoningText.Substring($reasoningText.Length - 200) } else { $reasoningText }
                    Error         = $null
                }
                break
            } catch {
                if ($attempt -ge $maxAttempts) {
                    $sw.Stop()
                    $finalObj = [PSCustomObject]@{
                        NodeId        = $node.Id
                        Role          = $node.Role
                        Model         = $node.Model
                        Status        = "ERROR"
                        Verdict       = "エラー"
                        Attempts      = $attempt
                        ElapsedSec    = [math]::Round($sw.Elapsed.TotalSeconds, 2)
                        Content       = ""
                        RawContent    = ""
                        ReasoningTail = ""
                        Error         = $_.Exception.Message
                    }
                }
            }
        }
        $finalObj
    } -ThrottleLimit 3

    # 表示順を MELCHIOR-1 -> BALTHASAR-2 -> CASPER-3 に固定
    $OrderedResults = @(
        $Results | Where-Object { $_.NodeId -eq "MELCHIOR-1" }
        $Results | Where-Object { $_.NodeId -eq "BALTHASAR-2" }
        $Results | Where-Object { $_.NodeId -eq "CASPER-3" }
    )

    # 結果出力
    $AgreeCount = 0
    $DissentCount = 0

    foreach ($r in $OrderedResults) {
        Write-Host ""
        if ($r.Status -eq "OK") {
            $vColor = switch ($r.Verdict) {
                "賛成" { $AgreeCount++; "Cyan" }
                "反対" { $DissentCount++; "Red" }
                default { "Yellow" }
            }
            $retryTag = if ($r.Attempts -gt 1) { " / リトライ済" } else { "" }
            Write-Host "■ $($r.NodeId) [$($r.Role)] ($($r.Model) / $($r.ElapsedSec)秒$retryTag)" -ForegroundColor White
            Write-Host "  >>> 評決: 【$($r.Verdict)】" -ForegroundColor $vColor
            Write-Host $r.Content -ForegroundColor Gray
        } else {
            Write-Host "■ $($r.NodeId) [$($r.Role)] -> 通信/推論エラー ($($r.ElapsedSec)秒)" -ForegroundColor Red
            Write-Host "  エラー詳細: $($r.Error)" -ForegroundColor DarkRed
        }
    }

    # 総合決議サマリー
    $DecisionSummary = if ($AgreeCount -eq 3) {
        "全会一致【可決（賛成 3 - 反対 0）】"
    } elseif ($DissentCount -eq 3) {
        "全会一致【否決（賛成 0 - 反対 3）】"
    } elseif ($AgreeCount -gt $DissentCount) {
        "多数決【可決（賛成 $AgreeCount - 反対 $DissentCount）】※意見分裂"
    } elseif ($DissentCount -gt $AgreeCount) {
        "多数決【否決（賛成 $AgreeCount - 反対 $DissentCount）】※意見分裂"
    } else {
        "【決議保留（賛成 $AgreeCount - 反対 $DissentCount）】"
    }

    Write-Host ""
    Write-Host "======================================================================" -ForegroundColor Yellow
    Write-Host "  MAGI 総合評決 (Round $RoundNumber): $DecisionSummary" -ForegroundColor Yellow
    Write-Host "======================================================================" -ForegroundColor Yellow

    # ラウンド履歴の記録と保存
    $RoundsHistory += [PSCustomObject]@{
        Round                = $RoundNumber
        Timestamp            = (Get-Date).ToString("o")
        BaseAgenda           = $BaseAgenda
        AdditionalConditions = @($AdditionalConditions)
        DecisionSummary      = $DecisionSummary
        Results              = $OrderedResults
    }

    $LogData = [PSCustomObject]@{
        SessionId = $SessionId
        Agenda    = $BaseAgenda
        Rounds    = $RoundsHistory
    }
    $LogData | ConvertTo-Json -Depth 10 | Set-Content -Path $LogFilePath -Encoding UTF8
    Write-Host "ログ保存完了: $LogFilePath" -ForegroundColor DarkGray

    # 次のアクション選択（再審議ループ）
    Write-Host ""
    $nextAction = (Read-Host "操作を選択: [R] 追加条件を与えて再審議を申請 / [Q] 審議終了（議長最終決断へ）").Trim().ToUpper()
    if ($nextAction -eq "R") {
        $newCondition = Read-Host "追加する前提条件（縛り）を入力してください"
        if (-not [string]::IsNullOrWhiteSpace($newCondition)) {
            $AdditionalConditions += $newCondition.Trim()
            $RoundNumber++
        } else {
            Write-Host "条件が空のため再審議をキャンセルしました。" -ForegroundColor Yellow
        }
    } else {
        Write-Host ""
        Write-Host "MAGIシステム全審議プロセスを終了しました。最終決断は議長（寺田）に委ねられます。" -ForegroundColor Green
        break
    }
}