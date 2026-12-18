<#
.SYNOPSIS
Promotes only approved housing definitions through native Fabric release stages.
#>
param(
    [Parameter(Mandatory)][string]$SubscriptionId,
    [Parameter(Mandatory)][string]$StatePath,
    [ValidateSet('dev','test')][string]$SourceEnvironment='dev',
    [switch]$ApproveProduction,
    [switch]$ReportingOnly
)

. "$PSScriptRoot\fabric_api.ps1"
$targetEnvironment=if ($SourceEnvironment -eq 'dev') {'test'} else {'prod'}
if ($targetEnvironment -eq 'prod' -and -not $ApproveProduction) {
    throw 'Production promotion requires explicit approval.'
}
$state=Get-Content -LiteralPath $StatePath -Raw|ConvertFrom-Json
$allowedNames=@(
    'lakehouse_housing_bronze','lakehouse_housing_silver','warehouse_housing_gold',
    'notebook_housing_clean','notebook_housing_validate','notebook_housing_monitor',
    'pipeline_housing_daily','pipeline_housing_monitor',
    'semantic_model_housing','report_housing_overview','report_housing_operations'
)
if ($ReportingOnly) { $allowedNames=@('semantic_model_housing','report_housing_overview') }
$source=$state.environments.$SourceEnvironment
$target=$state.environments.$targetEnvironment
if ($ReportingOnly) {
    $stamp=[DateTimeOffset]::UtcNow.ToString('yyyyMMddHHmmss')
    foreach ($name in $allowedNames) {
        if (-not $target.$name) {throw 'The reporting-only release requires existing target report and model items.'}
        $definition=Invoke-FabricRequest -Method POST -Path "workspaces/$($target.workspace_id)/items/$($target.$name)/getDefinition" -SubscriptionId $SubscriptionId
        $definition|ConvertTo-Json -Depth 100|Set-Content -LiteralPath `
            (Join-Path ([IO.Path]::GetDirectoryName($StatePath)) ($targetEnvironment+'_'+$name+'_before_'+$stamp+'.json')) -Encoding utf8
    }
}
$sourceItems=@(Get-FabricCollection -Path "deploymentPipelines/$($state.deployment_pipeline_id)/stages/$($source.release_stage_id)/items" -SubscriptionId $SubscriptionId |
    Where-Object {$_.itemDisplayName -in $allowedNames})
if ($sourceItems.Count -ne $allowedNames.Count) {throw 'The release does not contain every expected housing item exactly once.'}
$items=@($sourceItems|ForEach-Object {@{sourceItemId=$_.itemId;itemType=$_.itemType}})
Invoke-FabricRequest -Method POST -Path "deploymentPipelines/$($state.deployment_pipeline_id)/deploy" -SubscriptionId $SubscriptionId -NoResult -Body @{
    sourceStageId=$source.release_stage_id
    targetStageId=$target.release_stage_id
    items=$items
    note="Promotes checked housing definitions from $SourceEnvironment to $targetEnvironment. Environment bindings are verified before execution."
    options=@{allowCrossRegionDeployment=$false}
}|Out-Null

$targetItems=@(Get-FabricCollection -Path "workspaces/$($target.workspace_id)/items" -SubscriptionId $SubscriptionId)
foreach ($name in $allowedNames) {
    $expectedType=($sourceItems|Where-Object itemDisplayName -eq $name).itemType
    $matches=@($targetItems|Where-Object {$_.displayName -eq $name -and $_.type -eq $expectedType})
    if ($matches.Count -ne 1) {throw ('The deployed item is missing or ambiguous: '+$name)}
    $target|Add-Member -NotePropertyName $name -NotePropertyValue $matches[0].id -Force
}
$state|ConvertTo-Json -Depth 20|Set-Content -LiteralPath $StatePath -Encoding utf8

if ($ReportingOnly) {
    & "$PSScriptRoot\publish_semantic_model.ps1" -SubscriptionId $SubscriptionId -StatePath $StatePath -Environment $targetEnvironment
    & "$PSScriptRoot\publish_reports.ps1" -SubscriptionId $SubscriptionId -StatePath $StatePath -Environment $targetEnvironment -ReportName report_housing_overview
    $verified=Get-Content -LiteralPath $StatePath -Raw|ConvertFrom-Json
    $destination=$verified.environments.$targetEnvironment
    $model=Invoke-FabricRequest -Method POST -Path "workspaces/$($destination.workspace_id)/semanticModels/$($destination.semantic_model_housing)/getDefinition?format=TMSL" -SubscriptionId $SubscriptionId
    $modelPart=@($model.definition.parts|Where-Object path -eq 'model.bim')
    if ($modelPart.Count -ne 1) {throw 'The reporting model definition is unavailable for binding verification.'}
    $modelContent=[Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($modelPart[0].payload))|ConvertFrom-Json
    $modelSource=@($modelContent.model.expressions|Where-Object name -eq 'OneLakeSourceUrl')
    $expectedSource="https://onelake.dfs.fabric.microsoft.com/$($destination.workspace_id)/$($destination.warehouse_housing_gold)"
    if ($modelSource.Count -ne 1 -or -not (@($modelSource[0].expression) -join "`n").Contains($expectedSource)) {
        throw 'The reporting model still points to another environment.'
    }
    $report=Invoke-FabricRequest -Method POST -Path "workspaces/$($destination.workspace_id)/reports/$($destination.report_housing_overview)/getDefinition" -SubscriptionId $SubscriptionId
    $reportPart=@($report.definition.parts|Where-Object path -eq 'definition.pbir')
    if ($reportPart.Count -ne 1) {throw 'The report binding cannot be verified.'}
    $reportContent=[Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($reportPart[0].payload))|ConvertFrom-Json
    $reportConnection=[System.Data.Common.DbConnectionStringBuilder]::new()
    $reportConnection.set_ConnectionString($reportContent.datasetReference.byConnection.connectionString)
    if (-not $reportConnection.ContainsKey('semanticmodelid') -or
        $reportConnection['semanticmodelid'] -ne $destination.semantic_model_housing) {
        throw 'The report still points to another reporting model.'
    }
    Write-Output ("Reporting-only native release bindings verified: {0} -> {1}. Pipelines, data and schedules remain unchanged." -f $SourceEnvironment,$targetEnvironment)
    return
}

