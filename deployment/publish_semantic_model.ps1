<#
.SYNOPSIS
Creates the shared reporting model directly over the selected Gold Warehouse.
#>
param(
    [Parameter(Mandatory)][string]$SubscriptionId,
    [Parameter(Mandatory)][string]$StatePath,
    [ValidateSet('dev','test','prod')][string]$Environment = 'dev'
)

. "$PSScriptRoot\fabric_api.ps1"
$state = Get-Content -LiteralPath $StatePath -Raw | ConvertFrom-Json
$target = $state.environments.$Environment
$specifications = @(
    @{ name='dimension_building'; description='Official buildings in the selected borough.'; columns=[ordered]@{
        building_id='int64'; borough='string'; house_number='string'; street_name='string'; postal_code='string'; building_type='string'; building_record_source='string'
    }},
    @{ name='dimension_violation_class'; description='Published source classes with clear reporting labels.'; columns=[ordered]@{
        source_class='string'; class_description='string'
    }},
    @{ name='fact_violation'; description='The latest accepted state of each recorded violation.'; columns=[ordered]@{
        violation_id='int64'; building_id='int64'; source_class='string'; record_status='string';
        inspection_date='dateTime'; status_date='dateTime'; violation_description='string'
    }},
    @{ name='fact_backlog_day'; description='Open records observed on each successful load date; balances do not add across dates.'; columns=[ordered]@{
        observation_date='dateTime'; building_id='int64'; source_class='string'; open_count='int64'
    }},
    @{ name='load_history'; description='Committed Warehouse runs and their reconciled record counts.'; columns=[ordered]@{
        run_id='string'; observation_date='dateTime'; completed_at='dateTime'; total_buildings='int64';
        total_violations='int64'; open_violations='int64'; load_status='string'
    }},
    @{ name='alert_test_values'; description='Clearly labelled alert demonstration values, not actual Azure charges.'; columns=[ordered]@{
        observation_time='dateTime'; test_budget='decimal'; test_spend='decimal'; threshold_percent='decimal'; is_test='boolean'; test_forecast='decimal'
    }},
    @{ name='cost_history'; description='Private actual and forecast billing observations for the entire supplied capacity, not an exact project allocation.'; columns=[ordered]@{
        observed_at='dateTime';period_start='dateTime';actual_cost='decimal';forecast_cost='decimal';
        currency='string';scope_label='string';source_status='string'
    }},
    @{ name='pipeline_health'; description='Independent observations of the project pipeline and unresolved quality records.'; columns=[ordered]@{
        observed_at='dateTime';pipeline_status='string';started_at='dateTime';ended_at='dateTime';
        last_publication_at='dateTime';unresolved_quality_rows='int64';health_status='string'
    }}
)
$tables = foreach ($specification in $specifications) {
    $columns = foreach ($entry in $specification.columns.GetEnumerator()) {
        $column = @{
            name=$entry.Key; dataType=$entry.Value; sourceColumn=$entry.Key
            summarizeBy='none'; description=($entry.Key -replace '_',' ')
        }
        if ($entry.Value -eq 'dateTime') {
            $column.formatString = if ($entry.Key.EndsWith('_date')) { 'yyyy-MM-dd' } else { 'yyyy-MM-dd HH:mm' }
        }
        $column
    }
    @{
        name=$specification.name; description=$specification.description; columns=@($columns)
        partitions=@(@{
            name=($specification.name + '_partition'); mode='directLake'
            source=@{ type='entity'; entityName=$specification.name; schemaName='dbo'; expressionSource='housing_source' }
        })
    }
}
$violationTable = $tables | Where-Object name -eq 'fact_violation'
$violationTable.measures = @(
    @{ name='open_violations'; expression='CALCULATE(COUNTROWS(fact_violation), fact_violation[record_status] = "open")'; formatString='#,0'; description='Counts officially open records in the current selection.' },
    @{ name='urgent_violations'; expression='CALCULATE([open_violations], fact_violation[source_class] = "C")'; formatString='#,0'; description='Counts open source-class C records without an invented score.' },
    @{ name='hazardous_violations'; expression='CALCULATE([open_violations], fact_violation[source_class] = "B")'; formatString='#,0'; description='Counts open source-class B records.' },
    @{ name='affected_buildings'; expression='CALCULATE(DISTINCTCOUNT(fact_violation[building_id]), fact_violation[record_status] = "open")'; formatString='#,0'; description='Counts buildings with an open recorded violation.' }
)
($tables | Where-Object name -eq 'fact_backlog_day').measures = @(
    @{ name='observed_backlog'; expression='SUM(fact_backlog_day[open_count])'; formatString='#,0'; description='Counts open records within a single observation date. Use the date on the chart axis.' }
)
($tables | Where-Object name -eq 'load_history').measures = @(
    @{ name='last_load_utc'; expression='MAX(load_history[completed_at])'; formatString='yyyy-MM-dd HH:mm'; description='Shows the most recent committed Warehouse load in UTC.' },
    @{ name='loaded_violations'; expression='MAXX(TOPN(1, load_history, load_history[completed_at], DESC), load_history[total_violations])'; formatString='#,0'; description='Shows total known violation records in the most recent committed load.' }
)
($tables | Where-Object name -eq 'alert_test_values').measures = @(
    @{ name='test_budget_used_percent'; expression='VAR latest_time = MAX(alert_test_values[observation_time]) RETURN CALCULATE(DIVIDE(SUM(alert_test_values[test_spend]), SUM(alert_test_values[test_budget])) * 100, alert_test_values[observation_time] = latest_time)'; formatString='0.0"%"'; description='Shows the latest demonstration percentage, not real spending.' },
    @{ name='test_forecast_percent'; expression='VAR latest_time = MAX(alert_test_values[observation_time]) RETURN CALCULATE(DIVIDE(SUM(alert_test_values[test_forecast]), SUM(alert_test_values[test_budget])) * 100, alert_test_values[observation_time] = latest_time)'; formatString='0.0"%"'; description='Shows a labelled test forecast percentage, not the Azure forecast.' }
)
($tables | Where-Object name -eq 'cost_history').measures = @(
    @{name='capacity_actual_cost';expression='MAXX(TOPN(1, cost_history, cost_history[observed_at], DESC), cost_history[actual_cost])';formatString='#,0.00';description='Shows reported month-to-date costs for the supplied capacity.'},
    @{name='capacity_forecast_cost';expression='MAXX(TOPN(1, cost_history, cost_history[observed_at], DESC), cost_history[forecast_cost])';formatString='#,0.00';description='Shows the provider month-end forecast including reported actual charges.'},
    @{name='billing_currency';expression='MAXX(TOPN(1, cost_history, cost_history[observed_at], DESC), cost_history[currency])';description='Identifies the currency supplied by the billing service.'},
    @{name='cost_observed_utc';expression='MAX(cost_history[observed_at])';formatString='yyyy-MM-dd HH:mm';description='Shows when this billing observation is retrieved in UTC.'}
)
($tables | Where-Object name -eq 'pipeline_health').measures = @(
    @{name='latest_health_status';expression='VAR state = MAXX(TOPN(1, pipeline_health, pipeline_health[observed_at], DESC), pipeline_health[health_status]) RETURN SUBSTITUTE(state, "_", " ")';description='Shows whether the latest independent publication and quality check needs attention.'},
    @{name='latest_pipeline_status';expression='MAXX(TOPN(1, pipeline_health, pipeline_health[observed_at], DESC), pipeline_health[pipeline_status])';description='Shows the latest independently observed pipeline state.'},
    @{name='pending_quality_records';expression='MAXX(TOPN(1, pipeline_health, pipeline_health[observed_at], DESC), pipeline_health[unresolved_quality_rows])';formatString='#,0';description='Counts quality records still awaiting a documented resolution.'}
)
$relations = @(
    @{ name='relationship_violation_building'; fromTable='fact_violation'; fromColumn='building_id'; toTable='dimension_building'; toColumn='building_id' },
    @{ name='relationship_violation_class'; fromTable='fact_violation'; fromColumn='source_class'; toTable='dimension_violation_class'; toColumn='source_class' },
    @{ name='relationship_backlog_building'; fromTable='fact_backlog_day'; fromColumn='building_id'; toTable='dimension_building'; toColumn='building_id' },
    @{ name='relationship_backlog_class'; fromTable='fact_backlog_day'; fromColumn='source_class'; toTable='dimension_violation_class'; toColumn='source_class' }
)
foreach ($relation in $relations) {
    $relation.fromCardinality='many'; $relation.toCardinality='one'; $relation.crossFilteringBehavior='oneDirection'
}
$sourceUrl = "https://onelake.dfs.fabric.microsoft.com/$($target.workspace_id)/$($target.warehouse_housing_gold)"
$model = @{
    name='semantic_model_housing'
    compatibilityLevel=1702
    model=@{
        culture='en-US'; sourceQueryCulture='en-US'; defaultPowerBIDataSourceVersion='powerBI_V3'
        discourageImplicitMeasures=$true
        tables=@($tables); relationships=$relations
        expressions=@(
            @{ name='OneLakeSourceUrl'; kind='m'; expression=('"' + $sourceUrl + '" meta [IsParameterQuery=true, IsParameterQueryRequired=true, Type="Text"]') },
            @{ name='housing_source'; kind='m'; expression='let source = AzureStorage.DataLake(OneLakeSourceUrl, [HierarchicalNavigation=true]) in source' }
        )
    }
}
$parts = @(
    @{ path='model.bim'; payload=[Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes(($model|ConvertTo-Json -Depth 60 -Compress))); payloadType='InlineBase64' },
    @{ path='definition.pbism'; payload=[Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes('{"version":"5.0","settings":{"qnaEnabled":false}}')); payloadType='InlineBase64' }
)
$definition = @{ format='TMSL'; parts=$parts }
$name = 'semantic_model_housing'
$matches = @(Get-FabricCollection -Path "workspaces/$($target.workspace_id)/items" -SubscriptionId $SubscriptionId |
    Where-Object { $_.type -eq 'SemanticModel' -and $_.displayName -eq $name })
if ($matches.Count -gt 1) { throw 'The housing semantic model name is ambiguous.' }
if ($matches.Count -eq 0) {
    $item = Invoke-FabricRequest -Method POST -Path "workspaces/$($target.workspace_id)/semanticModels" -SubscriptionId $SubscriptionId -Body @{
        displayName=$name; description='Defines consistent housing measures and relationships over the Gold reporting tables.'
        folderId=$target.folder_id; definition=$definition
    }
} else {
    $item = $matches[0]
    Invoke-FabricRequest -Method POST -Path "workspaces/$($target.workspace_id)/semanticModels/$($item.id)/updateDefinition" -SubscriptionId $SubscriptionId -Body @{definition=$definition} -NoResult | Out-Null
}
$target | Add-Member -NotePropertyName semantic_model_housing -NotePropertyValue $item.id -Force
$state | ConvertTo-Json -Depth 20 | Set-Content -LiteralPath $StatePath -Encoding utf8
Write-Output ("Published {0}: semantic_model_housing. Data/query validation remains separate." -f $Environment)
