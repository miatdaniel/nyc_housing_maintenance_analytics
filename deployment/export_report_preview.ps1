<#
.SYNOPSIS
Exports an approved report page as PDF for a real rendering check.
#>
param(
    [Parameter(Mandatory)][string]$SubscriptionId,
    [Parameter(Mandatory)][string]$StatePath,
    [ValidateSet('dev','test','prod')][string]$Environment = 'dev',
    [string]$ReportName='report_housing_overview',
    [string]$PageName='page_maintenance_overview',
    [Parameter(Mandatory)][string]$OutputPath,
    [string]$FilterExpression
)

$ErrorActionPreference='Stop'
$state=Get-Content -LiteralPath $StatePath -Raw|ConvertFrom-Json
$target=$state.environments.$Environment
$reportId=$target.$ReportName
if (-not $reportId) {throw 'The requested report is missing from this environment.'}
$token=& az account get-access-token --subscription $SubscriptionId --resource 'https://analysis.windows.net/powerbi/api' --query accessToken --output tsv
if ($LASTEXITCODE -ne 0) {throw 'Power BI preview authentication fails.'}
$headers=@{Authorization=('Bearer '+$token)}
$base="https://api.powerbi.com/v1.0/myorg/groups/$($target.workspace_id)/reports/$reportId"
$body=@{format='PDF';powerBIReportConfiguration=@{pages=@(@{pageName=$PageName});settings=@{locale='en-US'}}}
if ($FilterExpression) {
    $body.powerBIReportConfiguration.reportLevelFilters=@(@{filter=$FilterExpression})
}
$export=Invoke-RestMethod -Method Post -Uri ($base+'/ExportTo') -Headers $headers -ContentType 'application/json' -Body ($body|ConvertTo-Json -Depth 10 -Compress) -TimeoutSec 120
if (-not $export.id) {throw 'Power BI does not return an export identifier.'}
$deadline=[DateTimeOffset]::UtcNow.AddMinutes(10)
do {
    Start-Sleep -Seconds 15
    $result=Invoke-RestMethod -Uri ($base+'/exports/'+$export.id) -Headers $headers -TimeoutSec 120
    if ($result.status -eq 'Failed') {throw ('Power BI rendering fails: '+($result|ConvertTo-Json -Depth 15 -Compress))}
    if ([DateTimeOffset]::UtcNow -gt $deadline) {throw 'The report rendering check exceeds the wait limit.'}
} while ($result.status -ne 'Succeeded')
Invoke-WebRequest -Uri ($base+'/exports/'+$export.id+'/file') -Headers $headers -OutFile $OutputPath -TimeoutSec 120|Out-Null
Remove-Variable token
Write-Output 'The report page renders successfully and its PDF is saved for visual and value checks.'
