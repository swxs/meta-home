#Requires -Version 5.1
<#
.SYNOPSIS
  meta-home 开发流程的固定入口。

.EXAMPLE
  powershell -NoProfile -ExecutionPolicy Bypass -File scripts/dev.ps1 sync

.EXAMPLE
  powershell -NoProfile -ExecutionPolicy Bypass -File scripts/dev.ps1 start -Set celery-async -Kind feature -Repo home -Repo mount

.EXAMPLE
  powershell -NoProfile -ExecutionPolicy Bypass -File scripts/dev.ps1 commit -Message "docs: 约定临时文件位置"

.EXAMPLE
  powershell -NoProfile -ExecutionPolicy Bypass -File .worktrees/celery-async/scripts/dev.ps1 land -Set celery-async
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory = $true, Position = 0)]
    [ValidateSet('sync', 'start', 'commit', 'land')]
    [string]$Command,

    [string]$Set,

    [ValidateSet('feature', 'fix')]
    [string]$Kind,

    [string[]]$Repo,

    [string]$Message,

    [string[]]$Path,

    [switch]$ForceWithLease
)

$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
$LaunchPath = (Get-Location).Path

function Fail([string]$Text) {
    throw $Text
}

function Invoke-Native {
    param(
        [Parameter(Mandatory = $true)][string]$File,
        [Parameter(Mandatory = $true)][string[]]$ArgumentList,
        [string]$Cwd
    )
    $prev = Get-Location
    try {
        if ($Cwd) { Set-Location -LiteralPath $Cwd }
        & $File @ArgumentList
        if ($LASTEXITCODE -ne 0) {
            Fail ("{0} {1} 失败，退出码 {2}" -f $File, ($ArgumentList -join ' '), $LASTEXITCODE)
        }
    }
    finally {
        Set-Location -LiteralPath $prev
    }
}

function Get-NativeOutput {
    param(
        [Parameter(Mandatory = $true)][string]$File,
        [Parameter(Mandatory = $true)][string[]]$ArgumentList,
        [string]$Cwd
    )
    $prev = Get-Location
    try {
        if ($Cwd) { Set-Location -LiteralPath $Cwd }
        $output = & $File @ArgumentList 2>&1
        if ($LASTEXITCODE -ne 0) {
            Fail ("{0} {1} 失败，退出码 {2}`n{3}" -f $File, ($ArgumentList -join ' '), $LASTEXITCODE, ($output | Out-String))
        }
        return ,@($output | ForEach-Object { "$_" })
    }
    finally {
        Set-Location -LiteralPath $prev
    }
}

function Test-GitOk {
    param(
        [Parameter(Mandatory = $true)][string]$RepoPath,
        [Parameter(Mandatory = $true)][string[]]$ArgumentList
    )
    $prev = Get-Location
    try {
        Set-Location -LiteralPath $RepoPath
        & git @ArgumentList | Out-Null
        return ($LASTEXITCODE -eq 0)
    }
    finally {
        Set-Location -LiteralPath $prev
    }
}

function Get-CheckoutRoot {
    return (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot '..')).Path
}

function Get-PrimaryRoot {
    $checkout = Get-CheckoutRoot
    $parent = Split-Path -Parent $checkout
    if ((Split-Path -Leaf $parent) -eq '.worktrees') {
        return (Split-Path -Parent $parent)
    }
    return $checkout
}

