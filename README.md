# NYC housing maintenance analytics

This project uses official NYC housing records to help identify buildings that need maintenance attention. It covers Staten Island and uses Microsoft Fabric, PySpark, SQL and Power BI.

## What it shows

- How many violations are recorded open, and how serious they are.
- Which buildings and streets have the most immediately hazardous records.
- How the recorded backlog changes between saved observation dates.
- When the data was last updated and whether its quality checks passed.

## How it works

```text
Official NYC data
    -> Bronze: keep the original downloads
    -> Silver: organize and check the records
    -> Gold: update the reporting tables
    -> Power BI: show priorities and observed changes
```

The first run downloads the complete data for the covered area. Later runs process new and changed records. Failed checks stop publication, and rejected records stay available for review.

Development, Test and Production have separate workspaces. Each has two Lakehouses, one Warehouse and pipelines for loading data and checking the latest run.

## Dashboard

The business report has four pages: maintenance overview, building detail, observed progress and the full findings register. A separate operations report shows load and quality status.

![Production maintenance overview, captured 18 December 2026](project_docs/images/housing_overview.png)

[Building detail preview](project_docs/images/housing_building_detail.png) | [Observed progress preview](project_docs/images/housing_observed_progress.png)

History grows with successful daily observations. One saved date is a starting point, not a trend. A recorded closure does not confirm that a physical repair took place.

## Current status

The core flow is tested end to end in all three environments. Runs are manual and schedules are off. Automatic alert delivery, billing updates and the agent are not enabled.

## More information

- [Project structure](project_docs/architecture.md)
- [Data fields](project_docs/data_dictionary.md)
- [Data quality and governance](project_docs/engineering_principles.md)
- [Test results](project_docs/test_results.md)
- [Running the project and handling failures](project_docs/operations_runbook.md)
- [Issues and decisions](project_docs/issue_log.md)

## Data sources

[HPD buildings](https://data.cityofnewyork.us/d/kj4p-ruqc) and [housing maintenance violations](https://data.cityofnewyork.us/d/wvxf-dwi5). See the [source notes](project_docs/source_register.md) for scope and limitations.

This repository contains code, documentation and report previews, not raw datasets or credentials. No NYC affiliation or endorsement is implied.
