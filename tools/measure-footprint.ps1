<#
.SYNOPSIS
  Measures GlassTask's own footprint on Windows: CPU, memory, handles,
  threads and disk writes of the app, the background service and the MCP
  server, over a while.

.DESCRIPTION
  Samples the processes every few seconds, writes every sample to a CSV
  file and prints a summary per process: average and peak CPU, memory at
  the start and the end, handles and threads at the start and the end
  (steady growth over a long run points to a leak), and bytes written per
  hour.

  Run it once with the window visible and once minimised to compare. The
  background service runs as SYSTEM: start PowerShell as administrator to
  see its I/O figures.

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File tools\measure-footprint.ps1 -Minutes 30

.EXAMPLE
  powershell -ExecutionPolicy Bypass -File tools\measure-footprint.ps1 -Minutes 120 -IntervalSeconds 10 -Csv footprint.csv
#>
param(
  [double]$Minutes = 10,
  [int]$IntervalSeconds = 5,
  [string]$Csv = "glasstask-footprint.csv",
  # Program names without ".exe": the app (new and old name), the
  # background service and the MCP server.
  [string[]]$Names = @("glasstask", "afterlag", "a_better_taskmanager", "tm-agent", "tm-mcp")
)

$ErrorActionPreference = "Stop"
$cores = [Environment]::ProcessorCount

function Read-Counters {
  $result = @{}
  foreach ($p in Get-Process -Name $Names -ErrorAction SilentlyContinue) {
    $io = Get-CimInstance Win32_Process -Filter "ProcessId = $($p.Id)" -ErrorAction SilentlyContinue
    $result[$p.Id] = [pscustomobject]@{
      Pid          = $p.Id
      Name         = $p.ProcessName
      CpuSeconds   = $p.TotalProcessorTime.TotalSeconds
      WorkingSet   = $p.WorkingSet64
      PrivateBytes = $p.PrivateMemorySize64
      Handles      = $p.HandleCount
      Threads      = $p.Threads.Count
      WriteBytes   = if ($io) { [double]$io.WriteTransferCount } else { [double]::NaN }
    }
  }
  $result
}

$end = (Get-Date).AddMinutes($Minutes)
$rows = New-Object System.Collections.Generic.List[object]
$before = Read-Counters
$beforeAt = Get-Date
if ($before.Count -eq 0) {
  Write-Error "None of these programs is running: $($Names -join ', ')"
}
Write-Host "Measuring $($before.Count) process(es) for $Minutes min, every $IntervalSeconds s ..."

while ((Get-Date) -lt $end) {
  Start-Sleep -Seconds $IntervalSeconds
  $now = Read-Counters
  $at = Get-Date
  $secs = ($at - $beforeAt).TotalSeconds
  foreach ($n in $now.Values) {
    $b = $before[$n.Pid]
    if (-not $b) { continue }
    $rows.Add([pscustomobject]@{
      Time             = $at.ToString("s")
      Pid              = $n.Pid
      Name             = $n.Name
      CpuPercent       = [math]::Round(($n.CpuSeconds - $b.CpuSeconds) / $secs / $cores * 100, 2)
      WorkingSetMiB    = [math]::Round($n.WorkingSet / 1MB, 1)
      PrivateMiB       = [math]::Round($n.PrivateBytes / 1MB, 1)
      Handles          = $n.Handles
      Threads          = $n.Threads
      WriteKiBPerSec   = [math]::Round(($n.WriteBytes - $b.WriteBytes) / $secs / 1KB, 2)
    })
  }
  $before = $now
  $beforeAt = $at
}

$rows | Export-Csv -NoTypeInformation -Path $Csv
Write-Host "Samples: $Csv"

$rows | Group-Object Pid | ForEach-Object {
  $s = $_.Group
  $first = $s[0]
  $last = $s[-1]
  $cpu = $s | Measure-Object CpuPercent -Average -Maximum
  $write = ($s | Where-Object { -not [double]::IsNaN($_.WriteKiBPerSec) } |
    Measure-Object WriteKiBPerSec -Average).Average
  [pscustomobject]@{
    Process        = "$($first.Name) ($($first.Pid))"
    "CPU avg %"    = [math]::Round($cpu.Average, 2)
    "CPU max %"    = [math]::Round($cpu.Maximum, 2)
    "RAM MiB"      = "$($first.WorkingSetMiB) -> $($last.WorkingSetMiB)"
    "Private MiB"  = "$($first.PrivateMiB) -> $($last.PrivateMiB)"
    "Handles"      = "$($first.Handles) -> $($last.Handles)"
    "Threads"      = "$($first.Threads) -> $($last.Threads)"
    "Written MiB/h" = if ($null -ne $write) { [math]::Round($write * 3600 / 1KB, 1) } else { "n/a" }
  }
} | Format-Table -AutoSize
