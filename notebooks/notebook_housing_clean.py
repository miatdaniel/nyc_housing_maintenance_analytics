# %% [markdown]
# # Prepare housing records
# This notebook downloads new and changed source records, preserves each response,
# and uses PySpark to prepare checked Silver data. Rejected records remain available
# for review. The Warehouse checkpoint does not move until Gold publication succeeds.

# %% parameters
settings_json = ""
run_id = ""
run_mode = "load"
replay_run_id = ""

# %% [markdown]
# ## 1. Read the run settings
# Settings identify this environment, not another workspace. Source dates remain
# dates; logs and source update timestamps use UTC.

# %%
import json
import time
import uuid
from datetime import datetime, timezone

import notebookutils
import requests
from delta.tables import DeltaTable
from pyspark.sql import functions as F
from pyspark.sql import types as T
from requests.adapters import HTTPAdapter
from urllib3.util.retry import Retry

import com.microsoft.spark.fabric

spark.conf.set("spark.sql.session.timeZone", "UTC")
settings = json.loads(settings_json)
required_settings = {"workspace_id", "bronze_id", "silver_id", "borough_id"}
if not required_settings.issubset(settings):
    raise ValueError("The environment settings are incomplete.")
if int(settings["borough_id"]) not in range(1, 6):
    raise ValueError("The borough must use an official NYC borough identifier.")
if run_mode not in {"load", "test", "replay"}:
    raise ValueError("The run mode must be load, test, or replay.")
if run_mode == "replay":
    replay_run_id = str(uuid.UUID(replay_run_id))
run_id = str(uuid.UUID(run_id)) if run_id else str(uuid.uuid4())
started_at = datetime.now(timezone.utc)
observation_date = started_at.date().isoformat()
bronze = (
    f"abfss://{settings['workspace_id']}@onelake.dfs.fabric.microsoft.com/"
    f"{settings['bronze_id']}/Files"
)
silver_files = (
    f"abfss://{settings['workspace_id']}@onelake.dfs.fabric.microsoft.com/"
    f"{settings['silver_id']}/Files"
)
source_specs = {
    "buildings": {
        "dataset_id": "kj4p-ruqc",
        "key": "buildingid",
        "table": "silver_building",
        "columns": [
            "buildingid", "boroid", "boro", "housenumber", "streetname", "zip",
            "dobbuildingclass", "legalclassa", "recordstatus",
        ],
    },
    "violations": {
        "dataset_id": "wvxf-dwi5",
        "key": "violationid",
        "table": "silver_violation",
        "columns": [
            "violationid", "buildingid", "boroid", "class", "inspectiondate",
            "currentstatusdate", "originalcorrectbydate", "ordernumber",
            "novdescription", "violationstatus",
        ],
    },
}

# %% [markdown]
# ## 2. Define the building and violation checks
# Required identifiers, recognized status codes, and valid supplied dates protect
# reporting. Optional missing dates remain unknown. Class I remains unranked rather
# than receiving an invented hazard level.

# %%
def source_schema(source_name):
    fields = ["source_updated_at"] + source_specs[source_name]["columns"]
    return T.StructType([T.StructField(name, T.StringType(), True) for name in fields])


def split_quality_results(checked, source_name, key, columns):
    """Keep accepted rows and describe every rejected row, including duplicates."""
    duplicate_keys = checked.groupBy(key).count().where(F.col("count") > 1).select(key)
    checked = checked.join(duplicate_keys.withColumn("_duplicate", F.lit(True)), key, "left")
    checked = checked.withColumn(
        "failure_reason",
        F.when(F.col("_duplicate"), F.concat_ws(" ", "failure_reason", F.lit("The source identifier appears more than once.")))
        .otherwise(F.col("failure_reason")),
    )
    accepted = checked.where(F.col("failure_reason") == "")
    rejected = checked.where(F.col("failure_reason") != "").select(
        F.lit(run_id).alias("run_id"),
        F.lit(source_name).alias("source_name"),
        F.col(key).cast("string").alias("source_key"),
        F.col("_raw_record").alias("raw_record"),
        "failure_reason",
        F.current_timestamp().alias("rejected_at"),
        F.lit("awaiting_review").alias("review_status"),
        F.lit(None).cast("string").alias("resolution_note"),
        F.lit(None).cast("string").alias("resolution_run_id"),
    )
    return accepted.select(*columns), rejected


