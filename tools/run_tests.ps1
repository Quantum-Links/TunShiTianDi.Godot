# 用法: powershell -File tools/run_tests.ps1 [-Godot <godot console exe>] [-Filter <名称片段>] [-Jobs 1]
param(
    [string]$Godot = $env:GODOT,
    [string]$Filter = '',
    [ValidateRange(1, 16)]
    [int]$Jobs = [Math]::Min(4, [Environment]::ProcessorCount)
)
$ErrorActionPreference = 'Stop'
$project = Split-Path -Parent $PSScriptRoot
$tests = @(Get-ChildItem (Join-Path $project 'tests\unit') -Recurse -Filter *_selfcheck.gd |
    Where-Object { $_.Name -like "*$Filter*" } |
    Sort-Object FullName)
if ($tests.Count -eq 0) {
    Write-Error "No self-checks matched '$Filter'."
}
$engine = & (Join-Path $PSScriptRoot 'resolve_godot.ps1') -Godot $Godot
$expectations = Join-Path $project 'tests/fixtures/unit_expected_errors.json'
$expected = Get-Content -LiteralPath $expectations -Encoding UTF8 -Raw | ConvertFrom-Json

function Start-GodotSelfCheck([string]$path, [string]$profile) {
    # 测试之间不共享 user://，也不使用玩家的设置和存档。
    [IO.Directory]::CreateDirectory($profile) | Out-Null
    $info = [Diagnostics.ProcessStartInfo]::new()
    $info.FileName = $engine
    $info.WorkingDirectory = $project
    # 默认语言跟随系统。自检比对的是简体原文，这里固定用简体。
    $info.Arguments = '--headless --language zh_CN --path . -s "res://' + $path + '"'
    $info.UseShellExecute = $false
    $info.CreateNoWindow = $true
    $info.EnvironmentVariables['APPDATA'] = $profile
    $info.EnvironmentVariables['XDG_DATA_HOME'] = $profile
    $info.RedirectStandardOutput = $true
    $info.RedirectStandardError = $true
    $info.StandardOutputEncoding = [Text.Encoding]::UTF8
    $info.StandardErrorEncoding = [Text.Encoding]::UTF8
    $process = [Diagnostics.Process]::Start($info)
    # 两个管道必须同时读取，避免大量日志堵住子进程。
    return @{
        Path = $path
        Process = $process
        Stdout = $process.StandardOutput.ReadToEndAsync()
        Stderr = $process.StandardError.ReadToEndAsync()
    }
}

function Test-GodotResult([string]$path, [int]$code, [string]$output) {
    # Godot 脚本出错后仍可能打印 OK 并以 0 退出。
    if ($code -ne 0 -or $output -notmatch '(?m)^SMOKE .* OK\b|\bFAILS=0\b' -or
        $output -match '(?m)^\s*(?:FATAL:|SCRIPT ERROR:|Parse Error:|FAIL\b)|\bFAILS=[1-9]') {
        return $false
    }
    # 负例仅允许当前脚本登记过的错误及次数。
    $allowed = $expected.$path
    foreach ($line in $output -split '\r?\n') {
        if ($line -notmatch '^\s*ERROR:\s*(.*)$') { continue }
        $message = $Matches[1]
        if (-not ($allowed.$message -gt 0)) { return $false }
        $allowed.$message--
    }
    return $true
}

$watch = [Diagnostics.Stopwatch]::StartNew()
$temp = [IO.Path]::GetFullPath([IO.Path]::GetTempPath())
$runName = 'TunShi-selfcheck-' + [Guid]::NewGuid().ToString('N')
$run = New-Item -ItemType Directory -Path (Join-Path $temp $runName)
$active = @{}
$failed = 0
$next = 0
try {
    while ($next -lt $tests.Count -or $active.Count) {
        while ($active.Count -lt $Jobs -and $next -lt $tests.Count) {
            $path = $tests[$next].FullName.Substring($project.Length + 1).Replace('\', '/')
            $active[$next] = Start-GodotSelfCheck $path (Join-Path $run.FullName "$next")
            $next++
        }
        foreach ($id in @($active.Keys)) {
            $task = $active[$id]
            if (-not $task.Process.HasExited) { continue }
            $code = $task.Process.ExitCode
            $output = $task.Stdout.Result + "`n" + $task.Stderr.Result
            $task.Process.Dispose()
            $active.Remove($id)
            $ok = Test-GodotResult $task.Path $code $output
            Write-Host ("{0}  res://{1}" -f $(if ($ok) { 'PASS' } else { 'FAIL' }), $task.Path)
            if (-not $ok) { $failed++; Write-Host "Godot exit=$code"; Write-Host $output }
        }
        if ($active.Count -gt 0) { Start-Sleep -Milliseconds 50 }
    }
} finally {
    # 异常中断时不清除仍在占用的目录。
    if (-not $active.Count -and $run.FullName -eq (Join-Path $temp $runName) -and -not $run.LinkType) {
        Remove-Item -LiteralPath $run.FullName -Recurse -Force
    }
}
Write-Host ("Time {0:N1}s, jobs {1}" -f $watch.Elapsed.TotalSeconds, $Jobs)
Write-Host ("{0}/{1} passed" -f ($tests.Count - $failed), $tests.Count)
if ($failed -gt 0) { exit 1 }
