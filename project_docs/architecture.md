# Architecture

Status: the core solution is validated through production for manual operation. [Test results](test_results.md) distinguish verified behavior from deferred operational features.

## Environments

`housing_maintenance_dev`, `housing_maintenance_test`, and `housing_maintenance_prod` provide separate workspaces. Each contains the same item names but separate data and connections.

The workspaces use the approved existing capacity. Workspace separation does not imply separate compute capacity.

## Medallion layers

| Item | Purpose |
| --- | --- |
| `lakehouse_housing_bronze` | Preserves selected original API responses, grouped by source and run |
| `lakehouse_housing_silver` | Stores checked Delta records, accepted source batches, manifests, and rejected records |
| `warehouse_housing_gold` | Stores current business records, observed daily balances, and committed load checkpoints |
| `notebook_housing_clean` | Downloads source pages and prepares records with PySpark |
| `notebook_housing_validate` | Reconciles accepted batches, stages them, and calls the SQL publication procedure |
| `pipeline_housing_daily` | Runs preparation before publication with the same run identifier |
| `notebook_housing_monitor` | Records daily-pipeline health; separate modes validate private billing responses and labelled budget-test conditions |
| `pipeline_housing_monitor` | Checks publication freshness and unresolved quality records independently; optional billing requires its own authorized connection |
| `pipeline_housing_budget_test` | Tests exact actual/forecast budget boundaries without sending messages or changing budgets |
| `report_housing_overview` | Shows recorded open violations, class-C counts and buildings for maintenance review |
| `report_housing_operations` | Shows observed history, publication and quality status, labelled tests and private capacity billing |

```text
scheduled pipeline
  -> bounded API extraction
  -> Bronze response files and completeness checks
  -> PySpark preparation and Silver checks
  -> staged Warehouse records
  -> SQL transaction, reconciliation and checkpoint
  -> report publication
```

The native description field explains the purpose of each created item and pipeline activity. Notebook Markdown cells explain the major steps.

## Incremental behavior

The Warehouse checkpoint is the authoritative last completed source position. Extraction includes that boundary again, sorts by source update time and business identifier, and uses an upper source time.

An accepted source batch and an extraction manifest remain available even when Silver completes before Gold. A retry can therefore repeat the batch without skipping records that Silver already contains.

The SQL transaction checks business totals and relationships before committing current data, a daily observation, and the checkpoint. Report refresh remains a separate outcome after the transaction.

Source deletion is not established by absence from an incremental result. Source replacements can produce large batches. The process records these limitations rather than inventing closures.

## Source extraction

A small HTTP section handles page requests, bounded retries, original response preservation, and source revision checks. Normal requests advance by the ordered business identifier within a fixed update-time window rather than skipping increasingly large page offsets. PySpark performs record preparation, duplicate detection, joins, and Delta updates.

The pipeline orchestrates the notebooks. This keeps the source API logic visible without adding a separate ingestion application.

The approved reference rule handles exact building IDs absent from the master source. One consistent official violation address can supply the address, with explicit provenance and unknown master details. The issue log records the original gap and its verification.

### Preparation steps

The preparation notebook keeps the two sources separate:

1. Read the environment settings.
2. Define building checks and violation checks beside their field transformations.
3. Retain the bounded source downloads.
4. Check and save the building batch.
5. Check and save the violation batch.
6. Resolve only the approved, verified address-reference gaps.
7. Save the batch manifest for publication.

The building and violation functions list their business fingerprint fields explicitly. Download metadata does not change those fingerprints. Duplicate handling and review-record formatting remain shared, while the actual business checks stay visible in their corresponding preparation functions.

## Publication and releases

Fabric deployment pipelines promote approved definitions between environments. The portfolio repository has no production deployment credential or automatic Fabric deployment connection.

Native pipeline health-agent and alert configuration remain subject to actual tenant support and explicit verification.

## Independent monitoring and privacy

The agreed recurring times are 02:00 UTC for the daily load and 03:00 UTC for independent monitoring. The approved production operating mode is release-only: both schedules remain off. Manual production loading and monitoring pass.

Health-only mode needs no additional connection. It records the daily job state, checks the last committed load against the 02:00 UTC publication window and counts unresolved quality records. The pipeline exposes `HOUSING_HEALTH_CHECK_FAILED` when the check needs attention. Native scheduled-run failure notifications remain a separate configuration and verification step.

Optional billing mode adds two native Web activities through a separate `WebForPipeline` connection. The notebook receives response data, not connector tokens. Secure pipeline input/output settings protect the billing payloads, and public portfolio previews exclude financial data. Without that connection, the publisher explicitly selects health-only mode; it does not invent or refresh costs.

Pipeline health comes from the project's own execution and committed publication records. It does not depend on enabling the tenant data-collection setting used by the deferred native agent.

## Decision-focused business pages

The business report separates the short management view from the detailed findings register:

- **Building detail** combines selection-aware open/class-C counts, urgent-building counts, severity colors, eight priority streets and a short property review queue. The oldest inspection date is a source-record date, not a repair deadline.
- **Observed progress** uses one column per saved observation, latest severity and an explicit comparison state. A single saved date displays **No comparison yet**, not a fabricated zero change or trend.
- **Findings register** retains the full official descriptions, identifiers, classes, statuses and inspection dates. These are supporting records rather than the primary decision-page layout.

Class C remains red, class B amber, class A blue and unranked source I gray. Counts and text labels remain visible so color is not the only signal. Original street spellings remain separate; visually similar names are not silently merged.

Additive DAX measures use the existing Gold tables. No calculated Direct Lake column, copied history or new extraction logic is needed for these pages. A reporting-only native release moves the business report and its model without changing notebooks, pipelines, data or schedules.

## References

- [Fabric medallion architecture](https://learn.microsoft.com/en-us/fabric/onelake/onelake-medallion-lakehouse-architecture).
- [Spark Warehouse connector](https://learn.microsoft.com/en-us/fabric/data-engineering/spark-data-warehouse-connector).
- [Fabric pipeline definitions](https://learn.microsoft.com/en-us/rest/api/fabric/articles/item-management/definitions/datapipeline-definition).
- [Power BI dashboard design guidance](https://learn.microsoft.com/en-us/power-bi/create-reports/service-dashboards-design-tips).