# %% [markdown]
# ### Check building records
# The selected fields and each rejection rule appear together. The change
# fingerprint includes the listed business fields, but not download metadata.
# A verified violation address uses the same checks with explicit provenance.

# %%
def prepare_buildings(raw, building_record_source="building dataset"):
    raw = raw.withColumn("_raw_record", F.to_json(F.struct(*raw.columns)))
    buildings = raw.select(
        F.expr("try_cast(buildingid as bigint)").alias("building_id"),
        F.expr("try_cast(source_updated_at as timestamp)").alias("source_updated_at"),
        F.upper(F.trim("boro")).alias("borough"),
        F.trim("housenumber").alias("house_number"),
        F.trim("streetname").alias("street_name"),
        F.trim("zip").alias("postal_code"),
        F.trim("dobbuildingclass").alias("building_type"),
        F.expr("try_cast(legalclassa as bigint)").alias("residential_units"),
        F.lower(F.trim("recordstatus")).alias("source_record_status"),
        F.lit(building_record_source).alias("building_record_source"),
        F.col("legalclassa").alias("_units_text"),
        F.expr("try_cast(boroid as int)").alias("_borough_id"),
        F.col("_raw_record"),
    )
    buildings = buildings.withColumn("failure_reason", F.concat_ws(" ",
        F.when(F.col("borough").isNull(), "The borough name is missing."),
        F.when(F.col("_units_text").isNotNull() & F.col("residential_units").isNull(),
               "The supplied residential unit count is not a whole number."),
        F.when(F.col("building_id").isNull() | (F.col("building_id") <= 0),
               "The building identifier is missing or invalid."),
        F.when(F.col("source_updated_at").isNull(), "The source update timestamp is missing or invalid."),
        F.when(F.col("_borough_id").isNull() | (F.col("_borough_id") != int(settings["borough_id"])),
               "The record is outside the agreed borough."),
    ))
    buildings = buildings.withColumn("row_hash", F.sha2(F.to_json(F.struct(
        "borough", "building_id", "building_record_source", "building_type",
        "house_number", "postal_code", "residential_units", "source_record_status", "street_name",
    )), 256))
    return split_quality_results(buildings, "buildings", "building_id", [
        "building_id", "borough", "house_number", "street_name", "postal_code",
        "building_type", "residential_units", "source_record_status",
        "building_record_source", "source_updated_at", "row_hash",
    ])


# %% [markdown]
# ### Check violation records
# Source Open and Close values become open and closed. Supplied invalid dates,
# unknown classes and invalid identifiers remain visible as rejection reasons.

