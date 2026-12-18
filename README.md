# NYC housing maintenance analytics

Real NYC housing records support a simple question: which buildings have serious recorded maintenance problems that need attention?

## Status

Implementation is in progress. Completed checks and limitations appear in [test results](project_docs/test_results.md) and the [issue log](project_docs/issue_log.md). The repository does not claim that an untested component is ready.

Development and testing loads, Warehouse checks, report reconciliation, all seven rendered report pages, report-only recovery and independent health checks pass. The complete dev-to-test release and a real scheduler-triggered test run also pass. Production release/schedules, native alert delivery, automatic billing authorization, and the deferred native agent remain pending.

## Data flow

```text
planned daily schedule: 02:00 UTC
    |
official NYC building and violation APIs
    |
bronze: original responses and extraction checks
    |
silver: PySpark preparation, quality checks, rejected records
    |
gold: SQL reporting tables and reconciliation
    |
Power BI: maintenance priorities and observed backlog
```

The initial business scope is Staten Island. The first load establishes a complete baseline for that scope; later runs process new and changed records.

## Design

- Separate development, testing, and production workspaces.
- Separate Bronze and Silver Lakehouses and a Gold Warehouse.
- Clear notebook Markdown notes and short native item descriptions.
- Original rejected records and readable rejection reasons.
- Repeatable loads, recorded checkpoints, and verified recovery.
- Governance, source attribution, and no credentials or private deployment settings in this repository.

Fabric runs the project. This public repository contains reviewed source and documentation, not the underlying datasets and not an automatic production deployment connection.

Recorded violations support investigation; they do not prove a physical repair. Weekly business history starts with project observations rather than invented historical states.

## Verified overview

![Recorded maintenance priorities from the verified development report](project_docs/images/housing_overview.png)

This 18 December 2026 report export shows actual observed source counts. The three cards reconcile with SQL: 71,584 open violations, 8,959 open class-C violations and 6,562 affected buildings. It is not a production deployment or a forecast of completed repairs; private billing and contact information are excluded.

## Sources

- [HPD buildings](https://data.cityofnewyork.us/d/kj4p-ruqc).
- [HPD housing maintenance violations](https://data.cityofnewyork.us/d/wvxf-dwi5).
- [Source register](project_docs/source_register.md).

## Project guide

- [Architecture and item descriptions](project_docs/architecture.md).
- [Data definitions](project_docs/data_dictionary.md).
- [Engineering and governance](project_docs/engineering_principles.md).
- [Test results](project_docs/test_results.md).
- [Operations and recovery](project_docs/operations_runbook.md).
- [Issues and decisions](project_docs/issue_log.md).

No affiliation with or endorsement by NYC is implied. Source terms and limitations apply.
