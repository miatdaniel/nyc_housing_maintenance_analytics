<#
.SYNOPSIS
Sends at most one explicitly approved delivery test and records its outcome privately.
#>
param(
    [Parameter(Mandatory)][string]$SubscriptionId,
    [Parameter(Mandatory)][string]$StatePath,
    [Parameter(Mandatory)][string]$NotificationSettingsPath
)

. "$PSScriptRoot\fabric_api.ps1"
$settings=Get-Content -LiteralPath $NotificationSettingsPath -Raw|ConvertFrom-Json
if ($settings.test_state -ne 'not_sent') {
    throw 'The approved test is already submitted or completed. No automatic repeat email is allowed.'
}
if (-not $settings.sender_connection_id) {
    throw 'Complete the separate project Outlook connection sign-in before submitting this test.'
}
$senderId=[Guid]::Parse($settings.sender_connection_id).ToString()
$sender=Invoke-FabricRequest -Path "connections/$senderId" -SubscriptionId $SubscriptionId
if ($sender.connectionDetails.type -ne 'MicrosoftOutlook' -or $sender.myRole -ne 'Owner' -or
    $sender.displayName -ne $settings.sender_connection_name) {
    throw 'The test sender does not match the explicitly approved project-owned Outlook connection.'
}
$recipient=[System.Net.Mail.MailAddress]::new($settings.test_recipient)
if ($recipient.Address -ne $settings.test_recipient.Trim()) {throw 'The test requires exactly one approved recipient.'}
$state=Get-Content -LiteralPath $StatePath -Raw|ConvertFrom-Json
$target=$state.environments.dev
if (-not $target.pipeline_housing_notifications) {throw 'The notification pipeline is not configured.'}
$definition=Invoke-FabricRequest -Method POST -Path "workspaces/$($target.workspace_id)/dataPipelines/$($target.pipeline_housing_notifications)/getDefinition" `
    -SubscriptionId $SubscriptionId
$part=@($definition.definition.parts|Where-Object path -eq 'pipeline-content.json')
if ($part.Count -ne 1) {throw 'The notification pipeline definition cannot be verified.'}
$pipeline=[Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($part[0].payload))|ConvertFrom-Json
$selectedSender=$pipeline.properties.activities[0].typeProperties.ifTrueActivities[0].externalReferences.connection
if ($selectedSender -ne $senderId) {throw 'The pipeline still uses a different sender. No test is submitted.'}
$summaryJson=& "$PSScriptRoot\deploy_sql.ps1" -SubscriptionId $SubscriptionId -StatePath $StatePath -Query @'
SELECT TOP(1) total_violations, open_violations, completed_at, load_status
FROM dbo.load_history ORDER BY completed_at DESC;
'@
$summary=($summaryJson|ConvertFrom-Json)[0]
if (-not $summary -or $summary.load_status -ne 'warehouse_committed') {throw 'A verified completed load is required for the test summary.'}
$testId=[Guid]::NewGuid().ToString()
$report="https://app.powerbi.com/groups/$($target.workspace_id)/reports/$($target.report_housing_overview)"
$body=@"
<h3>Housing maintenance: one approved notification test</h3>
<p>This message tests delivery only. Routine development and test runs do not send email.</p>
<ul>
<li>Latest development Warehouse load: completed.</li>
<li>Violation records stored: $($summary.total_violations).</li>
<li>Recorded open violations: $($summary.open_violations).</li>
<li>Completed UTC: $($summary.completed_at).</li>
</ul>
<p><a href="$report">Open the housing report</a> using the project account.</p>
<p>Budget threshold tests use labelled test values. No further test message is sent until receipt is confirmed and another send is approved.</p>
<p>Test reference: $testId</p>
"@
$subject='[TEST] housing_maintenance notification '+$testId.Substring(0,8)
$settings.test_state='submitted_do_not_repeat'
$settings|Add-Member -NotePropertyName test_id -NotePropertyValue $testId -Force
$settings|ConvertTo-Json -Depth 10|Set-Content -LiteralPath $NotificationSettingsPath -Encoding utf8
$submitted=Invoke-FabricRequest -Method POST -Path "workspaces/$($target.workspace_id)/items/$($target.pipeline_housing_notifications)/jobs/Pipeline/instances" `
    -SubscriptionId $SubscriptionId -NoWait -Body @{
        executionData=@{parameters=@{
            allow_send=$true;notification_to=$recipient.Address;subject=$subject;message_body=$body
        }}
    }
$deadline=[DateTimeOffset]::UtcNow.AddMinutes(10)
do {
    Start-Sleep -Seconds ([Math]::Max(30,$submitted.RetryAfter))
    $job=Invoke-FabricRequest -Path $submitted.Location -SubscriptionId $SubscriptionId
    if ([DateTimeOffset]::UtcNow -gt $deadline) {throw 'The notification test status is uncertain. Check the existing job; do not send again.'}
} while ($job.status -notin @('Completed','Failed','Cancelled'))
$settings.test_state=if ($job.status -eq 'Completed') {'sender_accepted_waiting_for_receipt'} else {'failed_do_not_repeat'}
$settings|ConvertTo-Json -Depth 10|Set-Content -LiteralPath $NotificationSettingsPath -Encoding utf8
@{test_id=$testId;job_status=$job.status;job_url=$submitted.Location;automatic_repeat=$false}|
    ConvertTo-Json -Depth 10|Set-Content -LiteralPath (Join-Path ([IO.Path]::GetDirectoryName($NotificationSettingsPath)) 'notification_test_result.json') -Encoding utf8
if ($job.status -ne 'Completed') {
    throw ('The notification job fails. No repeat is attempted. '+($job.failureReason|ConvertTo-Json -Depth 8 -Compress))
}
Write-Output ('The sender accepts the single test. Await recipient confirmation. Test reference: '+$testId.Substring(0,8))
