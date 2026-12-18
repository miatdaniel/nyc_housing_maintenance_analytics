# NYC housing maintenance analytics

Real NYC housing records support a simple question: which buildings have serious recorded maintenance problems that need attention?

## Status

The core solution is validated in development, testing and production for manual operation. Completed checks and limitations appear in [test results](project_docs/test_results.md) and the [issue log](project_docs/issue_log.md). The repository does not claim that an untested component is ready.

Native dev-to-test-to-production promotion, independent production data loading, Warehouse integrity, reporting and health checks pass. All eight current report pages render, including the redesigned decision pages and separate findings register; a real scheduled testing run also passes. Production schedules remain off under the approved release-only mode. Native alert delivery, optional automatic billing and the tenant-gated agent are not enabled.

The preparation notebook uses separate building and violation checks and numbered per-source steps. Exact-record comparisons, repeated Development/Test runs and the approved production run pass without changing its published data contracts.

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

This verified production export from 18 December 2026 shows actual observed source counts. The three cards reconcile with SQL: 71,584 open violations, 8,959 open class-C violations and 6,562 affected buildings. Recorded status changes do not prove physical repairs. Private billing and contact information are excluded.

## Reading the decision pages

- **Building detail:** filter by street, building number or postal code. Compare severity, find streets with the most immediately hazardous records, and review the short property queue. Full legal descriptions remain available separately in **Findings register**.
- **Observed progress:** read the latest saved backlog and its severity mix. Compare only actual saved observation dates. Production currently has one date, so **No comparison yet** is the correct result, not a missing or invented trend.

The eight-street chart ranks recorded class-C counts, not a proprietary risk score. Zero class-C records display as zero on the property cards. Neither an inspection date nor a source-record closure establishes a repair deadline or confirmed physical repair.

### Building detail

![Verified production building priorities with severity cards, urgent streets and a short property queue](project_docs/images/housing_building_detail.png)

### Observed progress

![Verified production baseline with dated columns, current severity and an explicit no-comparison state](project_docs/images/housing_observed_progress.png)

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
