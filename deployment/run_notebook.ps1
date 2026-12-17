<#
.SYNOPSIS
Runs a project notebook in Fabric and reports the actual cloud outcome.
#>
param(
    [Parameter(Mandatory)][string]$SubscriptionId,
    [Parameter(Mandatory)][string]$StatePath,
    [ValidateSet('dev','test','prod')][string]$Environment = 'dev',
    [Parameter(Mandatory)][string]$Name,
    [string]$ParametersPath,
    [int]$TimeoutMinutes = 45
)

. "$PSScriptRoot\fabric_api.ps1"
$state = Get-Content -LiteralPath $StatePath -Raw | ConvertFrom-Json
$target = $state.environments.$Environment
$itemId = $target.$Name
if (-not $itemId) { throw ('Notebook is not recorded for this environment: ' + $Name) }
$executionData = @{}
if ($ParametersPath) {
    $parameters = Get-Content -LiteralPath $ParametersPath -Raw | ConvertFrom-Json -AsHashtable
    foreach ($entry in $parameters.GetEnumerator()) {
        if ($entry.Value -isnot [Collections.IDictionary] -or
            -not $entry.Value.Contains('type') -or -not $entry.Value.Contains('value')) {
            throw ('Notebook parameters require an object with type and value: ' + $entry.Key)
        }
    }
    $executionData.parameters = $parameters
}
$response = Invoke-FabricRequest -Method POST -Path "workspaces/$($target.workspace_id)/items/$itemId/jobs/RunNotebook/instances" -SubscriptionId $SubscriptionId -Body @{ executionData = $executionData } -NoWait
Write-Output ('Cloud notebook submitted: ' + $Name)
$evidencePath = Join-Path ([IO.Path]::GetDirectoryName($StatePath)) ($Environment + '_' + $Name + '_last_run.json')
@{notebook=$Name;environment=$Environment;status='Submitted';job_url=$response.Location} |
    ConvertTo-Json | Set-Content -LiteralPath $evidencePath -Encoding utf8
$deadline = [DateTimeOffset]::UtcNow.AddMinutes($TimeoutMinutes)
$lastStatus = ''
$pollSeconds = [Math]::Max(30, $response.RetryAfter)
do {
    Start-Sleep -Seconds $pollSeconds
    $job = Invoke-FabricRequest -Path $response.Location -SubscriptionId $SubscriptionId
    if ($job.status -ne $lastStatus) { Write-Output ('Job status: ' + $job.status); $lastStatus = $job.status }
    if ([DateTimeOffset]::UtcNow -gt $deadline) { throw ('Notebook exceeds the monitoring wait limit. Inspect the cloud job: ' + $response.Location) }
} while ($job.status -notin @('Completed','Failed','Cancelled','Deduped'))
$evidence = @{
    notebook = $Name
    environment = $Environment
    status = $job.status
    start_time_utc = $job.startTimeUtc
    end_time_utc = $job.endTimeUtc
    failure_reason = $job.failureReason
    exit_value = $null
    job_url = $response.Location
    execution_snapshot_url = $null
}
$evidence | ConvertTo-Json -Depth 30 | Set-Content -LiteralPath $evidencePath -Encoding utf8
if ($job.status -ne 'Completed') {
    $evidence | ConvertTo-Json -Depth 30
    throw ('Cloud notebook does not complete successfully: ' + $Name + '. ' + $job.failureReason.message)
}
$details = Invoke-FabricRequest -Path "workspaces/$($target.workspace_id)/notebooks/$itemId/jobs/execute/instances/$($job.id)?beta=true" -SubscriptionId $SubscriptionId
$evidence.exit_value = $details.properties.exitValue
$evidence.execution_snapshot_url = $details.properties.computeDetails.monitoringInfo.executionSnapshotUrl
$evidence | ConvertTo-Json -Depth 30 | Set-Content -LiteralPath $evidencePath -Encoding utf8
$evidence | ConvertTo-Json -Depth 30