# %%
def prepare_violations(raw):
    raw = raw.withColumn("_raw_record", F.to_json(F.struct(*raw.columns)))
    violations = raw.select(
        F.expr("try_cast(buildingid as bigint)").alias("building_id"),
        F.expr("try_cast(source_updated_at as timestamp)").alias("source_updated_at"),
        F.expr("try_cast(violationid as bigint)").alias("violation_id"),
        F.upper(F.trim("class")).alias("source_class"),
        F.when(F.lower(F.trim("violationstatus")) == "open", F.lit("open"))
        .when(F.lower(F.trim("violationstatus")) == "close", F.lit("closed"))
        .alias("record_status"),
        F.expr("try_cast(substring(inspectiondate, 1, 10) as date)").alias("inspection_date"),
        F.expr("try_cast(substring(currentstatusdate, 1, 10) as date)").alias("status_date"),
        F.expr("try_cast(substring(originalcorrectbydate, 1, 10) as date)").alias("original_deadline"),
        F.col("inspectiondate").alias("_inspection_text"),
        F.col("currentstatusdate").alias("_status_date_text"),
        F.col("originalcorrectbydate").alias("_deadline_text"),
        F.trim("ordernumber").alias("order_code"),
        F.col("novdescription").alias("violation_description"),
        F.expr("try_cast(boroid as int)").alias("_borough_id"),
        F.col("_raw_record"),
    )
    violations = violations.withColumn("failure_reason", F.concat_ws(" ",
        F.when(F.col("violation_id").isNull() | (F.col("violation_id") <= 0),
               "The violation identifier is missing or invalid."),
        F.when(F.col("source_class").isNull() | ~F.col("source_class").isin("A", "B", "C", "I"),
               "The source class is not recognized."),
        F.when(F.col("record_status").isNull(), "The source open or closed status is not recognized."),
        F.when(F.col("_inspection_text").isNotNull() & F.col("inspection_date").isNull(),
               "The supplied inspection date is invalid."),
        F.when(F.col("_status_date_text").isNotNull() & F.col("status_date").isNull(),
               "The supplied status date is invalid."),
        F.when(F.col("_deadline_text").isNotNull() & F.col("original_deadline").isNull(),
               "The supplied deadline date is invalid."),
        F.when(F.length(F.encode("violation_description", "UTF-8")) > 8000,
               "The description exceeds the reporting column size."),
        F.when(F.col("building_id").isNull() | (F.col("building_id") <= 0),
               "The building identifier is missing or invalid."),
        F.when(F.col("source_updated_at").isNull(), "The source update timestamp is missing or invalid."),
        F.when(F.col("_borough_id").isNull() | (F.col("_borough_id") != int(settings["borough_id"])),
               "The record is outside the agreed borough."),
    ))
    violations = violations.withColumn("row_hash", F.sha2(F.to_json(F.struct(
        "building_id", "inspection_date", "order_code", "original_deadline",
        "record_status", "source_class", "status_date", "violation_description", "violation_id",
    )), 256))
    return split_quality_results(violations, "violations", "violation_id", [
        "violation_id", "building_id", "source_class", "record_status", "inspection_date",
        "status_date", "original_deadline", "order_code", "violation_description",
        "source_updated_at", "row_hash",
    ])


# %% [markdown]
# ### Update the current Silver table
# New identifiers are inserted. Changed records update only when their source
# timestamp is not older. An official building master takes priority over an
# address obtained from the violation source.

# %%
def merge_silver(frame, table_name, key):
    if not spark.catalog.tableExists(table_name):
        frame.write.format("delta").mode("errorifexists").saveAsTable(table_name)
    else:
        condition = (
            "source.source_updated_at >= target.source_updated_at AND "
            "(source.row_hash <> target.row_hash OR source.source_updated_at <> target.source_updated_at)"
        )
        if table_name == "silver_building":
            condition = (
                "(source.building_record_source = 'building dataset' AND "
                "target.building_record_source = 'violation dataset') OR "
                "(source.building_record_source = target.building_record_source AND (" + condition + "))"
            )
        (
            DeltaTable.forName(spark, table_name).alias("target")
            .merge(frame.alias("source"), f"target.{key} = source.{key}")
            .whenMatchedUpdateAll(condition=condition)
            .whenNotMatchedInsertAll()
            .execute()
        )

# %% [markdown]
# ## Test the important rules when requested
# These small fixtures exercise invalid identifiers, missing optional dates,
# unexpected status codes, and duplicate identifiers. They never enter business tables.

