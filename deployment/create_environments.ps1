<#
.SYNOPSIS
Creates only the named housing project workspaces and data stores.
#>
param(
    [Parameter(Mandatory)][string]$SubscriptionId,
    [Parameter(Mandatory)][string]$CapacityId,
    [Parameter(Mandatory)][string]$StatePath
)

. "$PSScriptRoot\fabric_api.ps1"

$descriptions = @{
    lakehouse_housing_bronze = 'Preserves original housing downloads so records can be checked or processed again.'
    lakehouse_housing_silver = 'Stores checked housing records and keeps rejected records separate for review.'
    warehouse_housing_gold = 'Stores housing records and summaries used by the maintenance reports.'
}
$state = [ordered]@{ capacity_id = $CapacityId; environments = [ordered]@{} }
$workspaces = @(Get-FabricCollection -Path 'workspaces' -SubscriptionId $SubscriptionId)

foreach ($environment in @('dev','test','prod')) {
    $name = 'housing_maintenance_' + $environment
    $matches = @($workspaces | Where-Object displayName -eq $name)
    if ($matches.Count -gt 1) { throw ('More than one workspace has the name ' + $name) }
    if ($matches.Count -eq 1) {
        $workspace = $matches[0]
        if ($workspace.capacityId -ne $CapacityId) { throw ('Existing workspace uses a different capacity: ' + $name) }
    } else {
        $workspace = Invoke-FabricRequest -Method POST -Path 'workspaces' -SubscriptionId $SubscriptionId -Body @{
            displayName = $name
            description = "Contains the $environment environment for housing maintenance analytics."
            capacityId = $CapacityId
        }
        Write-Output ('Created workspace: ' + $name)
    }
    $workspaceId = $workspace.id
    $folders = @(Get-FabricCollection -Path "workspaces/$workspaceId/folders" -SubscriptionId $SubscriptionId)
    $folder = @($folders | Where-Object displayName -eq 'housing_maintenance')
    if ($folder.Count -gt 1) { throw ('Project folder is ambiguous in ' + $name) }
    if ($folder.Count -eq 0) {
        $projectFolder = Invoke-FabricRequest -Method POST -Path "workspaces/$workspaceId/folders" -SubscriptionId $SubscriptionId -Body @{ displayName = 'housing_maintenance' }
    } else { $projectFolder = $folder[0] }

    $environmentState = [ordered]@{ workspace_id = $workspaceId; folder_id = $projectFolder.id }
    $items = @(Get-FabricCollection -Path "workspaces/$workspaceId/items" -SubscriptionId $SubscriptionId)
    foreach ($itemName in @('lakehouse_housing_bronze','lakehouse_housing_silver','warehouse_housing_gold')) {
        $expectedType = if ($itemName.StartsWith('lakehouse_')) { 'Lakehouse' } else { 'Warehouse' }
        $itemMatches = @($items | Where-Object { $_.displayName -eq $itemName -and $_.type -eq $expectedType })
        if ($itemMatches.Count -gt 1) { throw ('Item name is ambiguous: ' + $itemName) }
        if ($itemMatches.Count -eq 1) { $item = $itemMatches[0] } else {
            $kind = if ($itemName.StartsWith('lakehouse_')) { 'lakehouses' } else { 'warehouses' }
            $body = @{
                displayName = $itemName
                description = $descriptions[$itemName]
                folderId = $projectFolder.id
            }
            if ($kind -eq 'warehouses') {
                $body.creationPayload = @{ collationType = 'Latin1_General_100_CI_AS_KS_WS_SC_UTF8' }
            }
            $item = Invoke-FabricRequest -Method POST -Path "workspaces/$workspaceId/$kind" -SubscriptionId $SubscriptionId -Body $body
            Write-Output ('Created ' + $name + ': ' + $itemName)
        }
        $environmentState[$itemName] = $item.id
    }
    $state.environments[$environment] = $environmentState
    $state | ConvertTo-Json -Depth 12 | Set-Content -LiteralPath $StatePath -Encoding utf8
}
Write-Output 'All named environments and stores are verified. No schedules are enabled.'
