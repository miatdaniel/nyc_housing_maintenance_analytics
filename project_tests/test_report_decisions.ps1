<#
.SYNOPSIS
Reconciles the decision-page measures and real observation comparisons with SQL.
#>
param(
    [Parameter(Mandatory)][string]$SubscriptionId,
    [Parameter(Mandatory)][string]$StatePath,
    [ValidateSet('dev','test','prod')][string]$Environment='dev'
)

. "$PSScriptRoot\..\deployment\fabric_api.ps1"
$state=Get-Content -LiteralPath $StatePath -Raw|ConvertFrom-Json
$target=$state.environments.$Environment
$token=& az account get-access-token --subscription $SubscriptionId --resource 'https://analysis.windows.net/powerbi/api' --query accessToken --output tsv
if ($LASTEXITCODE -ne 0) {throw 'Decision-page test authentication fails.'}

function Invoke-DecisionQuery {
    param([string]$Query)
    $response=Invoke-RestMethod -Method POST `
        -Uri "https://api.powerbi.com/v1.0/myorg/groups/$($target.workspace_id)/datasets/$($target.semantic_model_housing)/executeQueries" `
        -Headers @{Authorization='Bearer '+$token} -ContentType 'application/json' `
        -Body (@{queries=@(@{query=$Query});serializerSettings=@{includeNulls=$true}}|ConvertTo-Json -Depth 10 -Compress) -TimeoutSec 120
    if ($response.error -or $response.results[0].error) {throw 'A decision-page measure query fails.'}
    return @($response.results[0].tables[0].rows)
}

$sql=& "$PSScriptRoot\..\deployment\deploy_sql.ps1" -SubscriptionId $SubscriptionId -StatePath $StatePath -Environment $Environment -Query @'
WITH scopes AS (
    SELECT 'all' AS scope,CAST(NULL AS varchar(200)) AS street,CAST(NULL AS varchar(40)) AS number
    UNION ALL SELECT 'street','PARK HILL AVENUE',NULL
    UNION ALL SELECT 'property','PARK HILL AVENUE','185'
), records AS (
    SELECT v.violation_id,v.building_id,v.source_class,v.inspection_date,b.street_name,b.house_number
    FROM dbo.fact_violation AS v JOIN dbo.dimension_building AS b ON b.building_id=v.building_id
    WHERE v.record_status='open'
)
SELECT s.scope,COUNT_BIG(v.violation_id) AS open_records,
       SUM(CASE WHEN v.source_class='C' THEN CAST(1 AS bigint) ELSE 0 END) AS urgent_records,
       COUNT(DISTINCT CASE WHEN v.source_class='C' THEN v.building_id END) AS urgent_buildings,
       MIN(v.inspection_date) AS oldest_inspection
FROM scopes AS s LEFT JOIN records AS v
ON (s.street IS NULL OR v.street_name=s.street) AND (s.number IS NULL OR v.house_number=s.number)
GROUP BY s.scope ORDER BY s.scope;
'@
$expected=@($sql|ConvertFrom-Json)
$row='ROW("scope","{0}","open_records",[selected_open_records],"urgent_records",[selected_urgent_records],"urgent_buildings",[urgent_buildings],"oldest_inspection",[oldest_open_inspection])'
$dax='EVALUATE UNION('+($row-f'all')+', CALCULATETABLE('+($row-f'street')+
    ', dimension_building[street_name]="PARK HILL AVENUE"), CALCULATETABLE('+($row-f'property')+
    ', dimension_building[street_name]="PARK HILL AVENUE", dimension_building[house_number]="185"))'
$actual=Invoke-DecisionQuery $dax
if ($actual.Count -ne $expected.Count) {throw 'The filtered decision-page scopes do not match SQL.'}
foreach ($scope in $expected) {
    $match=@($actual|Where-Object {$_.'[scope]' -eq $scope.scope})
    if ($match.Count -ne 1) {throw 'A filtered property scope is missing or duplicated.'}
    foreach ($measure in @('open_records','urgent_records','urgent_buildings')) {
        if ([long]$match[0].('['+$measure+']') -ne [long]$scope.$measure) {
            throw ('Filtered decision measure differs from SQL: '+$scope.scope+' / '+$measure)
        }
    }
    if (([datetime]$match[0].'[oldest_inspection]').Date -ne ([datetime]$scope.oldest_inspection).Date) {
        throw 'The oldest inspection card differs from the selected open records.'
    }
}

$sql=& "$PSScriptRoot\..\deployment\deploy_sql.ps1" -SubscriptionId $SubscriptionId -StatePath $StatePath -Environment $Environment -Query @'
SELECT TOP(1) building_id,COUNT_BIG(*) AS open_records
FROM dbo.fact_violation WHERE record_status='open'
GROUP BY building_id HAVING SUM(CASE WHEN source_class='C' THEN 1 ELSE 0 END)=0
ORDER BY building_id;
'@
$noUrgent=(@($sql|ConvertFrom-Json))[0]
if ($null -eq $noUrgent) {throw 'No real no-class-C property is available to verify the zero-value card.'}
$zeroCase=(Invoke-DecisionQuery (
    'EVALUATE CALCULATETABLE(ROW("open",[selected_open_records],"urgent",[selected_urgent_records],"buildings",[urgent_buildings]),dimension_building[building_id]='+[long]$noUrgent.building_id+')'))[0]
if ($zeroCase.'[urgent]' -ne 0 -or $zeroCase.'[buildings]' -ne 0 -or [long]$zeroCase.'[open]' -ne [long]$noUrgent.open_records) {
    throw 'The property cards show a blank or an incorrect count when no class-C records exist.'
}

$sql=& "$PSScriptRoot\..\deployment\deploy_sql.ps1" -SubscriptionId $SubscriptionId -StatePath $StatePath -Environment $Environment -Query @'
SELECT TOP(8) b.street_name,COUNT_BIG(*) AS urgent
FROM dbo.fact_violation AS v JOIN dbo.dimension_building AS b ON b.building_id=v.building_id
WHERE v.record_status='open' AND v.source_class='C'
GROUP BY b.street_name ORDER BY urgent DESC,b.street_name;
'@
$expectedStreets=@($sql|ConvertFrom-Json)
$actualStreets=Invoke-DecisionQuery @'
EVALUATE FILTER(
    SUMMARIZECOLUMNS(dimension_building[street_name],"urgent",[top_street_urgent]),
    NOT ISBLANK([urgent]))
ORDER BY [urgent] DESC,dimension_building[street_name]
'@
if ($actualStreets.Count -ne $expectedStreets.Count) {throw 'The top-eight chart does not contain exactly the expected streets.'}
for ($index=0;$index -lt $expectedStreets.Count;$index++) {
    if ($actualStreets[$index].'dimension_building[street_name]' -ne $expectedStreets[$index].street_name -or
        [long]$actualStreets[$index].'[urgent]' -ne [long]$expectedStreets[$index].urgent) {
        throw 'The urgent-street chart ranking or count differs from SQL.'
    }
}

$sql=& "$PSScriptRoot\..\deployment\deploy_sql.ps1" -SubscriptionId $SubscriptionId -StatePath $StatePath -Environment $Environment -Query @'
WITH dates AS (SELECT DISTINCT observation_date FROM dbo.load_history),
last_date AS (SELECT MAX(observation_date) AS observation_date FROM dates),
previous_date AS (SELECT MAX(observation_date) AS observation_date FROM dates WHERE observation_date<(SELECT observation_date FROM last_date))
SELECT (SELECT COUNT(*) FROM dates) AS observation_days,
 (SELECT SUM(open_count) FROM dbo.fact_backlog_day WHERE observation_date=(SELECT observation_date FROM last_date)) AS latest_backlog,
 (SELECT SUM(open_count) FROM dbo.fact_backlog_day WHERE source_class='C' AND observation_date=(SELECT observation_date FROM last_date)) AS latest_urgent,
 (SELECT SUM(open_count) FROM dbo.fact_backlog_day WHERE observation_date=(SELECT observation_date FROM previous_date)) AS previous_backlog;
'@
$history=(@($sql|ConvertFrom-Json))[0]
$historyMeasure=(Invoke-DecisionQuery @'
EVALUATE ROW("observation_days",[observation_days],"latest_backlog",[latest_observed_backlog],
 "latest_urgent",[latest_observed_urgent],"previous_backlog",[previous_observed_backlog],
 "change",[observed_backlog_change],"change_label",[observed_change_label],"reading",[progress_reading])
'@)[0]
foreach ($measure in @('observation_days','latest_backlog','latest_urgent')) {
    if ([long]$historyMeasure.('['+$measure+']') -ne [long]$history.$measure) {
        throw ('The history page adds or omits recorded balances: '+$measure)
    }
}
if ($null -eq $history.previous_backlog) {
    if ($null -ne $historyMeasure.'[previous_backlog]' -or $null -ne $historyMeasure.'[change]' -or
        $historyMeasure.'[change_label]' -ne 'No comparison yet') {
        throw 'The baseline-only page invents a previous observation or change.'
    }
} elseif ([long]$historyMeasure.'[previous_backlog]' -ne [long]$history.previous_backlog -or
    [long]$historyMeasure.'[change]' -ne ([long]$history.latest_backlog-[long]$history.previous_backlog)) {
    throw 'The comparison does not match the two latest real saved observations.'
}
$severity=Invoke-DecisionQuery @'
EVALUATE SUMMARIZECOLUMNS(dimension_violation_class[source_class],"open_records",[latest_severity_backlog])
'@
$severityTotal=($severity|ForEach-Object {[long]$_.'[open_records]'}|Measure-Object -Sum).Sum
if (@($severity|Where-Object {$_.'dimension_violation_class[source_class]' -notin @('A','B','C','I')}).Count -or
    $severityTotal -ne [long]$history.latest_backlog) {
    throw 'The latest severity chart adds an undocumented category or does not balance to the snapshot.'
}
$result=@{
    environment=$Environment;filtered_property_scopes=$expected.Count;top_streets=$actualStreets.Count
    observation_days=$history.observation_days;latest_open=$history.latest_backlog
    latest_urgent=$history.latest_urgent;comparison=$historyMeasure.'[change_label]'
    no_urgent_property_shows_zero=$true;previous_observation_invented=$false;result='passed'
}
$result|ConvertTo-Json -Depth 10|Set-Content -LiteralPath `
    (Join-Path ([IO.Path]::GetDirectoryName($StatePath)) ($Environment+'_report_decision_tests.json')) -Encoding utf8
Remove-Variable token
$result|ConvertTo-Json -Depth 10
