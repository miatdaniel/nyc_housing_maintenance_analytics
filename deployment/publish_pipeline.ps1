<#
.SYNOPSIS
Publishes the versioned pipeline with this environment's own item references.
#>
param(
    [Parameter(Mandatory)][string]$SubscriptionId,
    [Parameter(Mandatory)][string]$StatePath,
    [ValidateSet('dev','test','prod')][string]$Environment = 'dev',
    [ValidateSet('daily','monitor','budget_test')][string]$Kind = 'daily',
    [string]$BillingConnectionId
)

. "$PSScriptRoot\fabric_api.ps1"
$state = Get-Content -LiteralPath $StatePath -Raw | ConvertFrom-Json
$target = $state.environments.$Environment
if (-not $target.notebook_housing_clean -or -not $target.notebook_housing_validate -or -not $target.semantic_model_housing) {
    throw 'Publish both housing notebooks and the reporting model before publishing the pipeline.'
}
$settings = @{
    workspace_id = $target.workspace_id
    bronze_id = $target.lakehouse_housing_bronze
    silver_id = $target.lakehouse_housing_silver
    warehouse_id = $target.warehouse_housing_gold
    semantic_model_id = $target.semantic_model_housing
    borough_id = 5
}
if ($Kind -eq 'monitor') {
    if (-not $target.notebook_housing_monitor -or -not $target.pipeline_housing_daily) {
        throw 'Publish the monitoring notebook and daily pipeline before publishing independent monitoring.'
    }
    if (-not $BillingConnectionId) { $BillingConnectionId = $state.billing_connection_id }
    $settings.pipeline_id=$target.pipeline_housing_daily
    if ($BillingConnectionId) {
        $BillingConnectionId = [Guid]::Parse($BillingConnectionId).ToString()
        $connection = Invoke-FabricRequest -Path "connections/$BillingConnectionId" -SubscriptionId $SubscriptionId
        $endpoint = [Uri]::new($connection.connectionDetails.path)
        if ($connection.connectionDetails.type -ne 'WebForPipeline' -or $connection.myRole -ne 'Owner' -or
            $connection.displayName -ne 'connection_housing_billing' -or
            -not $endpoint.IsAbsoluteUri -or $endpoint.Scheme -ne 'https' -or
            $endpoint.Host -ne 'management.azure.com' -or $endpoint.AbsolutePath -ne '/' -or
            $endpoint.Query -or $endpoint.Fragment) {
            throw 'The billing connection must be the approved project-owned WebForPipeline connection to the Azure Management HTTPS root.'
        }
        $capacities=@(Get-FabricCollection -Path 'capacities' -SubscriptionId $SubscriptionId |
            Where-Object id -eq $state.capacity_id)
        if ($capacities.Count -ne 1 -or -not $capacities[0].azureResourceId) {
            throw 'The approved capacity billing resource cannot be verified.'
        }
        $settings.azure_subscription_id=$SubscriptionId
        $settings.capacity_resource_id=$capacities[0].azureResourceId
    }
}
$content = Get-Content -LiteralPath "$PSScriptRoot\..\fabric_items\pipeline_housing_$Kind.json" -Raw | ConvertFrom-Json
if ($Kind -eq 'monitor' -and $BillingConnectionId) {
    $content.properties.parameters.billing_relative_base.defaultValue =
        "subscriptions/$SubscriptionId/providers/Microsoft.CostManagement"
    $content.properties.parameters.billing_dataset_json.defaultValue = @{
        granularity = 'Daily'
        aggregation = @{ totalCost = @{ name = 'Cost'; function = 'Sum' } }
        filter = @{ dimensions = @{ name = 'ResourceId'; operator = 'In'; values = @($settings.capacity_resource_id) } }
    } | ConvertTo-Json -Depth 10 -Compress
    foreach ($activity in $content.properties.activities | Where-Object type -eq 'WebActivity') {
        $activity.externalReferences.connection = $BillingConnectionId
    }
} elseif ($Kind -eq 'monitor') {
    $content.properties.activities = @($content.properties.activities | Where-Object type -ne 'WebActivity')
    $content.properties.psobject.Properties.Remove('parameters')
    $healthActivity = $content.properties.activities | Where-Object type -eq 'TridentNotebook'
    $healthActivity.dependsOn = @()
    $healthActivity.typeProperties.parameters.run_mode.value = 'health_only'
    $healthActivity.typeProperties.parameters.psobject.Properties.Remove('actual_cost_json')
    $healthActivity.typeProperties.parameters.psobject.Properties.Remove('forecast_cost_json')
    Write-Output 'Publishing independent health checks only. Automatic billing is not configured; recorded costs are not refreshed by this pipeline.'
}
if ($Kind -eq 'budget_test' -and -not $target.notebook_housing_monitor) {
    throw 'Publish the monitoring notebook before the isolated budget test pipeline.'
}
foreach ($activity in $content.properties.activities) {
    if ($activity.type -ne 'TridentNotebook') { continue }
    $activity.typeProperties.workspaceId = $target.workspace_id
    $activity.typeProperties.notebookId = if ($Kind -in @('monitor','budget_test')) {
        $target.notebook_housing_monitor
    } elseif ($activity.name -eq 'prepare_housing_records') {
        $target.notebook_housing_clean
    } else { $target.notebook_housing_validate }
    $activity.typeProperties.parameters.settings_json.value = $settings | ConvertTo-Json -Compress
}
$payload = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes(($content | ConvertTo-Json -Depth 50 -Compress)))
$definition = @{ parts = @(@{ path='pipeline-content.json'; payload=$payload; payloadType='InlineBase64' }) }
$name = 'pipeline_housing_' + $Kind
$description = if ($Kind -eq 'daily') {
    'Loads new and changed housing records each night, checks data quality, and publishes the reporting tables.'
} elseif ($Kind -eq 'monitor') {
    if ($BillingConnectionId) {
        'Checks project health and reported capacity spending through the separately authorized billing connection.'
    } else {
        'Independently checks daily publication freshness and unresolved quality records, then refreshes the operational report.'
    }
} else {'Checks labelled actual and forecast budget thresholds in isolation; sends no messages and changes no budgets.'}
$matches = @(Get-FabricCollection -Path "workspaces/$($target.workspace_id)/items" -SubscriptionId $SubscriptionId |
    Where-Object { $_.type -eq 'DataPipeline' -and $_.displayName -eq $name })