# %%
if run_mode == "test":
    valid = {
        "source_updated_at": "2026-01-01T00:00:00.000Z",
        "violationid": "101", "buildingid": "10", "boroid": str(settings["borough_id"]),
        "class": "C", "inspectiondate": "2025-12-01T00:00:00.000",
        "currentstatusdate": None, "originalcorrectbydate": None,
        "ordernumber": "TEST", "novdescription": "Test fixture only.", "violationstatus": "Open",
    }
    tests = []
    for label, rows, expected_good, expected_bad in [
        ("valid_with_optional_dates_missing", [valid], 1, 0),
        ("invalid_building_identifier", [{**valid, "buildingid": "not_a_number"}], 0, 1),
        ("unrecognized_status", [{**valid, "violationstatus": "unknown"}], 0, 1),
        ("invalid_supplied_date", [{**valid, "inspectiondate": "not_a_date"}], 0, 1),
        ("duplicate_identifier", [valid, valid], 0, 2),
    ]:
        good, bad = prepare_violations(spark.createDataFrame(rows, source_schema("violations")))
        observed_good, observed_bad = good.count(), bad.count()
        assert (observed_good, observed_bad) == (expected_good, expected_bad), label
        tests.append({"test": label, "accepted": observed_good, "rejected": observed_bad, "status": "passed"})
    evidence = {"run_id": run_id, "tests": tests, "fixture_only": True}
    notebookutils.fs.mkdirs("Files/test_results")
    notebookutils.fs.put("Files/test_results/data_rules.json", json.dumps(evidence, indent=2), True)
    print(json.dumps(evidence, indent=2))
    notebookutils.notebook.exit(json.dumps(evidence))

# %% [markdown]
# ## 3. Download and preserve the source pages
# A small HTTP section handles the API's pages and preserves each original response.
# All record preparation uses PySpark. A fixed upper timestamp, explicit page order,
# source count, and source revision checks protect against incomplete downloads.

# %%
retry_policy = Retry(
    total=3, backoff_factor=2, status_forcelist=[429, 500, 502, 503, 504],
    allowed_methods=["GET"], respect_retry_after_header=True,
)
http = requests.Session()
http.mount("https://", HTTPAdapter(max_retries=retry_policy))
http.headers["User-Agent"] = "nyc_housing_maintenance_analytics/1.0"


def read_source(dataset_id, parameters):
    response = http.get(
        f"https://data.cityofnewyork.us/resource/{dataset_id}.json",
        params=parameters, timeout=(15, 120),
    )
    response.raise_for_status()
    payload = response.json()
    if not isinstance(payload, list) or not all(isinstance(row, dict) for row in payload):
        raise ValueError("The source response is not a list of records.")
    return response, payload


def source_metadata(dataset_id):
    response = http.get(f"https://data.cityofnewyork.us/api/views/{dataset_id}.json", timeout=(15, 120))
    response.raise_for_status()
    metadata = response.json()
    return metadata["rowsUpdatedAt"], {column["fieldName"] for column in metadata["columns"]}


checkpoints = {
    row["source_name"]: row["source_updated_at"].replace(tzinfo=timezone.utc).isoformat(timespec="milliseconds").replace("+00:00", "Z")
    for row in spark.read.synapsesql("warehouse_housing_gold.dbo.load_checkpoint").collect()
}
if run_mode == "replay" and checkpoints:
    raise ValueError("Raw baseline replay requires an empty Warehouse checkpoint. Use the retained accepted batch for a later Gold retry.")
