<#
.SYNOPSIS
Publishes a readable Python notebook source to one project environment.
#>
param(
    [Parameter(Mandatory)][string]$SubscriptionId,
    [Parameter(Mandatory)][string]$StatePath,
    [ValidateSet('dev','test','prod')][string]$Environment = 'dev',
    [Parameter(Mandatory)][string]$SourcePath,
    [Parameter(Mandatory)][string]$Name,
    [Parameter(Mandatory)][string]$Description
)

. "$PSScriptRoot\fabric_api.ps1"
$state = Get-Content -LiteralPath $StatePath -Raw | ConvertFrom-Json
$target = $state.environments.$Environment
$cells = [Collections.Generic.List[object]]::new()
$lines = [Collections.Generic.List[string]]::new()
$kind = 'code'
$parameterCell = $false

function Add-NotebookCell {
    if ($lines.Count -eq 0) { return }
    $source = @($lines | ForEach-Object {
        if ($kind -eq 'markdown') { ($_ -replace '^# ?', '') + "`n" } else { $_ + "`n" }
    })
    $cell = @{ cell_type = $kind; source = $source; metadata = @{} }
    if ($kind -eq 'code') { $cell.execution_count = $null; $cell.outputs = @() }
    if ($parameterCell) { $cell.metadata.tags = @('parameters') }
    $cells.Add($cell)
    $lines.Clear()
}

foreach ($line in Get-Content -LiteralPath $SourcePath) {
    if ($line -match '^# %%') {
        Add-NotebookCell
        $kind = if ($line -match '\[markdown\]') { 'markdown' } else { 'code' }
        $parameterCell = $line -match 'parameters'
    } else { $lines.Add($line) }
}
Add-NotebookCell
$notebook = @{
    nbformat = 4
    nbformat_minor = 5
    cells = @($cells.ToArray())
    metadata = @{
        kernel_info = @{ name = 'synapse_pyspark' }
        kernelspec = @{ display_name = 'Synapse PySpark'; language = 'Python'; name = 'synapse_pyspark' }
        language_info = @{ name = 'python' }
        dependencies = @{
            lakehouse = @{
                default_lakehouse = $target.lakehouse_housing_silver
                default_lakehouse_name = 'lakehouse_housing_silver'
                default_lakehouse_workspace_id = $target.workspace_id
                known_lakehouses = @(@{ id = $target.lakehouse_housing_silver }, @{ id = $target.lakehouse_housing_bronze })
            }
        }
    }
}
$json = $notebook | ConvertTo-Json -Depth 100 -Compress
$definition = @{
    format = 'ipynb'
    parts = @(@{ path = 'artifact.content.ipynb'; payload = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($json)); payloadType = 'InlineBase64' })
}
$matches = @(Get-FabricCollection -Path "workspaces/$($target.workspace_id)/items" -SubscriptionId $SubscriptionId |
    Where-Object { $_.type -eq 'Notebook' -and $_.displayName -eq $Name })
if ($matches.Count -gt 1) { throw ('Notebook name is ambiguous: ' + $Name) }
if ($matches.Count -eq 0) {
    $item = Invoke-FabricRequest -Method POST -Path "workspaces/$($target.workspace_id)/notebooks" -SubscriptionId $SubscriptionId -Body @{
        displayName = $Name
        description = $Description
        folderId = $target.folder_id
        definition = $definition
    }
} else {
    $item = $matches[0]
    Invoke-FabricRequest -Method POST -Path "workspaces/$($target.workspace_id)/notebooks/$($item.id)/updateDefinition" -SubscriptionId $SubscriptionId -Body @{ definition = $definition } -NoResult | Out-Null
    Invoke-FabricRequest -Method PATCH -Path "workspaces/$($target.workspace_id)/notebooks/$($item.id)" -SubscriptionId $SubscriptionId -Body @{ description = $Description } | Out-Null
}
$target | Add-Member -NotePropertyName $Name -NotePropertyValue $item.id -Force
$state | ConvertTo-Json -Depth 20 | Set-Content -LiteralPath $StatePath -Encoding utf8
Write-Output ("Published {0}: {1} ({2} cells)" -f $Environment,$Name,$cells.Count)