function Test-PathInside {
    param(
        [Parameter(Mandatory = $true)][string]$Path,
        [Parameter(Mandatory = $true)][string]$Root
    )
    $full = [System.IO.Path]::GetFullPath($Path).TrimEnd('\', '/')
    $rootFull = [System.IO.Path]::GetFullPath($Root).TrimEnd('\', '/')
    if ($full.Equals($rootFull, [System.StringComparison]::OrdinalIgnoreCase)) {
        return $true
    }
    return $full.StartsWith($rootFull + [System.IO.Path]::DirectorySeparatorChar, [System.StringComparison]::OrdinalIgnoreCase)
}

function Get-SetNameFromCheckout {
    $checkout = Get-CheckoutRoot
    $parent = Split-Path -Parent $checkout
    if ((Split-Path -Leaf $parent) -eq '.worktrees') {
        return (Split-Path -Leaf $checkout)
    }
    return $null
}

function Assert-Slug([string]$Name) {
    if ([string]::IsNullOrWhiteSpace($Name) -or $Name -notmatch '^[a-z0-9]+(?:-[a-z0-9]+)*$') {
        Fail "set 名只能用小写字母、数字和连字符：$Name"
    }
}

function Get-MetaJson {
    param(
        [Parameter(Mandatory = $true)][string]$Cwd,
        [Parameter(Mandatory = $true)][string[]]$ArgumentList
    )
    $lines = Get-NativeOutput -File 'meta' -ArgumentList (@('--json') + $ArgumentList) -Cwd $Cwd
    $text = ($lines -join "`n")
    return $text | ConvertFrom-Json
}

function Get-SetRepos([string]$Primary, [string]$SetName) {
    $json = Get-MetaJson -Cwd $Primary -ArgumentList @('git', 'worktree', 'status', $SetName)
    if (-not $json.success) {
        Fail "读不到 set：$SetName"
    }
    $repos = @($json.results[0].data.repos)
    if ($repos.Count -eq 0) {
        Fail "set 里没有仓库：$SetName"
    }
    return $repos
}

function Assert-PrimaryReady([string]$Primary) {
    $json = Get-MetaJson -Cwd $Primary -ArgumentList @('-r', 'git', 'status')
    foreach ($item in @($json.results)) {
        $repoPath = $item.path
        $branch = (Get-NativeOutput -File 'git' -ArgumentList @('-C', $repoPath, 'branch', '--show-current') | Select-Object -First 1)
        if ($branch -ne 'master') {
            Fail "主检出不在 master：$repoPath 当前是 $branch"
        }
        $dirty = Get-NativeOutput -File 'git' -ArgumentList @('-C', $repoPath, 'status', '--porcelain')
        if ($dirty.Count -gt 0 -and -not [string]::IsNullOrWhiteSpace(($dirty -join ''))) {
            Fail "主检出不干净：$repoPath"
        }
    }
}

function Invoke-Sync {
    $primary = Get-PrimaryRoot
    Assert-PrimaryReady $primary
    Invoke-Native -File 'meta' -ArgumentList @('-r', 'git', 'pull', '--ff-only') -Cwd $primary
    Invoke-Native -File 'meta' -ArgumentList @('-r', 'git', 'update') -Cwd $primary
    Assert-PrimaryReady $primary
    Write-Output "主检出已同步：$primary"
}

function Invoke-Start {
    if (-not $Set) { Fail 'start 需要 -Set' }
    if (-not $Kind) { Fail 'start 需要 -Kind feature 或 fix' }
    Assert-Slug $Set
    if (Get-SetNameFromCheckout) {
        Fail 'start 要在主检出运行，或使用主检出里的 scripts/dev.ps1'
    }

    Invoke-Sync

    $primary = Get-PrimaryRoot
    $branch = "$Kind/$Set"
    $createArgs = @('git', 'worktree', 'create', $Set, 'master', '--branch', $branch)
    $reposToCreate = @($Repo | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
    if ($reposToCreate.Count -eq 0) {
        $reposToCreate = @('.')
    }
    foreach ($name in $reposToCreate) {
        $createArgs += @('--repo', $name)
    }
    Invoke-Native -File 'meta' -ArgumentList $createArgs -Cwd $primary

    $repos = Get-SetRepos -Primary $primary -SetName $Set
    foreach ($item in $repos) {
        if ($item.branch -ne $branch) {
            Fail ("{0} 不在 {1}，当前是 {2}" -f $item.path, $branch, $item.branch)
        }
        if ($item.dirty) {
            Fail ("新建 set 不干净：{0}" -f $item.path)
        }
    }
    Write-Output ("set 已创建：{0}" -f (Join-Path $primary ".worktrees\$Set"))
}

function Invoke-Commit {
    if ([string]::IsNullOrWhiteSpace($Message)) { Fail 'commit 需要 -Message' }
    $setName = Get-SetNameFromCheckout
    if (-not $setName) { Fail 'commit 要在 set 里运行' }
    if ($Set -and $Set -ne $setName) { Fail "当前目录属于 set $setName，不是 $Set" }

    $primary = Get-PrimaryRoot
    $repos = Get-SetRepos -Primary $primary -SetName $setName
    $committed = 0

    foreach ($item in $repos) {
        $repoPath = $item.path
        $untracked = Get-NativeOutput -File 'git' -ArgumentList @('-C', $repoPath, 'ls-files', '--others', '--exclude-standard')
        $untracked = @($untracked | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
        $allowed = @($Path | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })

        if ($untracked.Count -gt 0) {
            $missing = @($untracked | Where-Object { $allowed -notcontains $_ })
            if ($missing.Count -gt 0) {
                Fail ("{0} 有未跟踪文件，提交前用 -Path 点名：`n{1}" -f $repoPath, ($missing -join "`n"))
            }
        }

        $porcelain = Get-NativeOutput -File 'git' -ArgumentList @('-C', $repoPath, 'status', '--porcelain')
        $porcelain = @($porcelain | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
        if ($porcelain.Count -eq 0) { continue }

        Invoke-Native -File 'git' -ArgumentList @('-C', $repoPath, 'add', '-u')
        foreach ($rel in $allowed) {
            $full = Join-Path $repoPath $rel
            if (Test-Path -LiteralPath $full) {
                Invoke-Native -File 'git' -ArgumentList @('-C', $repoPath, 'add', '--', $rel)
            }
        }

        $staged = Get-NativeOutput -File 'git' -ArgumentList @('-C', $repoPath, 'diff', '--cached', '--name-only')
        $staged = @($staged | Where-Object { -not [string]::IsNullOrWhiteSpace($_) })
        if ($staged.Count -eq 0) { continue }

        Invoke-Native -File 'git' -ArgumentList @('-C', $repoPath, 'commit', '-m', $Message)
        $committed++
    }

    if ($committed -eq 0) { Fail '没有可提交的改动' }
    Write-Output "已在 $committed 个仓库提交"
}

function Get-RemoteBranchTip {
    param([string]$RepoPath, [string]$Branch)
    $lines = Get-NativeOutput -File 'git' -ArgumentList @('-C', $RepoPath, 'ls-remote', '--heads', 'origin', $Branch)
    $line = @($lines | Where-Object { $_ -match '\S' } | Select-Object -First 1)
    if ($line.Count -eq 0) { return $null }
    return ($line[0] -split '\s+')[0]
}

function Invoke-Land {
    $setName = $Set
    if (-not $setName) { $setName = Get-SetNameFromCheckout }
    if (-not $setName) { Fail 'land 需要 -Set' }
    Assert-Slug $setName

    $primary = Get-PrimaryRoot
    $setRoot = Join-Path $primary ".worktrees\$setName"
    if ((Test-PathInside -Path $LaunchPath -Root $setRoot) -or (Test-PathInside -Path (Get-Location).Path -Root $setRoot)) {
        Fail "land 要在主检出运行。当前目录在 set 内时，Windows 无法删除这个 set。请回到主检出，再执行 land -Set $setName"
    }

    $repos = Get-SetRepos -Primary $primary -SetName $setName

    foreach ($item in $repos) {
        if ($item.dirty) {
            Fail ("上线前工作区必须干净：{0}" -f $item.path)
        }
        $branch = $item.branch
        if ($branch -notmatch '^(feature|fix)/[a-z0-9]+(?:-[a-z0-9]+)*$') {
            Fail ("分支名不符合 feature/<slug> 或 fix/<slug>：{0} {1}" -f $item.path, $branch)
        }
    }

    foreach ($item in $repos) {
        $repoPath = $item.path
        $branch = $item.branch
        $rewritten = $false
        Invoke-Native -File 'git' -ArgumentList @('-C', $repoPath, 'fetch', 'origin')
        Invoke-Native -File 'git' -ArgumentList @('-C', $repoPath, 'rebase', 'origin/master')

        $remoteTip = Get-RemoteBranchTip -RepoPath $repoPath -Branch $branch
        if ($remoteTip) {
            $rewritten = -not (Test-GitOk -RepoPath $repoPath -ArgumentList @('merge-base', '--is-ancestor', $remoteTip, 'HEAD'))
            if ($rewritten -and -not $ForceWithLease) {
                Fail ("{0} 的 rebase 改写了已推送历史。用户同意后，用 -ForceWithLease 再跑一次 land" -f $repoPath)
            }
        }

        $head = (Get-NativeOutput -File 'git' -ArgumentList @('-C', $repoPath, 'rev-parse', 'HEAD') | Select-Object -First 1)
        $master = (Get-NativeOutput -File 'git' -ArgumentList @('-C', $repoPath, 'rev-parse', 'origin/master') | Select-Object -First 1)
        if ($head -eq $master) { continue }

        if ($rewritten) {
            Invoke-Native -File 'git' -ArgumentList @('-C', $repoPath, 'push', '--force-with-lease', '-u', 'origin', 'HEAD')
        }
        else {
            Invoke-Native -File 'git' -ArgumentList @('-C', $repoPath, 'push', '-u', 'origin', 'HEAD')
        }

        Invoke-Native -File 'git' -ArgumentList @('-C', $repoPath, 'fetch', 'origin')
        if (-not (Test-GitOk -RepoPath $repoPath -ArgumentList @('merge-base', '--is-ancestor', 'origin/master', 'HEAD'))) {
            Fail ("{0} 不能快进到当前分支，停止上线" -f $repoPath)
        }
        Invoke-Native -File 'git' -ArgumentList @('-C', $repoPath, 'push', 'origin', 'HEAD:master')
    }

    foreach ($item in $repos) {
        $repoPath = $item.path
        $branch = $item.branch
        Invoke-Native -File 'git' -ArgumentList @('-C', $repoPath, 'fetch', 'origin')
        $head = (Get-NativeOutput -File 'git' -ArgumentList @('-C', $repoPath, 'rev-parse', 'HEAD') | Select-Object -First 1)
        if (-not (Test-GitOk -RepoPath $repoPath -ArgumentList @('merge-base', '--is-ancestor', $head, 'origin/master'))) {
            Fail ("{0} 的 origin/master 还没有包含本次提交" -f $repoPath)
        }

        $remoteTip = Get-RemoteBranchTip -RepoPath $repoPath -Branch $branch
        if (-not $remoteTip) { continue }
        if (-not (Test-GitOk -RepoPath $repoPath -ArgumentList @('merge-base', '--is-ancestor', $remoteTip, 'origin/master'))) {
            Fail ("{0} 的远端分支 {1} 还有未进入 master 的提交，不删除" -f $repoPath, $branch)
        }
        Invoke-Native -File 'git' -ArgumentList @('-C', $repoPath, 'push', 'origin', '--delete', $branch)
    }

    Set-Location -LiteralPath $primary
    Invoke-Native -File 'meta' -ArgumentList @('-r', 'git', 'pull', '--ff-only') -Cwd $primary
    Assert-PrimaryReady $primary
    Invoke-Native -File 'meta' -ArgumentList @('git', 'worktree', 'remove', $setName) -Cwd $primary
    if (Test-Path -LiteralPath $setRoot) {
        Fail "set 目录还在：$setRoot"
    }
    Write-Output "已上线并移除 set：$setName"
}

switch ($Command) {
    'sync' { Invoke-Sync }
    'start' { Invoke-Start }
    'commit' { Invoke-Commit }
    'land' { Invoke-Land }
}