manifest = {
    "run_id": run_id, "started_at": started_at.isoformat(),
    "observation_date": observation_date, "borough_id": int(settings["borough_id"]), "sources": {},
}
run_folder = f"{silver_files}/runs/{run_id}"
notebookutils.fs.mkdirs(run_folder)
for source_name, spec in source_specs.items():
    dataset_id = spec["dataset_id"]
    revision_before, fields = source_metadata(dataset_id)
    missing = set(spec["columns"]) - fields
    if missing:
        raise ValueError(f"{source_name}: required source columns are unavailable: {sorted(missing)}")
    scope_filter = f"boroid={int(settings['borough_id'])}"
    if run_mode == "replay":
        raw_folder = f"{bronze}/raw_{source_name}/{replay_run_id}"
        retained = spark.read.schema(source_schema(source_name)).option("multiLine", True).json(raw_folder + "/page_*.json")
        retained_summary = retained.agg(F.count("*").alias("records"), F.max("source_updated_at").alias("upper")).first()
        upper = retained_summary["upper"]
    else:
        _, latest = read_source(dataset_id, {"$select": "max(:updated_at) as latest_update", "$where": scope_filter})
        upper = latest[0].get("latest_update")
    if not upper:
        raise ValueError(f"{source_name}: no source update timestamp exists in the selected scope.")
    lower = checkpoints.get(source_name, "1970-01-01T00:00:00.000Z")
    if datetime.fromisoformat(upper.replace("Z", "+00:00")) < datetime.fromisoformat(lower.replace("Z", "+00:00")):
        raise ValueError(f"{source_name}: source time moves behind the saved checkpoint; review the source publication.")
    window = f"{scope_filter} AND :updated_at >= '{lower}' AND :updated_at <= '{upper}'"
    _, total = read_source(dataset_id, {"$select": "count(*) as record_count", "$where": window})
    expected_count = int(total[0]["record_count"])
    if run_mode != "replay":
        raw_folder = f"{bronze}/raw_{source_name}/{run_id}"
        notebookutils.fs.mkdirs(raw_folder)
    selected = ":updated_at as source_updated_at," + ",".join(spec["columns"])
    if run_mode == "replay":
        received = int(retained_summary["records"])
    else:
        received = 0
        page_size = 5000
        last_key = 0
        for offset in range(0, expected_count, page_size):
            response, records = read_source(dataset_id, {
                "$select": selected, "$where": window + f" AND {spec['key']} > {last_key}",
                "$order": spec["key"], "$limit": page_size,
            })
            if not records:
                raise ValueError(f"{source_name}: the source ends before the expected record count.")
            notebookutils.fs.put(f"{raw_folder}/page_{offset:09d}.json", response.text, False)
            received += len(records)
            next_key = int(records[-1][spec["key"]])
            if next_key <= last_key:
                raise ValueError(f"{source_name}: the source page does not advance its record identifier.")
            last_key = next_key
            time.sleep(0.25)
    revision_after, _ = source_metadata(dataset_id)
    if received != expected_count or revision_before != revision_after:
        raise ValueError(f"{source_name}: count or source revision changes during extraction; no checkpoint advances.")
    manifest["sources"][source_name] = {
        "lower": lower, "upper": upper, "expected_count": expected_count,
        "received_count": received, "source_revision": revision_after, "raw_folder": raw_folder,
        "replay_from_run": replay_run_id if run_mode == "replay" else None,
    }
    print(f"{source_name}: {received} source records preserved; revision and count checks pass.")
notebookutils.fs.put(f"{run_folder}/extraction.json", json.dumps(manifest, indent=2), False)

# %% [markdown]
# ## 4. Prepare and save the building batch
# Read the retained building responses, run the building checks and keep any
# rejected originals for review. A failed check stops here. A successful batch
# is retained before updating the current Silver table.

# %%
building_info = manifest["sources"]["buildings"]
if building_info["received_count"]:
    raw_buildings = spark.read.schema(source_schema("buildings")).option("multiLine", True).json(
        building_info["raw_folder"] + "/page_*.json"
    )
else:
    raw_buildings = spark.createDataFrame([], source_schema("buildings"))
buildings, building_issues = prepare_buildings(raw_buildings)
building_count = buildings.count()
building_issue_count = building_issues.count()
if building_count + building_issue_count != building_info["received_count"]:
    raise ValueError("buildings: accepted and rejected counts do not reconcile to the downloaded records.")