& "$PSScriptRoot\deploy_sql.ps1" -SubscriptionId $SubscriptionId -StatePath $StatePath -Environment $targetEnvironment `
    -Files @("$PSScriptRoot\..\warehouse_sql\reference_data.sql")

# Public API definitions carry environment values explicitly; rebind before any run.
foreach ($notebook in @('notebook_housing_clean','notebook_housing_validate','notebook_housing_monitor')) {
    $description=if ($notebook -eq 'notebook_housing_clean') {
        'Preserves source downloads, checks housing data, and resolves only verified official address references.'
    } elseif ($notebook -eq 'notebook_housing_validate') {
        'Publishes reconciled Warehouse data and its source checkpoints, then verifies the Power BI refresh.'
    } else {'Checks daily pipeline health and optional authorized billing data. Test mode uses clearly labelled amounts.'}
    & "$PSScriptRoot\publish_notebook.ps1" -SubscriptionId $SubscriptionId -StatePath $StatePath -Environment $targetEnvironment `
        -SourcePath "$PSScriptRoot\..\notebooks\$notebook.py" -Name $notebook -Description $description
}
& "$PSScriptRoot\publish_semantic_model.ps1" -SubscriptionId $SubscriptionId -StatePath $StatePath -Environment $targetEnvironment
& "$PSScriptRoot\publish_reports.ps1" -SubscriptionId $SubscriptionId -StatePath $StatePath -Environment $targetEnvironment
& "$PSScriptRoot\publish_pipeline.ps1" -SubscriptionId $SubscriptionId -StatePath $StatePath -Environment $targetEnvironment
& "$PSScriptRoot\publish_pipeline.ps1" -SubscriptionId $SubscriptionId -StatePath $StatePath -Environment $targetEnvironment -Kind monitor

$verified=Get-Content -LiteralPath $StatePath -Raw|ConvertFrom-Json
$destination=$verified.environments.$targetEnvironment
foreach ($pipelineName in @('pipeline_housing_daily','pipeline_housing_monitor')) {
    $definition=Invoke-FabricRequest -Method POST -Path "workspaces/$($destination.workspace_id)/dataPipelines/$($destination.$pipelineName)/getDefinition" -SubscriptionId $SubscriptionId
    $part=@($definition.definition.parts|Where-Object path -eq 'pipeline-content.json')
    if ($part.Count -ne 1) {throw 'The deployed pipeline definition is unavailable for binding verification.'}
    $pipeline=[Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($part[0].payload))|ConvertFrom-Json
    foreach ($activity in $pipeline.properties.activities | Where-Object type -eq 'TridentNotebook') {
        $binding=$activity.typeProperties.parameters.settings_json.value|ConvertFrom-Json
        $expectedNotebook=if ($pipelineName -eq 'pipeline_housing_monitor') {
            $destination.notebook_housing_monitor
        } elseif ($activity.name -eq 'prepare_housing_records') {
            $destination.notebook_housing_clean
        } else {$destination.notebook_housing_validate}
        if ($binding.workspace_id -ne $destination.workspace_id -or $binding.warehouse_id -ne $destination.warehouse_housing_gold -or
            $binding.bronze_id -ne $destination.lakehouse_housing_bronze -or $binding.silver_id -ne $destination.lakehouse_housing_silver -or
            $binding.semantic_model_id -ne $destination.semantic_model_housing -or $activity.typeProperties.workspaceId -ne $destination.workspace_id -or
            $activity.typeProperties.notebookId -ne $expectedNotebook -or
            ($pipelineName -eq 'pipeline_housing_monitor' -and $binding.pipeline_id -ne $destination.pipeline_housing_daily)) {
            throw 'A deployed pipeline still points at another environment.'
        }
    }
}
foreach ($name in @('notebook_housing_clean','notebook_housing_validate','notebook_housing_monitor')) {
    $notebookDefinition=Invoke-FabricRequest -Method POST -Path "workspaces/$($destination.workspace_id)/notebooks/$($destination.$name)/getDefinition?format=ipynb" -SubscriptionId $SubscriptionId
    $notebookPart=@($notebookDefinition.definition.parts|Where-Object {$_.path.EndsWith('.ipynb')})
    if ($notebookPart.Count -ne 1) {throw 'The notebook attachment cannot be verified.'}
    $notebook=[Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($notebookPart[0].payload))|ConvertFrom-Json
    $attachment=$notebook.metadata.dependencies.lakehouse
    if ($attachment.default_lakehouse -ne $destination.lakehouse_housing_silver -or
        $attachment.default_lakehouse_workspace_id -ne $destination.workspace_id) {
        throw 'A deployed notebook still attaches another environment.'
    }
}
Write-Output ("Native release and pipeline environment bindings verified: {0} -> {1}. Schedules remain unchanged." -f $SourceEnvironment,$targetEnvironment)
