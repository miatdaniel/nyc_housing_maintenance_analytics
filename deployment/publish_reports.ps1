<#
.SYNOPSIS
Publishes simple business and operational reports over the checked housing model.
#>
param(
    [Parameter(Mandatory)][string]$SubscriptionId,
    [Parameter(Mandatory)][string]$StatePath,
    [ValidateSet('dev','test','prod')][string]$Environment = 'dev'
)

. "$PSScriptRoot\fabric_api.ps1"
$state = Get-Content -LiteralPath $StatePath -Raw | ConvertFrom-Json
$target = $state.environments.$Environment
if (-not $target.semantic_model_housing) { throw 'Create the reporting semantic model first.' }

function New-Projection {
    param([string]$Table,[string]$Property,[string]$Label,[switch]$Measure)
    $expression = @{ Expression=@{SourceRef=@{Entity=$Table}}; Property=$Property }
    $field = if ($Measure) { @{Measure=$expression} } else { @{Column=$expression} }
    return @{field=$field;queryRef="$Table.$Property";nativeQueryRef=$Label;displayName=$Label}
}

function New-ReportVisual {
    param(
        [string]$Name,[string]$Type,[string]$Title,
        [int]$X,[int]$Y,[int]$Width,[int]$Height,[hashtable]$QueryState
    )
    $visual=@{
        '$schema'='https://developer.microsoft.com/json-schemas/fabric/item/report/definition/visualContainer/2.0.0/schema.json'
        name=$Name
        position=@{x=$X;y=$Y;z=0;width=$Width;height=$Height;tabOrder=$Y+$X}
        visual=@{
            visualType=$Type
            drillFilterOtherVisuals=$true
            query=@{queryState=$QueryState}
            visualContainerObjects=@{
                title=@(@{properties=@{
                    show=@{expr=@{Literal=@{Value='true'}}}
                    text=@{expr=@{Literal=@{Value=("'" + $Title.Replace("'","''") + "'")}}}
                    fontSize=@{expr=@{Literal=@{Value='14D'}}}
                }})
            }
        }
    }
    if ($Type -eq 'card') {
        $fontSize=if ($Name -match 'load|observation|check') {'18D'} else {'32D'}
        $visual.visual.objects=@{
            labels=@(@{properties=@{
                labelDisplayUnits=@{expr=@{Literal=@{Value='1D'}}}
                fontSize=@{expr=@{Literal=@{Value=$fontSize}}}
            }})
            categoryLabels=@(@{properties=@{show=@{expr=@{Literal=@{Value='false'}}}}})
        }
    }
    if ($Type -eq 'slicer') {
        $visual.visual.objects=@{data=@(@{properties=@{mode=@{expr=@{Literal=@{Value="'Dropdown'"}}}}})}
    }
    if ($Type -eq 'barChart') {
        $visual.visual.objects=@{categoryAxis=@(@{properties=@{
            showAxisTitle=@{expr=@{Literal=@{Value='false'}}}
            fontSize=@{expr=@{Literal=@{Value='10D'}}}
            maxSize=@{expr=@{Literal=@{Value='50D'}}}
        }})}
    }
    return $visual
}

function Add-ReportPart {
    param([Collections.Generic.List[object]]$Parts,[string]$Path,[object]$Content)
    $json = $Content | ConvertTo-Json -Depth 80 -Compress
    $Parts.Add(@{path=$Path;payload=[Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($json));payloadType='InlineBase64'})
}

