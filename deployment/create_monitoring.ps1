<#
.SYNOPSIS
Creates native project monitoring with the approved advisory investigation capability.
#>
param(
    [Parameter(Mandatory)][string]$SubscriptionId,
    [Parameter(Mandatory)][string]$StatePath,
    [ValidateSet('dev','test','prod')][string]$Environment = 'dev'
)

. "$PSScriptRoot\fabric_api.ps1"
$state = Get-Content -LiteralPath $StatePath -Raw | ConvertFrom-Json
$target = $state.environments.$Environment
$name = 'monitoring_housing'
$matches = @(Get-FabricCollection -Path "workspaces/$($target.workspace_id)/monitoringItems" -SubscriptionId $SubscriptionId |
    Where-Object displayName -eq $name)
if ($matches.Count -gt 1) { throw 'The project monitoring item name is ambiguous.' }
if ($matches.Count -eq 0) {
    $content = Get-Content -LiteralPath "$PSScriptRoot\..\fabric_items\monitoring_housing.json" -Raw
    $item = Invoke-FabricRequest -Method POST -Path "workspaces/$($target.workspace_id)/monitoringItems" -SubscriptionId $SubscriptionId -Body @{
        displayName = $name
        description = 'Collects housing project execution signals and supports evidence-based failure investigation.'
        folderId = $target.folder_id
        definition = @{
            format = 'MonitoringV1'
            parts = @(@{
                path = 'MonitoringProperties.json'
                payload = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($content))
                payloadType = 'InlineBase64'
            })
        }
    }
} else { $item = $matches[0] }
$target | Add-Member -NotePropertyName monitoring_housing -NotePropertyValue $item.id -Force
$state | ConvertTo-Json -Depth 20 | Set-Content -LiteralPath $StatePath -Encoding utf8
Invoke-FabricRequest -Method POST -Path "workspaces/$($target.workspace_id)/monitoringItems/$($item.id)/enableDataCollection" -SubscriptionId $SubscriptionId -NoResult | Out-Null
$verified = Invoke-FabricRequest -Path "workspaces/$($target.workspace_id)/monitoringItems/$($item.id)" -SubscriptionId $SubscriptionId
if ($verified.properties.dataCollectionState -ne 'Enabled') { throw 'Monitoring exists but data collection is not enabled.' }
Write-Output ('Monitoring data collection verified: ' + $Environment)
$verified | Select-Object id,displayName,properties | ConvertTo-Json -Depth 12