if building_issue_count:
    building_issues.write.format("delta").mode("append").saveAsTable("data_quality_rejected_rows")
    raise ValueError(f"buildings: {building_issue_count} records require review in data_quality_rejected_rows.")
building_candidate = f"{run_folder}/candidate_buildings"
buildings.write.format("delta").mode("errorifexists").save(building_candidate)
if spark.catalog.tableExists("silver_building"):
    if "building_record_source" not in spark.table("silver_building").columns:
        spark.sql("ALTER TABLE silver_building ADD COLUMNS (building_record_source STRING)")
        DeltaTable.forName(spark, "silver_building").update(
            condition=F.col("building_record_source").isNull(),
            set={"building_record_source": F.lit("building dataset")},
        )
merge_silver(buildings, "silver_building", "building_id")
building_info["accepted_count"] = building_count
building_info["candidate_count"] = building_count
building_info["candidate_path"] = building_candidate

# %% [markdown]
# ## 5. Prepare and save the violation batch
# Apply the violation checks to the retained responses. Keep accepted and rejected
# counts balanced with the download, retain the accepted batch, then update Silver.
# The Warehouse still has its previous successful checkpoint.

# %%
violation_info = manifest["sources"]["violations"]
if violation_info["received_count"]:
    raw_violations = spark.read.schema(source_schema("violations")).option("multiLine", True).json(
        violation_info["raw_folder"] + "/page_*.json"
    )
else:
    raw_violations = spark.createDataFrame([], source_schema("violations"))
violations, violation_issues = prepare_violations(raw_violations)
violation_count = violations.count()
violation_issue_count = violation_issues.count()
if violation_count + violation_issue_count != violation_info["received_count"]:
    raise ValueError("violations: accepted and rejected counts do not reconcile to the downloaded records.")
if violation_issue_count:
    violation_issues.write.format("delta").mode("append").saveAsTable("data_quality_rejected_rows")
    raise ValueError(f"violations: {violation_issue_count} records require review in data_quality_rejected_rows.")
violation_candidate = f"{run_folder}/candidate_violations"
violations.write.format("delta").mode("errorifexists").save(violation_candidate)
merge_silver(violations, "silver_violation", "violation_id")
violation_info["accepted_count"] = violation_count
violation_info["candidate_count"] = violation_count
violation_info["candidate_path"] = violation_candidate

missing_ids = (
    spark.table("silver_violation").select("building_id").distinct()
    .join(spark.table("silver_building").select("building_id"), "building_id", "left_anti")
)
changed_ids = spark.read.format("delta").load(manifest["sources"]["violations"]["candidate_path"]).select("building_id").distinct()
reference_ids = (
    spark.table("silver_building").where(F.col("building_record_source") == "violation dataset")
    .select("building_id").join(changed_ids, "building_id", "inner").union(missing_ids).distinct()
)
reference_keys = [row["building_id"] for row in reference_ids.limit(1001).collect()]
if len(reference_keys) > 1000:
    raise ValueError("More than 1,000 building references need review; no automatic large reference repair runs.")

# %% [markdown]
# ## 6. Resolve only verified source coverage gaps
# Some official violations refer to IDs absent from the building dataset.
# The approved rule uses an address only when the official violation records agree
# on one address for that exact ID. Missing building details remain unknown, and the
# original relationship issue remains in the quality-review table.