$overviewVisuals = @(
    (New-ReportVisual -Name 'card_open_records' -Type 'card' -Title 'Recorded open violations' -X 30 -Y 30 -Width 290 -Height 130 -QueryState @{
        Values=@{projections=@((New-Projection 'fact_violation' 'open_violations' 'Open violations' -Measure))}
    }),
    (New-ReportVisual -Name 'card_immediate_hazards' -Type 'card' -Title 'Immediately hazardous: class C' -X 340 -Y 30 -Width 290 -Height 130 -QueryState @{
        Values=@{projections=@((New-Projection 'fact_violation' 'urgent_violations' 'Immediately hazardous' -Measure))}
    }),
    (New-ReportVisual -Name 'card_affected_buildings' -Type 'card' -Title 'Buildings with open records' -X 650 -Y 30 -Width 290 -Height 130 -QueryState @{
        Values=@{projections=@((New-Projection 'fact_violation' 'affected_buildings' 'Affected buildings' -Measure))}
    }),
    (New-ReportVisual -Name 'card_latest_check' -Type 'card' -Title 'Latest successful load: UTC' -X 960 -Y 30 -Width 290 -Height 130 -QueryState @{
        Values=@{projections=@((New-Projection 'load_history' 'last_load_utc' 'Last successful load UTC' -Measure))}
    }),
    (New-ReportVisual -Name 'chart_open_by_class' -Type 'barChart' -Title 'Select a published class to filter the review list' -X 30 -Y 190 -Width 500 -Height 460 -QueryState @{
        Category=@{projections=@((New-Projection 'dimension_violation_class' 'class_description' 'Published class'))}
        Y=@{projections=@((New-Projection 'fact_violation' 'open_violations' 'Open records' -Measure))}
    }),
    (New-ReportVisual -Name 'table_building_priorities' -Type 'tableEx' -Title 'Buildings for review: highest class C counts first' -X 560 -Y 190 -Width 690 -Height 460 -QueryState @{
        Values=@{projections=@(
            (New-Projection 'dimension_building' 'house_number' 'Number'),
            (New-Projection 'dimension_building' 'street_name' 'Street'),
            (New-Projection 'dimension_building' 'postal_code' 'Postal code'),
            (New-Projection 'dimension_building' 'building_record_source' 'Address source'),
            (New-Projection 'fact_violation' 'urgent_violations' 'Class C' -Measure),
            (New-Projection 'fact_violation' 'open_violations' 'Open records' -Measure)
        )}
    })
)
$detailVisuals = @(
    (New-ReportVisual -Name 'filter_building' -Type 'slicer' -Title 'Street name' -X 30 -Y 30 -Width 380 -Height 130 -QueryState @{
        Values=@{projections=@((New-Projection 'dimension_building' 'street_name' 'Street name'))}
    }),
    (New-ReportVisual -Name 'filter_status' -Type 'slicer' -Title 'Recorded status' -X 440 -Y 30 -Width 380 -Height 130 -QueryState @{
        Values=@{projections=@((New-Projection 'fact_violation' 'record_status' 'Recorded status'))}
    }),
    (New-ReportVisual -Name 'filter_detail_class' -Type 'slicer' -Title 'Published class' -X 850 -Y 30 -Width 400 -Height 130 -QueryState @{
        Values=@{projections=@((New-Projection 'dimension_violation_class' 'class_description' 'Published class'))}
    }),
    (New-ReportVisual -Name 'table_violation_detail' -Type 'tableEx' -Title 'Official findings: a recorded closure does not confirm a physical repair' -X 30 -Y 190 -Width 1220 -Height 460 -QueryState @{
        Values=@{projections=@(
            (New-Projection 'dimension_building' 'house_number' 'Number'),
            (New-Projection 'dimension_building' 'street_name' 'Street'),
            (New-Projection 'fact_violation' 'violation_id' 'Violation identifier'),
            (New-Projection 'fact_violation' 'source_class' 'Class'),
            (New-Projection 'fact_violation' 'record_status' 'Status'),
            (New-Projection 'fact_violation' 'inspection_date' 'Inspection date'),
            (New-Projection 'fact_violation' 'violation_description' 'Published finding')
        )}
    })
)
$overviewVisuals[-1].visual.query.sortDefinition = @{
    sort=@(@{
        field=@{Measure=@{Expression=@{SourceRef=@{Entity='fact_violation'}};Property='urgent_violations'}}
        direction='Descending'
    })
}
$historyVisuals = @(
    (New-ReportVisual -Name 'chart_observed_backlog' -Type 'lineChart' -Title 'Observed open backlog: history starts with this project' -X 30 -Y 30 -Width 1220 -Height 470 -QueryState @{
        Category=@{projections=@((New-Projection 'fact_backlog_day' 'observation_date' 'Observation date'))}
        Y=@{projections=@((New-Projection 'fact_backlog_day' 'observed_backlog' 'Open records at observation' -Measure))}
    }),
    (New-ReportVisual -Name 'card_last_observation' -Type 'card' -Title 'Latest Warehouse load: UTC' -X 30 -Y 530 -Width 590 -Height 130 -QueryState @{
        Values=@{projections=@((New-Projection 'load_history' 'last_load_utc' 'Last successful load UTC' -Measure))}
    })
)
$operationsVisuals = @(
    (New-ReportVisual -Name 'card_last_load' -Type 'card' -Title 'Latest committed load: UTC' -X 30 -Y 30 -Width 590 -Height 140 -QueryState @{
        Values=@{projections=@((New-Projection 'load_history' 'last_load_utc' 'Last load UTC' -Measure))}
    }),
    (New-ReportVisual -Name 'card_loaded_records' -Type 'card' -Title 'Known violation records' -X 650 -Y 30 -Width 600 -Height 140 -QueryState @{
        Values=@{projections=@((New-Projection 'load_history' 'loaded_violations' 'Loaded violations' -Measure))}
    }),
    (New-ReportVisual -Name 'table_load_history' -Type 'tableEx' -Title 'Committed Warehouse runs: report refresh is checked separately' -X 30 -Y 200 -Width 1220 -Height 440 -QueryState @{
        Values=@{projections=@(
            (New-Projection 'load_history' 'completed_at' 'Completed UTC'),
            (New-Projection 'load_history' 'load_status' 'Load status'),
            (New-Projection 'load_history' 'total_buildings' 'Buildings'),
            (New-Projection 'load_history' 'total_violations' 'Violations'),
            (New-Projection 'load_history' 'open_violations' 'Open records')
        )}
    })
)
$demoVisuals = @(
    (New-ReportVisual -Name 'card_test_budget_percent' -Type 'card' -Title 'TEST ONLY: budget percentage, not real charges' -X 30 -Y 30 -Width 590 -Height 180 -QueryState @{
        Values=@{projections=@((New-Projection 'alert_test_values' 'test_budget_used_percent' 'Test percentage' -Measure))}
    }),
    (New-ReportVisual -Name 'card_test_forecast' -Type 'card' -Title 'TEST ONLY: forecast percentage' -X 650 -Y 30 -Width 600 -Height 180 -QueryState @{
        Values=@{projections=@((New-Projection 'alert_test_values' 'test_forecast_percent' 'Test forecast percentage' -Measure))}
    }),
    (New-ReportVisual -Name 'table_alert_tests' -Type 'tableEx' -Title 'Demonstration values: alert condition is 85 percent or more' -X 30 -Y 250 -Width 1220 -Height 370 -QueryState @{
        Values=@{projections=@(
            (New-Projection 'alert_test_values' 'observation_time' 'Test time UTC'),
            (New-Projection 'alert_test_values' 'test_budget' 'Test budget'),
            (New-Projection 'alert_test_values' 'test_spend' 'Test spend'),
            (New-Projection 'alert_test_values' 'test_forecast' 'Test forecast'),
            (New-Projection 'alert_test_values' 'threshold_percent' 'Threshold'),
            (New-Projection 'alert_test_values' 'is_test' 'Test data')
        )}
    })
)
$costVisuals = @(
    (New-ReportVisual -Name 'card_capacity_actual' -Type 'card' -Title 'Capacity cost: month to date' -X 30 -Y 30 -Width 390 -Height 150 -QueryState @{
        Values=@{projections=@((New-Projection 'cost_history' 'capacity_actual_cost' 'Reported capacity cost' -Measure))}
    }),
    (New-ReportVisual -Name 'card_capacity_forecast' -Type 'card' -Title 'Capacity forecast: month end' -X 440 -Y 30 -Width 390 -Height 150 -QueryState @{
        Values=@{projections=@((New-Projection 'cost_history' 'capacity_forecast_cost' 'Provider forecast' -Measure))}
    }),
    (New-ReportVisual -Name 'card_billing_currency' -Type 'card' -Title 'Billing currency' -X 850 -Y 30 -Width 400 -Height 150 -QueryState @{
        Values=@{projections=@((New-Projection 'cost_history' 'billing_currency' 'Currency' -Measure))}
    }),
    (New-ReportVisual -Name 'table_capacity_costs' -Type 'tableEx' -Title 'Private billing: supplied capacity total, including other workloads' -X 30 -Y 220 -Width 1220 -Height 420 -QueryState @{
        Values=@{projections=@(
            (New-Projection 'cost_history' 'observed_at' 'Retrieved UTC'),
            (New-Projection 'cost_history' 'actual_cost' 'Reported cost'),
            (New-Projection 'cost_history' 'forecast_cost' 'Forecast'),
            (New-Projection 'cost_history' 'currency' 'Currency'),
            (New-Projection 'cost_history' 'source_status' 'Source status')
        )}
    })
)
$healthVisuals = @(
    (New-ReportVisual -Name 'card_pipeline_status' -Type 'card' -Title 'Latest project health' -X 30 -Y 30 -Width 590 -Height 150 -QueryState @{
        Values=@{projections=@((New-Projection 'pipeline_health' 'latest_health_status' 'Project health' -Measure))}
    }),
    (New-ReportVisual -Name 'card_quality_pending' -Type 'card' -Title 'Quality records awaiting review' -X 650 -Y 30 -Width 600 -Height 150 -QueryState @{
        Values=@{projections=@((New-Projection 'pipeline_health' 'pending_quality_records' 'Awaiting review' -Measure))}
    }),
    (New-ReportVisual -Name 'table_pipeline_health' -Type 'tableEx' -Title 'Independent checks: observations, not a replacement for full run history' -X 30 -Y 220 -Width 1220 -Height 420 -QueryState @{
        Values=@{projections=@(
            (New-Projection 'pipeline_health' 'observed_at' 'Observed UTC'),
            (New-Projection 'pipeline_health' 'pipeline_status' 'Pipeline status'),
            (New-Projection 'pipeline_health' 'last_publication_at' 'Last publication UTC'),
            (New-Projection 'pipeline_health' 'unresolved_quality_rows' 'Awaiting review'),
            (New-Projection 'pipeline_health' 'health_status' 'Health')
        )}
    })
)
$reports = @(
    @{name='report_housing_overview';description='Shows official housing findings, building review priorities, and observed backlog changes.';pages=@(
        @{name='page_maintenance_overview';title='Maintenance overview';visuals=$overviewVisuals},
        @{name='page_building_detail';title='Building detail';visuals=$detailVisuals},
        @{name='page_observed_history';title='Observed progress';visuals=$historyVisuals}
    )},
    @{name='report_housing_operations';description='Shows committed load results and clearly separated alert demonstration values.';pages=@(
        @{name='page_load_health';title='Load health';visuals=$operationsVisuals},
        @{name='page_pipeline_checks';title='Independent checks';visuals=$healthVisuals},
        @{name='page_capacity_costs';title='Capacity spending: private';visuals=$costVisuals},
        @{name='page_alert_demonstration';title='Alert demonstration: test only';visuals=$demoVisuals}
    )}
)

