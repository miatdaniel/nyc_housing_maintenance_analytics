<#
.SYNOPSIS
Creates an API-configured notification pipeline without changing an existing sender connection.
#>
param(
    [Parameter(Mandatory)][string]$SubscriptionId,
    [Parameter(Mandatory)][string]$StatePath,
    [Parameter(Mandatory)][string]$ConnectionId,
    [ValidateSet('dev','test','prod')][string]$Environment='dev'
)

. "$PSScriptRoot\fabric_api.ps1"
$connection=Invoke-FabricRequest -Path "connections/$ConnectionId" -SubscriptionId $SubscriptionId
if ($connection.connectionDetails.type -ne 'MicrosoftOutlook' -or $connection.myRole -ne 'Owner') {
    throw 'The sender must be the explicitly selected Outlook connection owned by this project account.'
}
$state=Get-Content -LiteralPath $StatePath -Raw|ConvertFrom-Json
$target=$state.environments.$Environment
$content=Get-Content -LiteralPath "$PSScriptRoot\..\fabric_items\pipeline_housing_notifications.json" -Raw|ConvertFrom-Json
$content.properties.activities[0].typeProperties.ifTrueActivities[0].externalReferences.connection=$ConnectionId
$payload=[Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes(($content|ConvertTo-Json -Depth 60 -Compress)))
$definition=@{parts=@(@{path='pipeline-content.json';payload=$payload;payloadType='InlineBase64'})}
$name='pipeline_housing_notifications'
$matches=@(Get-FabricCollection -Path "workspaces/$($target.workspace_id)/items" -SubscriptionId $SubscriptionId|
    Where-Object {$_.type -eq 'DataPipeline' -and $_.displayName -eq $name})
if ($matches.Count -gt 1) {throw 'The notification pipeline name is ambiguous.'}
if ($matches.Count -eq 0) {
    $item=Invoke-FabricRequest -Method POST -Path "workspaces/$($target.workspace_id)/dataPipelines" -SubscriptionId $SubscriptionId -Body @{
        displayName=$name;description='Sends an explicitly approved housing project message once. Routine test runs do not send mail.'
        folderId=$target.folder_id;definition=$definition
    }
} else {
    $item=$matches[0]
    Invoke-FabricRequest -Method POST -Path "workspaces/$($target.workspace_id)/dataPipelines/$($item.id)/updateDefinition" -SubscriptionId $SubscriptionId -NoResult -Body @{definition=$definition}|Out-Null
}
$target|Add-Member -NotePropertyName pipeline_housing_notifications -NotePropertyValue $item.id -Force
$state|ConvertTo-Json -Depth 20|Set-Content -LiteralPath $StatePath -Encoding utf8
Write-Output 'Notification pipeline is created with sending disabled by default. No email has been sent.'
