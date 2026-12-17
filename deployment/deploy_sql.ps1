<#
.SYNOPSIS
Applies versioned SQL files to the selected project Warehouse.
#>
param(
    [Parameter(Mandatory)][string]$SubscriptionId,
    [Parameter(Mandatory)][string]$StatePath,
    [ValidateSet('dev','test','prod')][string]$Environment = 'dev',
    [string[]]$Files
)

. "$PSScriptRoot\fabric_api.ps1"
Add-Type -AssemblyName System.Data
$state = Get-Content -LiteralPath $StatePath -Raw | ConvertFrom-Json
$target = $state.environments.$Environment
$warehouse = Invoke-FabricRequest -Path "workspaces/$($target.workspace_id)/warehouses/$($target.warehouse_housing_gold)" -SubscriptionId $SubscriptionId
$accessToken = & az account get-access-token --subscription $SubscriptionId --resource 'https://database.windows.net/' --query accessToken --output tsv
if ($LASTEXITCODE -ne 0) { throw 'Warehouse token acquisition fails.' }
$connection = [System.Data.SqlClient.SqlConnection]::new(
    "Server=tcp:$($warehouse.properties.connectionString),1433;Database=warehouse_housing_gold;Encrypt=True;TrustServerCertificate=False;Connection Timeout=60;"
)
$connection.AccessToken = $accessToken
try {
    $connection.Open()
    foreach ($file in $Files) {
        $sql = Get-Content -LiteralPath $file -Raw
        foreach ($batch in [regex]::Split($sql, '(?im)^\s*GO\s*$')) {
            if ([string]::IsNullOrWhiteSpace($batch)) { continue }
            $command = $connection.CreateCommand()
            $command.CommandTimeout = 180
            $command.CommandText = $batch
            $command.ExecuteNonQuery() | Out-Null
            $command.Dispose()
        }
        Write-Output ('Applied SQL to ' + $Environment + ': ' + [IO.Path]::GetFileName($file))
    }
} finally {
    $connection.Dispose()
    Remove-Variable accessToken
}
