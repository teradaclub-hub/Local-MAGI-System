#Requires -Version 7.7
<#
.SYNOPSIS
    外部テキストファイルから最新情報ブリーフィングを読み込み、MAGI注入用に整形する。
#>
function Get-MagiBriefing {
    [CmdletBinding()]
    param(
        [string]$BriefingFile,

        [int]$MaxChars = 2000
    )

    if ([string]::IsNullOrWhiteSpace($BriefingFile)) {
        return $null
    }

    if (-not (Test-Path -LiteralPath $BriefingFile)) {
        Write-Warning "ブリーフィングファイルが見つかりません: $BriefingFile （オフラインモードで続行します）"
        return $null
    }

    $raw = Get-Content -LiteralPath $BriefingFile -Raw -Encoding UTF8
    $trimmed = $raw.Trim()

    if ([string]::IsNullOrWhiteSpace($trimmed)) {
        Write-Warning "ブリーフィングファイルが空です: $BriefingFile （オフラインモードで続行します）"
        return $null
    }

    # コンテキスト長・TTFT対策として文字数上限を設ける
    if ($trimmed.Length -gt $MaxChars) {
        Write-Warning "ブリーフィングが上限（$MaxChars 文字）を超えているため切り詰めます。"
        $trimmed = $trimmed.Substring(0, $MaxChars) + "…`n（以降省略）"
    }

    $today = Get-Date -Format 'yyyy年MM月dd日'
    @"
【最新事実ブリーフィング（参照日: $today）】
$trimmed
"@
}
