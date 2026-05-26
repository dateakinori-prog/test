param(
  [string]$At = "08:00",
  [int]$Port = 8765
)

$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $MyInvocation.MyCommand.Path
$startScript = Join-Path $root "Start-DeutschlandNews.ps1"

if (-not (Test-Path -LiteralPath $startScript -PathType Leaf)) {
  throw "Start script not found: $startScript"
}

$time = [DateTime]::ParseExact($At, "HH:mm", [Globalization.CultureInfo]::InvariantCulture)
$taskName = "DeutschlandNewsDaily"
$escapedScript = $startScript.Replace('"', '\"')
$arguments = "-NoProfile -ExecutionPolicy Bypass -File `"$escapedScript`" -Port $Port -OpenBrowser"
$action = New-ScheduledTaskAction -Execute "powershell.exe" -Argument $arguments
$trigger = New-ScheduledTaskTrigger -Daily -At $time
$settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries

Register-ScheduledTask -TaskName $taskName -Action $action -Trigger $trigger -Settings $settings -Description "Open Deutschland News Desk every day." -Force | Out-Null

Write-Host "Daily reminder installed."
Write-Host "Task: $taskName"
Write-Host "Time: $($time.ToString('HH:mm'))"

