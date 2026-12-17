# Architecture

Status: implementation in progress. [Test results](test_results.md) distinguish verified behavior from pending work.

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

An accepted source batch remains available even when Silver completes before Gold. A retry can therefore repeat the batch without skipping records that Silver already contains.

The SQL transaction checks business totals and relationships before committing current data, a daily observation, and the checkpoint. Report refresh remains a separate outcome after the transaction.

Source deletion is not established by absence from an incremental result. Source replacements can produce large batches. The process records these limitations rather than inventing closures.

## Source extraction

A small HTTP section handles page requests, bounded retries, original response preservation, and source revision checks. PySpark performs record preparation, duplicate detection, joins, and Delta updates.

The pipeline orchestrates the notebooks. This keeps the source API logic visible without adding a separate ingestion application.

## Publication and releases

Fabric deployment pipelines promote approved definitions between environments. The portfolio repository has no production deployment credential or automatic Fabric deployment connection.

Native pipeline health-agent and alert configuration remain subject to actual tenant support and explicit verification.

## References

- [Fabric medallion architecture](https://learn.microsoft.com/en-us/fabric/onelake/onelake-medallion-lakehouse-architecture).
- [Spark Warehouse connector](https://learn.microsoft.com/en-us/fabric/data-engineering/spark-data-warehouse-connector).
- [Fabric pipeline definitions](https://learn.microsoft.com/en-us/rest/api/fabric/articles/item-management/definitions/datapipeline-definition).
