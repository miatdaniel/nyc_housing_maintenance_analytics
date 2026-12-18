<#
.SYNOPSIS
Publishes simple business and operational reports over the checked housing model.
#>
param(
    [Parameter(Mandatory)][string]$SubscriptionId,
    [Parameter(Mandatory)][string]$StatePath,
    [ValidateSet('dev','test','prod')][string]$Environment = 'dev',
    [ValidateSet('all','report_housing_overview','report_housing_operations')][string]$ReportName = 'all'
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

function Set-DecisionStyle {
    param([hashtable]$Visual,[string]$Accent='#2563EB',[string]$Background='#FFFFFF',[int]$ValueSize=30)
    $objects=$Visual.visual.visualContainerObjects
    $objects.background=@(@{properties=@{
        show=@{expr=@{Literal=@{Value='true'}}}
        color=@{solid=@{color=@{expr=@{Literal=@{Value=("'"+$Background+"'")}}}}}
        transparency=@{expr=@{Literal=@{Value='0D'}}}
    }})
    $objects.border=@(@{properties=@{
        show=@{expr=@{Literal=@{Value='true'}}}
        color=@{solid=@{color=@{expr=@{Literal=@{Value="'#E2E8F0'"}}}}}
        radius=@{expr=@{Literal=@{Value='10D'}}}
    }})
    $objects.title[0].properties.fontSize=@{expr=@{Literal=@{Value='12D'}}}
    $objects.title[0].properties.fontColor=@{solid=@{color=@{expr=@{Literal=@{Value="'#334155'"}}}}}
    if ($Visual.visual.visualType -eq 'card') {
        $Visual.visual.objects.labels[0].properties.fontSize=@{expr=@{Literal=@{Value=($ValueSize.ToString()+'D')}}}
        $Visual.visual.objects.labels[0].properties.color=@{solid=@{color=@{expr=@{Literal=@{Value=("'"+$Accent+"'")}}}}}
    }
    if ($Visual.visual.visualType -in @('barChart','columnChart')) {
        $Visual.visual.objects=@{
            categoryAxis=@(@{properties=@{
                showAxisTitle=@{expr=@{Literal=@{Value='false'}}}
                axisType=@{expr=@{Literal=@{Value="'Categorical'"}}}
                fontSize=@{expr=@{Literal=@{Value='10D'}}}
                maxSize=@{expr=@{Literal=@{Value='55D'}}}
            }})
            valueAxis=@(@{properties=@{
                showAxisTitle=@{expr=@{Literal=@{Value='false'}}}
                start=@{expr=@{Literal=@{Value='0D'}}}
                labelDisplayUnits=@{expr=@{Literal=@{Value='1D'}}}
                fontSize=@{expr=@{Literal=@{Value='10D'}}}
            }})
            labels=@(@{properties=@{
                show=@{expr=@{Literal=@{Value='true'}}}
                labelDisplayUnits=@{expr=@{Literal=@{Value='1D'}}}
                labelPrecision=@{expr=@{Literal=@{Value='0D'}}}
                fontSize=@{expr=@{Literal=@{Value='11D'}}}
            }})
            dataPoint=@(@{properties=@{
                defaultColor=@{solid=@{color=@{expr=@{Literal=@{Value=("'"+$Accent+"'")}}}}}
            }})
        }
    }
    if ($Visual.visual.visualType -eq 'slicer') {
        $Visual.visual.objects.header=@(@{properties=@{show=@{expr=@{Literal=@{Value='false'}}}}})
    }
    return $Visual
}

function New-TextPanel {
    param([string]$Name,[string]$Text,[int]$X,[int]$Y,[int]$Width,[int]$Height,
        [int]$Size=13,[string]$Color='#475569',[string]$Background='#F3F6FB')
    return @{
        '$schema'='https://developer.microsoft.com/json-schemas/fabric/item/report/definition/visualContainer/2.0.0/schema.json'
        name=$Name;position=@{x=$X;y=$Y;z=0;width=$Width;height=$Height;tabOrder=$Y+$X}
        visual=@{
            visualType='textbox'
            objects=@{general=@(@{properties=@{paragraphs=@(@{textRuns=@(@{
                value=$Text;textStyle=@{fontFamily='Segoe UI';fontSize=($Size.ToString()+'pt');color=$Color}
            })})}})}
            visualContainerObjects=@{background=@(@{properties=@{
                show=@{expr=@{Literal=@{Value='true'}}}
                color=@{solid=@{color=@{expr=@{Literal=@{Value=("'"+$Background+"'")}}}}}
                transparency=@{expr=@{Literal=@{Value='0D'}}}
            }})}
        }
    }
}

function Set-SeverityColors {
    param([hashtable]$Visual)
    foreach ($entry in @(
        @{label='Non-hazardous';color='#2563EB'},
        @{label='Hazardous';color='#E89422'},
        @{label='Immediately hazardous';color='#D83B48'},
        @{label='Unranked source I';color='#64748B'}
    )) {
        $Visual.visual.objects.dataPoint+=@{properties=@{
            fill=@{solid=@{color=@{expr=@{Literal=@{Value=("'"+$entry.color+"'")}}}}}
        };selector=@{data=@(@{scopeId=@{Comparison=@{
            ComparisonKind=0
            Left=@{Column=@{Expression=@{SourceRef=@{Entity='dimension_violation_class'}};Property='class_description'}}
            Right=@{Literal=@{Value=("'"+$entry.label+"'")}}
        }}})}}
    }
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
$findingVisuals = @(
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
$detailVisuals = @(
    (New-TextPanel 'heading_building_decisions' 'Building priorities  |  Where should the next inspection start?' 28 16 1224 54 -Size 22 -Color '#FFFFFF' -Background '#14263D'),
    (New-TextPanel 'instruction_building_filters' 'Filter to your area, then select a chart bar to focus the property queue. Full descriptions are in Findings register.' 28 74 1224 30 -Size 11),
    (Set-DecisionStyle (New-ReportVisual -Name 'filter_street_decision' -Type 'slicer' -Title 'Street' -X 28 -Y 112 -Width 548 -Height 64 -QueryState @{
        Values=@{projections=@((New-Projection 'dimension_building' 'street_name' 'Street'))}
    })),
    (Set-DecisionStyle (New-ReportVisual -Name 'filter_number_decision' -Type 'slicer' -Title 'Building number' -X 592 -Y 112 -Width 324 -Height 64 -QueryState @{
        Values=@{projections=@((New-Projection 'dimension_building' 'house_number' 'Building number'))}
    })),
    (Set-DecisionStyle (New-ReportVisual -Name 'filter_postcode_decision' -Type 'slicer' -Title 'Postal code' -X 932 -Y 112 -Width 320 -Height 64 -QueryState @{
        Values=@{projections=@((New-Projection 'dimension_building' 'postal_code' 'Postal code'))}
    })),
    (Set-DecisionStyle (New-ReportVisual -Name 'card_detail_open' -Type 'card' -Title 'Open records in this selection' -X 28 -Y 192 -Width 294 -Height 108 -QueryState @{
        Values=@{projections=@((New-Projection 'fact_violation' 'selected_open_records' 'Open records' -Measure))}
    })),
    (Set-DecisionStyle (New-ReportVisual -Name 'card_detail_urgent' -Type 'card' -Title 'Immediately hazardous  |  Class C' -X 338 -Y 192 -Width 294 -Height 108 -QueryState @{
        Values=@{projections=@((New-Projection 'fact_violation' 'selected_urgent_records' 'Class C' -Measure))}
    }) -Accent '#D83B48' -Background '#FFF1F2'),
    (Set-DecisionStyle (New-ReportVisual -Name 'card_detail_urgent_buildings' -Type 'card' -Title 'Buildings with class C records' -X 648 -Y 192 -Width 294 -Height 108 -QueryState @{
        Values=@{projections=@((New-Projection 'fact_violation' 'urgent_buildings' 'Urgent buildings' -Measure))}
    }) -Accent '#D83B48'),
    (Set-DecisionStyle (New-ReportVisual -Name 'card_detail_oldest' -Type 'card' -Title 'Oldest open-record inspection' -X 958 -Y 192 -Width 294 -Height 108 -QueryState @{
        Values=@{projections=@((New-Projection 'fact_violation' 'oldest_open_inspection' 'Oldest inspection' -Measure))}
    }) -ValueSize 23 -Accent '#334155'),
    (Set-DecisionStyle (New-ReportVisual -Name 'chart_detail_severity' -Type 'barChart' -Title 'What is the severity of the open records?' -X 28 -Y 316 -Width 576 -Height 270 -QueryState @{
        Category=@{projections=@((New-Projection 'dimension_violation_class' 'class_description' 'Severity'))}
        Y=@{projections=@((New-Projection 'fact_violation' 'open_violations' 'Open records' -Measure))}
    })),
    (Set-DecisionStyle (New-ReportVisual -Name 'chart_detail_urgent_streets' -Type 'barChart' -Title 'Class C focus  |  Top 8 streets in this selection' -X 620 -Y 316 -Width 632 -Height 270 -QueryState @{
        Category=@{projections=@((New-Projection 'dimension_building' 'street_name' 'Street'))}
        Y=@{projections=@((New-Projection 'fact_violation' 'top_street_urgent' 'Class C open records' -Measure))}
    }) -Accent '#D83B48'),
    (Set-DecisionStyle (New-ReportVisual -Name 'table_detail_property_queue' -Type 'tableEx' -Title 'Property review queue  |  Highest class C counts first' -X 28 -Y 602 -Width 1224 -Height 186 -QueryState @{
        Values=@{projections=@(
            (New-Projection 'dimension_building' 'house_number' 'Number'),
            (New-Projection 'dimension_building' 'street_name' 'Street'),
            (New-Projection 'fact_violation' 'urgent_violations' 'Class C' -Measure),
            (New-Projection 'fact_violation' 'hazardous_violations' 'Class B' -Measure),
            (New-Projection 'fact_violation' 'open_violations' 'Open records' -Measure),
            (New-Projection 'fact_violation' 'oldest_open_inspection' 'Oldest inspection' -Measure)
        )}
    }))
)
$detailSeverity=$detailVisuals | Where-Object name -eq 'chart_detail_severity'
Set-SeverityColors $detailSeverity
($detailVisuals | Where-Object name -eq 'chart_detail_urgent_streets').visual.query.sortDefinition=@{
    sort=@(@{field=@{Measure=@{Expression=@{SourceRef=@{Entity='fact_violation'}};Property='top_street_urgent'}};direction='Descending'})
}
($detailVisuals | Where-Object name -eq 'table_detail_property_queue').visual.query.sortDefinition=$overviewVisuals[-1].visual.query.sortDefinition
$historyVisuals = @(
    (New-TextPanel 'heading_observed_decisions' 'Observed progress  |  Is the recorded backlog changing?' 28 16 1224 54 -Size 22 -Color '#FFFFFF' -Background '#14263D'),
    (New-TextPanel 'instruction_observed_dates' 'Each column is a real saved daily observation. No missing dates or repair completions are invented.' 28 74 1224 30 -Size 11),
    (Set-DecisionStyle (New-ReportVisual -Name 'card_progress_latest_open' -Type 'card' -Title 'Open records  |  Latest saved date' -X 28 -Y 120 -Width 294 -Height 112 -QueryState @{
        Values=@{projections=@((New-Projection 'fact_backlog_day' 'latest_observed_backlog' 'Latest open records' -Measure))}
    })),
    (Set-DecisionStyle (New-ReportVisual -Name 'card_progress_latest_urgent' -Type 'card' -Title 'Class C  |  Latest saved date' -X 338 -Y 120 -Width 294 -Height 112 -QueryState @{
        Values=@{projections=@((New-Projection 'fact_backlog_day' 'latest_observed_urgent' 'Latest class C' -Measure))}
    }) -Accent '#D83B48' -Background '#FFF1F2'),
    (Set-DecisionStyle (New-ReportVisual -Name 'card_progress_change' -Type 'card' -Title 'Change from previous saved date' -X 648 -Y 120 -Width 294 -Height 112 -QueryState @{
        Values=@{projections=@((New-Projection 'fact_backlog_day' 'observed_change_label' 'Recorded change' -Measure))}
    }) -ValueSize 23 -Accent '#334155'),
    (Set-DecisionStyle (New-ReportVisual -Name 'card_progress_observations' -Type 'card' -Title 'Saved observation dates' -X 958 -Y 120 -Width 294 -Height 112 -QueryState @{
        Values=@{projections=@((New-Projection 'fact_backlog_day' 'observation_days' 'Observation dates' -Measure))}
    }) -Accent '#334155'),
    (Set-DecisionStyle (New-ReportVisual -Name 'card_progress_reading' -Type 'card' -Title 'How to read this result' -X 28 -Y 248 -Width 1224 -Height 84 -QueryState @{
        Values=@{projections=@((New-Projection 'fact_backlog_day' 'progress_reading' 'Interpretation' -Measure))}
    }) -ValueSize 15 -Background '#EAF1FF' -Accent '#14263D'),
    (Set-DecisionStyle (New-ReportVisual -Name 'chart_observed_backlog' -Type 'columnChart' -Title 'Recorded open backlog at each saved date' -X 28 -Y 350 -Width 584 -Height 360 -QueryState @{
        Category=@{projections=@((New-Projection 'fact_backlog_day' 'observation_date' 'Saved observation date'))}
        Y=@{projections=@((New-Projection 'fact_backlog_day' 'observed_backlog' 'Recorded open backlog' -Measure))}
    })),
    (Set-DecisionStyle (New-ReportVisual -Name 'chart_progress_severity' -Type 'barChart' -Title 'Latest snapshot  |  Severity mix' -X 628 -Y 350 -Width 624 -Height 360 -QueryState @{
        Category=@{projections=@((New-Projection 'dimension_violation_class' 'class_description' 'Severity'))}
        Y=@{projections=@((New-Projection 'fact_backlog_day' 'latest_severity_backlog' 'Latest open records' -Measure))}
    })),
    (New-TextPanel 'note_progress_limits' 'Recorded closures are not proof of physical repairs. Compare observed dates, then confirm the reasons for any change.' 28 730 1224 42 -Size 11)
)
Set-SeverityColors ($historyVisuals | Where-Object name -eq 'chart_progress_severity')
($historyVisuals | Where-Object name -eq 'chart_progress_severity').visual.objects.categoryAxis[0].properties.maxSize=@{expr=@{Literal=@{Value='65D'}}}
($historyVisuals | Where-Object name -eq 'chart_observed_backlog').visual.query.sortDefinition=@{
    sort=@(@{field=@{Column=@{Expression=@{SourceRef=@{Entity='fact_backlog_day'}};Property='observation_date'}};direction='Ascending'})
}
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
        @{name='page_building_detail';title='Building detail';visuals=$detailVisuals;height=800;decisionPage=$true},
        @{name='page_observed_history';title='Observed progress';visuals=$historyVisuals;height=800;decisionPage=$true},
        @{name='page_findings_register';title='Findings register';visuals=$findingVisuals}
    )},
    @{name='report_housing_operations';description='Shows committed load results and clearly separated alert demonstration values.';pages=@(
        @{name='page_load_health';title='Load health';visuals=$operationsVisuals},
        @{name='page_pipeline_checks';title='Independent checks';visuals=$healthVisuals},
        @{name='page_capacity_costs';title='Capacity spending: private';visuals=$costVisuals},
        @{name='page_alert_demonstration';title='Alert demonstration: test only';visuals=$demoVisuals}
    )}
)

foreach ($report in $reports | Where-Object {$ReportName -eq 'all' -or $_.name -eq $ReportName}) {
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
        $pageDefinition=@{
            '$schema'='https://developer.microsoft.com/json-schemas/fabric/item/report/definition/page/2.0.0/schema.json'
            name=$page.name;displayName=$page.title;displayOption='FitToPage';height=$(if ($page.height) {$page.height} else {720});width=1280
        }
        if ($page.decisionPage) {
            $pageDefinition.objects=@{background=@(@{properties=@{
                color=@{solid=@{color=@{expr=@{Literal=@{Value="'#F3F6FB'"}}}}}
                transparency=@{expr=@{Literal=@{Value='0D'}}}
            }})}
        }
        Add-ReportPart $parts ("definition/pages/" + $page.name + '/page.json') $pageDefinition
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