if ($matches.Count -gt 1) { throw 'The housing pipeline name is ambiguous.' }
if ($matches.Count -eq 0) {
    $item = Invoke-FabricRequest -Method POST -Path "workspaces/$($target.workspace_id)/dataPipelines" -SubscriptionId $SubscriptionId -Body @{
        displayName = $name; description = $description; folderId = $target.folder_id; definition = $definition
    }
} else {
    $item = $matches[0]
    Invoke-FabricRequest -Method POST -Path "workspaces/$($target.workspace_id)/dataPipelines/$($item.id)/updateDefinition" -SubscriptionId $SubscriptionId -Body @{ definition = $definition } -NoResult | Out-Null
    Invoke-FabricRequest -Method PATCH -Path "workspaces/$($target.workspace_id)/items/$($item.id)" -SubscriptionId $SubscriptionId -Body @{description=$description} | Out-Null
}
$target | Add-Member -NotePropertyName $name -NotePropertyValue $item.id -Force
if ($Kind -eq 'monitor' -and $BillingConnectionId) {
    $state | Add-Member -NotePropertyName billing_connection_id -NotePropertyValue $BillingConnectionId -Force
}
$state | ConvertTo-Json -Depth 20 | Set-Content -LiteralPath $StatePath -Encoding utf8
Write-Output ("Published {0}: {1}. Schedule remains disabled." -f $Environment,$name)
