$ErrorActionPreference = "Stop"
$taskName = "DeutschlandNewsDaily"

$task = Get-ScheduledTask -TaskName $taskName -ErrorAction SilentlyContinue
if ($null -eq $task) {
  Write-Host "No daily reminder task was found."
  exit 0
}

Unregister-ScheduledTask -TaskName $taskName -Confirm:$false
Write-Host "Daily reminder removed."