# %%
if reference_keys:
    affected = raw_violations.withColumn("building_id", F.expr("try_cast(buildingid as bigint)")).join(missing_ids, "building_id", "inner")
    reference_rejections = affected.select(
        F.lit(run_id).alias("run_id"), F.lit("violations").alias("source_name"),
        F.col("violationid").alias("source_key"),
        F.to_json(F.struct(*[F.col(name) for name in source_schema("violations").fieldNames()])).alias("raw_record"),
        F.lit("The official building dataset has no matching building identifier.").alias("failure_reason"),
        F.current_timestamp().alias("rejected_at"), F.lit("awaiting_review").alias("review_status"),
        F.lit(None).cast("string").alias("resolution_note"), F.lit(None).cast("string").alias("resolution_run_id"),
    )
    reference_rejections.write.format("delta").mode("append").saveAsTable("data_quality_rejected_rows")
    reference_select = (
        "buildingid,boro,housenumber,streetname,zip,count(*) as reference_count,"
        "max(:updated_at) as source_updated_at"
    )
    upper = manifest["sources"]["violations"]["upper"]
    reference_filter = (
        f"boroid={int(settings['borough_id'])} AND buildingid in ({','.join(str(key) for key in reference_keys)}) "
        f"AND :updated_at <= '{upper}'"
    )
    response, addresses = read_source("wvxf-dwi5", {
        "$select": reference_select, "$where": reference_filter,
        "$group": "buildingid,boro,housenumber,streetname,zip", "$limit": 5000,
    })
    notebookutils.fs.mkdirs(f"{bronze}/reference_addresses/{run_id}")
    notebookutils.fs.put(f"{bronze}/reference_addresses/{run_id}/response.json", response.text, False)
    address_ids = [int(row["buildingid"]) for row in addresses]
    if len(address_ids) != len(set(address_ids)) or set(address_ids) != set(reference_keys):
        raise ValueError("The official violation addresses are missing or inconsistent for a building identifier.")
    expected_references = {
        row["building_id"]: row["count"] for row in
        spark.table("silver_violation").join(reference_ids, "building_id", "inner").groupBy("building_id").count().collect()
    }
    if any(int(row["reference_count"]) != expected_references[int(row["buildingid"])] for row in addresses):
        raise ValueError("The official address references do not reconcile to the retained violation records.")
    if any(not row.get("housenumber") or not row.get("streetname") for row in addresses):
        raise ValueError("A referenced building has no complete official address for review.")
    reference_rows = [{
        **row, "boroid": str(settings["borough_id"]), "dobbuildingclass": None,
        "legalclassa": None, "recordstatus": None,
    } for row in addresses]
    enriched, reference_errors = prepare_buildings(
        spark.createDataFrame(reference_rows, source_schema("buildings")),
        building_record_source="violation dataset",
    )
    if reference_errors.limit(1).count():
        reference_errors.write.format("delta").mode("append").saveAsTable("data_quality_rejected_rows")
        raise ValueError("The reference address fails the same building validation rules.")
    merge_silver(enriched, "silver_building", "building_id")
    building_info = manifest["sources"]["buildings"]
    original_candidate = spark.read.format("delta").load(building_info["candidate_path"])
    combined_path = f"{run_folder}/candidate_buildings_with_references"
    original_candidate.unionByName(enriched).write.format("delta").mode("errorifexists").save(combined_path)
    building_info["candidate_path"] = combined_path
    building_info["candidate_count"] += len(reference_keys)
    building_info["verified_reference_buildings"] = len(reference_keys)
    DeltaTable.forName(spark, "data_quality_rejected_rows").update(
        condition=F.col("run_id") == run_id,
        set={
            "review_status": F.lit("resolved_with_source_address"),
            "resolution_note": F.lit("One official violation address matches the exact building ID. Building master details remain unknown."),
            "resolution_run_id": F.lit(run_id),
        },
    )

# %% [markdown]
# ## 7. Hand the checked batch to publication
# The manifest records the retained batch locations and counts. The next notebook
# publishes that exact batch; this notebook never advances the Warehouse checkpoint.

# %%
manifest["status"] = "silver_validated"
notebookutils.fs.put(f"{run_folder}/manifest.json", json.dumps(manifest, indent=2), False)
print(json.dumps({
    "run_id": run_id, "status": manifest["status"],
    "sources": {"buildings": building_count, "violations": violation_count},
}, indent=2))
notebookutils.notebook.exit(json.dumps({"run_id": run_id, "manifest_path": f"{run_folder}/manifest.json"}))
