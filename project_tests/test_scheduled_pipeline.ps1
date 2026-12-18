<#
.SYNOPSIS
Verifies one scheduler-triggered daily run in testing and removes its short-lived schedule.
#>
param(
    [Parameter(Mandatory)][string]$SubscriptionId,
    [Parameter(Mandatory)][string]$StatePath,
    [int]$TimeoutMinutes = 30
)

. "$PSScriptRoot\..\deployment\fabric_api.ps1"
$state = Get-Content -LiteralPath $StatePath -Raw | ConvertFrom-Json
$target = $state.environments.test
if (-not $target.pipeline_housing_daily) { throw 'The testing daily pipeline is not deployed.' }
$itemPath = "workspaces/$($target.workspace_id)/items/$($target.pipeline_housing_daily)"
$schedulePath = "$itemPath/jobs/Pipeline/schedules"
$existingSchedules = @(Get-FabricCollection -Path $schedulePath -SubscriptionId $SubscriptionId)
if (@($existingSchedules | Where-Object enabled).Count) {
    throw 'The scheduler proof requires no other enabled schedule on the testing pipeline.'
}
$previousJobs = @(Get-FabricCollection -Path "$itemPath/jobs/instances" -SubscriptionId $SubscriptionId)
if (@($previousJobs | Where-Object { $_.status -in @('NotStarted','InProgress') }).Count) {
    throw 'A testing publication is already active. Do not start another.'
}

$now = [DateTimeOffset]::UtcNow
$start = [DateTimeOffset]::new($now.Year,$now.Month,$now.Day,$now.Hour,$now.Minute,0,[TimeSpan]::Zero).AddMinutes(2)
$schedule = Invoke-FabricRequest -Method POST -Path $schedulePath -SubscriptionId $SubscriptionId -Body @{
    enabled = $true
    configuration = @{
        type = 'Daily'
        localTimeZoneId = 'UTC'
        times = @($start.ToString('HH:mm'))
        startDateTime = $start.ToString('yyyy-MM-ddTHH:mm:ss')
        endDateTime = $start.AddMinutes(10).ToString('yyyy-MM-ddTHH:mm:ss')
    }
}
if (-not $schedule.id) { throw 'Schedule creation has an uncertain outcome. Inspect schedules; do not submit again.' }
$evidencePath = Join-Path ([IO.Path]::GetDirectoryName($StatePath)) 'test_scheduled_pipeline_evidence.json'
$evidence = @{
    schedule_id = $schedule.id
    scheduled_start_utc = $start.ToString('o')
    status = 'waiting_for_scheduled_run'
    job_url = $null
    cleanup_complete = $false
}
$evidence | ConvertTo-Json -Depth 15 | Set-Content -LiteralPath $evidencePath -Encoding utf8
$deadline = [DateTimeOffset]::UtcNow.AddMinutes($TimeoutMinutes)
Write-Output ('Testing schedule submitted for UTC ' + $start.ToString('HH:mm') + '. No production schedule changes.')

try {
    do {
        Start-Sleep -Seconds 30
        $jobs = @(Get-FabricCollection -Path "$itemPath/jobs/instances" -SubscriptionId $SubscriptionId)
        $matches = @($jobs | Where-Object {
            $_.id -notin $previousJobs.id -and $_.invokeType -eq 'Scheduled'
        })
        if ($matches.Count -gt 1) { throw 'More than one scheduled test job appears; inspect the recorded schedule.' }
        if ([DateTimeOffset]::UtcNow -gt $deadline) { throw 'No scheduled test job appears within the wait limit.' }
    } while ($matches.Count -eq 0)
    $job = $matches[0]
    $evidence.job_url = "https://api.fabric.microsoft.com/v1/$itemPath/jobs/instances/$($job.id)"
    $evidence.status = $job.status
    $evidence | ConvertTo-Json -Depth 15 | Set-Content -LiteralPath $evidencePath -Encoding utf8
    while ($job.status -notin @('Completed','Failed','Cancelled','Deduped')) {
        if ([DateTimeOffset]::UtcNow -gt $deadline) { throw 'The scheduled test job exceeds the wait limit; inspect the existing job.' }
        Start-Sleep -Seconds 30
        $job = Invoke-FabricRequest -Path $evidence.job_url -SubscriptionId $SubscriptionId
    }
    $evidence.status = $job.status
    $evidence.invoke_type = $job.invokeType
    $evidence.start_time_utc = $job.startTimeUtc
    $evidence.end_time_utc = $job.endTimeUtc
    $evidence.failure_reason = $job.failureReason
    if ($job.status -ne 'Completed' -or $job.invokeType -ne 'Scheduled') {
        throw ('The native scheduled test does not complete: ' + ($job.failureReason | ConvertTo-Json -Depth 10 -Compress))
    }
} catch {
    $evidence.validation_error = $_.Exception.Message
    throw
} finally {
    $saved = Invoke-FabricRequest -Path "$schedulePath/$($schedule.id)" -SubscriptionId $SubscriptionId
    if ($saved.id -ne $schedule.id -or $saved.configuration.localTimeZoneId -ne 'UTC' -or
        $saved.configuration.startDateTime -ne $schedule.configuration.startDateTime) {
        throw 'The exact temporary schedule cannot be verified for cleanup.'
    }
    Invoke-FabricRequest -Method DELETE -Path "$schedulePath/$($schedule.id)" -SubscriptionId $SubscriptionId | Out-Null
    $remaining = @(Get-FabricCollection -Path $schedulePath -SubscriptionId $SubscriptionId)
    if (@($remaining | Where-Object id -eq $schedule.id).Count) { throw 'The exact temporary schedule remains after cleanup.' }
    $evidence.cleanup_complete = $true
    $evidence | ConvertTo-Json -Depth 15 | Set-Content -LiteralPath $evidencePath -Encoding utf8
}
$evidence | ConvertTo-Json -Depth 15
Write-Output 'Native scheduled testing run completes and the exact temporary schedule is removed.'