foreach ($report in $reports) {
    $parts = [Collections.Generic.List[object]]::new()
    Add-ReportPart $parts 'definition.pbir' @{
        '$schema'='https://developer.microsoft.com/json-schemas/fabric/item/report/definitionProperties/2.0.0/schema.json'
        version='4.0'; datasetReference=@{byConnection=@{connectionString="semanticmodelid=$($target.semantic_model_housing)"}}
    }
    Add-ReportPart $parts 'definition/version.json' @{
        '$schema'='https://developer.microsoft.com/json-schemas/fabric/item/report/definition/versionMetadata/1.0.0/schema.json'; version='2.0.0'
    }
    Add-ReportPart $parts 'definition/report.json' @{
        '$schema'='https://developer.microsoft.com/json-schemas/fabric/item/report/definition/report/3.1.0/schema.json'
        themeCollection=@{baseTheme=@{
            name='CY25SU12';type='SharedResources'
            reportVersionAtImport=@{visual='2.5.0';report='3.1.0';page='2.3.0'}
        }}
        settings=@{useEnhancedTooltips=$true;defaultFilterActionIsDataFilter=$true}
    }
    Add-ReportPart $parts 'definition/pages/pages.json' @{
        '$schema'='https://developer.microsoft.com/json-schemas/fabric/item/report/definition/pagesMetadata/1.0.0/schema.json'
        pageOrder=@($report.pages | ForEach-Object name);activePageName=$report.pages[0].name
    }
    foreach ($page in $report.pages) {
        Add-ReportPart $parts ("definition/pages/" + $page.name + '/page.json') @{
            '$schema'='https://developer.microsoft.com/json-schemas/fabric/item/report/definition/page/2.0.0/schema.json'
            name=$page.name;displayName=$page.title;displayOption='FitToPage';height=720;width=1280
        }
        foreach ($visual in $page.visuals) {
            Add-ReportPart $parts ("definition/pages/" + $page.name + '/visuals/' + $visual.name + '/visual.json') $visual
        }
    }
    $definition = @{format='PBIR';parts=@($parts.ToArray())}
    $matches = @(Get-FabricCollection -Path "workspaces/$($target.workspace_id)/items" -SubscriptionId $SubscriptionId |
        Where-Object { $_.type -eq 'Report' -and $_.displayName -eq $report.name })
    if ($matches.Count -gt 1) { throw ('Report name is ambiguous: ' + $report.name) }
    if ($matches.Count -eq 0) {
        $item = Invoke-FabricRequest -Method POST -Path "workspaces/$($target.workspace_id)/reports" -SubscriptionId $SubscriptionId -Body @{
            displayName=$report.name;description=$report.description;folderId=$target.folder_id;definition=$definition
        }
    } else {
        $item = $matches[0]
        Invoke-FabricRequest -Method POST -Path "workspaces/$($target.workspace_id)/reports/$($item.id)/updateDefinition" -SubscriptionId $SubscriptionId -Body @{definition=$definition} -NoResult | Out-Null
    }
    $target | Add-Member -NotePropertyName $report.name -NotePropertyValue $item.id -Force
    $state | ConvertTo-Json -Depth 20 | Set-Content -LiteralPath $StatePath -Encoding utf8
    Write-Output ("Published {0}: {1}. Visual validation remains separate." -f $Environment,$report.name)
}
