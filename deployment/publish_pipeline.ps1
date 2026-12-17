<#
.SYNOPSIS
Publishes the versioned pipeline with this environment's own item references.
#>
param(
    [Parameter(Mandatory)][string]$SubscriptionId,
    [Parameter(Mandatory)][string]$StatePath,
    [ValidateSet('dev','test','prod')][string]$Environment = 'dev'
)

. "$PSScriptRoot\fabric_api.ps1"
$state = Get-Content -LiteralPath $StatePath -Raw | ConvertFrom-Json
$target = $state.environments.$Environment
if (-not $target.notebook_housing_clean -or -not $target.notebook_housing_validate) {
    throw 'Publish both housing notebooks before publishing the pipeline.'
}
$settings = @{
    workspace_id = $target.workspace_id
    bronze_id = $target.lakehouse_housing_bronze
    silver_id = $target.lakehouse_housing_silver
    warehouse_id = $target.warehouse_housing_gold
    borough_id = 5
}
$content = Get-Content -LiteralPath "$PSScriptRoot\..\fabric_items\pipeline_housing_daily.json" -Raw | ConvertFrom-Json
foreach ($activity in $content.properties.activities) {
    $activity.typeProperties.workspaceId = $target.workspace_id
    $activity.typeProperties.notebookId = if ($activity.name -eq 'prepare_housing_records') {
        $target.notebook_housing_clean
    } else { $target.notebook_housing_validate }
    $activity.typeProperties.parameters.settings_json.value = $settings | ConvertTo-Json -Compress
}
$payload = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes(($content | ConvertTo-Json -Depth 50 -Compress)))
$definition = @{ parts = @(@{ path='pipeline-content.json'; payload=$payload; payloadType='InlineBase64' }) }
$name = 'pipeline_housing_daily'
$description = 'Loads new and changed housing records each night, checks data quality, and publishes the reporting tables.'
$matches = @(Get-FabricCollection -Path "workspaces/$($target.workspace_id)/items" -SubscriptionId $SubscriptionId |
    Where-Object { $_.type -eq 'DataPipeline' -and $_.displayName -eq $name })
if ($matches.Count -gt 1) { throw 'The daily housing pipeline name is ambiguous.' }
if ($matches.Count -eq 0) {
    $item = Invoke-FabricRequest -Method POST -Path "workspaces/$($target.workspace_id)/dataPipelines" -SubscriptionId $SubscriptionId -Body @{
        displayName = $name; description = $description; folderId = $target.folder_id; definition = $definition
    }
} else {
    $item = $matches[0]
    Invoke-FabricRequest -Method POST -Path "workspaces/$($target.workspace_id)/dataPipelines/$($item.id)/updateDefinition" -SubscriptionId $SubscriptionId -Body @{ definition = $definition } | Out-Null
}
$target | Add-Member -NotePropertyName $name -NotePropertyValue $item.id -Force
$state | ConvertTo-Json -Depth 20 | Set-Content -LiteralPath $StatePath -Encoding utf8
Write-Output ("Published {0}: {1}. Schedule remains disabled." -f $Environment,$name)
