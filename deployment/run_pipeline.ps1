<#
.SYNOPSIS
Runs and verifies one real Fabric housing pipeline execution.
#>
param(
    [Parameter(Mandatory)][string]$SubscriptionId,
    [Parameter(Mandatory)][string]$StatePath,
    [ValidateSet('dev','test','prod')][string]$Environment = 'dev',
    [int]$TimeoutMinutes = 60,
    [ValidateSet('daily','monitor')][string]$Kind = 'daily'
)

. "$PSScriptRoot\fabric_api.ps1"
$state = Get-Content -LiteralPath $StatePath -Raw | ConvertFrom-Json
$target = $state.environments.$Environment
$itemName='pipeline_housing_' + $Kind
$itemId = $target.$itemName
if (-not $itemId) { throw 'The requested housing pipeline is missing from this environment.' }
$submitted = Invoke-FabricRequest -Method POST -Path "workspaces/$($target.workspace_id)/items/$itemId/jobs/Pipeline/instances" -SubscriptionId $SubscriptionId -Body @{} -NoWait
$evidencePath = Join-Path ([IO.Path]::GetDirectoryName($StatePath)) ($Environment + '_' + $Kind + '_pipeline_last_run.json')
@{status='Submitted';job_url=$submitted.Location;environment=$Environment} | ConvertTo-Json |
    Set-Content -LiteralPath $evidencePath -Encoding utf8
Write-Output ('Cloud ' + $Kind + ' pipeline submitted: ' + $Environment)
$deadline = [DateTimeOffset]::UtcNow.AddMinutes($TimeoutMinutes)
$lastStatus = ''
do {
    Start-Sleep -Seconds ([Math]::Max(30,$submitted.RetryAfter))
    $job = Invoke-FabricRequest -Path $submitted.Location -SubscriptionId $SubscriptionId
    if ($job.status -ne $lastStatus) { Write-Output ('Pipeline status: ' + $job.status); $lastStatus=$job.status }
    if ([DateTimeOffset]::UtcNow -gt $deadline) { throw ('The pipeline exceeds the monitoring wait limit: ' + $submitted.Location) }
} while ($job.status -notin @('Completed','Failed','Cancelled','Deduped'))
$evidence = @{
    environment=$Environment;status=$job.status;start_time_utc=$job.startTimeUtc
    end_time_utc=$job.endTimeUtc;failure_reason=$job.failureReason;job_url=$submitted.Location
}
$evidence | ConvertTo-Json -Depth 20 | Set-Content -LiteralPath $evidencePath -Encoding utf8
$evidence | ConvertTo-Json -Depth 20
if ($job.status -ne 'Completed') { throw 'The housing pipeline does not complete successfully.' }
