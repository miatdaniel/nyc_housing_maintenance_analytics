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
# ## Read the run settings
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
# ## Define the data checks
# Required identifiers, recognized status codes, and valid supplied dates protect
# reporting. Optional missing dates remain unknown. Class I remains unranked rather
# than receiving an invented hazard level.

# %%
def source_schema(source_name):
    fields = ["source_updated_at"] + source_specs[source_name]["columns"]
    return T.StructType([T.StructField(name, T.StringType(), True) for name in fields])


def add_business_hash(frame):
    columns = sorted(
        name for name in frame.columns
        if not name.startswith("_") and name not in {"failure_reason", "source_updated_at", "row_hash"}
    )
    return frame.withColumn("row_hash", F.sha2(F.to_json(F.struct(*columns)), 256))


def prepare_records(raw, source_name):
    raw = raw.withColumn("_raw_record", F.to_json(F.struct(*raw.columns)))
    raw = raw.withColumn("_source_time", F.col("source_updated_at"))
    common = [
        F.expr("try_cast(buildingid as bigint)").alias("building_id"),
        F.expr("try_cast(source_updated_at as timestamp)").alias("source_updated_at"),
        F.col("_raw_record"),
        F.col("_source_time"),
        F.expr("try_cast(boroid as int)").alias("_borough_id"),
    ]
    if source_name == "buildings":
        checked = raw.select(
            *common,
            F.upper(F.trim("boro")).alias("borough"),
            F.trim("housenumber").alias("house_number"),
            F.trim("streetname").alias("street_name"),
            F.trim("zip").alias("postal_code"),
            F.trim("dobbuildingclass").alias("building_type"),
            F.expr("try_cast(legalclassa as bigint)").alias("residential_units"),
            F.lower(F.trim("recordstatus")).alias("source_record_status"),
            F.lit("building dataset").alias("building_record_source"),
            F.col("legalclassa").alias("_units_text"),
        )
        key = "building_id"
        checks = [
            (F.col("borough").isNull(), "The borough name is missing."),
            (
                F.col("_units_text").isNotNull() & F.col("residential_units").isNull(),
                "The supplied residential unit count is not a whole number.",
            ),
        ]
    else:
        checked = raw.select(
            *common,
            F.expr("try_cast(violationid as bigint)").alias("violation_id"),
            F.upper(F.trim("class")).alias("source_class"),
            F.lower(F.trim("violationstatus")).alias("_status_text"),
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
        )
        key = "violation_id"
        checks = [
            (F.col("violation_id").isNull() | (F.col("violation_id") <= 0), "The violation identifier is missing or invalid."),
            (F.col("source_class").isNull() | ~F.col("source_class").isin("A", "B", "C", "I"), "The source class is not recognized."),
            (F.col("record_status").isNull(), "The source open or closed status is not recognized."),
            (F.col("_inspection_text").isNotNull() & F.col("inspection_date").isNull(), "The supplied inspection date is invalid."),
            (F.col("_status_date_text").isNotNull() & F.col("status_date").isNull(), "The supplied status date is invalid."),
            (F.col("_deadline_text").isNotNull() & F.col("original_deadline").isNull(), "The supplied deadline date is invalid."),
            (F.length(F.encode("violation_description", "UTF-8")) > 8000, "The description exceeds the reporting column size."),
        ]
    checks.extend([
        (F.col("building_id").isNull() | (F.col("building_id") <= 0), "The building identifier is missing or invalid."),
        (F.col("source_updated_at").isNull(), "The source update timestamp is missing or invalid."),
        (F.col("_borough_id").isNull() | (F.col("_borough_id") != int(settings["borough_id"])), "The record is outside the agreed borough."),
    ])
    checked = checked.withColumn(
        "failure_reason", F.concat_ws(" ", *[F.when(condition, message) for condition, message in checks])
    )
    checked = add_business_hash(checked)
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
    if source_name == "buildings":
        columns = [
            "building_id", "borough", "house_number", "street_name", "postal_code",
            "building_type", "residential_units", "source_record_status", "building_record_source", "source_updated_at", "row_hash",
        ]
    else:
        columns = [
            "violation_id", "building_id", "source_class", "record_status", "inspection_date",
            "status_date", "original_deadline", "order_code", "violation_description", "source_updated_at", "row_hash",
        ]
    return accepted.select(*columns), rejected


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
        good, bad = prepare_records(spark.createDataFrame(rows, source_schema("violations")), "violations")
        observed_good, observed_bad = good.count(), bad.count()
        assert (observed_good, observed_bad) == (expected_good, expected_bad), label
        tests.append({"test": label, "accepted": observed_good, "rejected": observed_bad, "status": "passed"})
    evidence = {"run_id": run_id, "tests": tests, "fixture_only": True}
    notebookutils.fs.mkdirs("Files/test_results")
    notebookutils.fs.put("Files/test_results/data_rules.json", json.dumps(evidence, indent=2), True)
    print(json.dumps(evidence, indent=2))
    notebookutils.notebook.exit(json.dumps(evidence))

# %% [markdown]
# ## Download and preserve the source pages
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
    received = int(retained_summary["records"]) if run_mode == "replay" else 0
    page_size = 5000
    last_key = 0
    for offset in ([] if run_mode == "replay" else range(0, expected_count, page_size)):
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
# ## Prepare Silver data and keep rejected records
# Each source record passes the same explicit checks. Required failures preserve
# their original values and stop publication. Accepted source batches remain
# available for Gold replay even if Silver completes before the Warehouse.

# %%
for source_name, spec in source_specs.items():
    source_info = manifest["sources"][source_name]
    if source_info["received_count"]:
        raw = spark.read.schema(source_schema(source_name)).option("multiLine", True).json(
            source_info["raw_folder"] + "/page_*.json"
        )
    else:
        raw = spark.createDataFrame([], source_schema(source_name))
    accepted, rejected = prepare_records(raw, source_name)
    rejected_count = rejected.count()
    accepted_count = accepted.count()
    if accepted_count + rejected_count != source_info["received_count"]:
        raise ValueError(f"{source_name}: accepted and rejected counts do not reconcile to the downloaded records.")
    if rejected_count:
        rejected.write.format("delta").mode("append").saveAsTable("data_quality_rejected_rows")
        raise ValueError(f"{source_name}: {rejected_count} records require review in data_quality_rejected_rows.")
    candidate_path = f"{run_folder}/candidate_{source_name}"
    accepted.write.format("delta").mode("errorifexists").save(candidate_path)
    if source_name == "buildings" and spark.catalog.tableExists(spec["table"]):
        if "building_record_source" not in spark.table(spec["table"]).columns:
            spark.sql("ALTER TABLE silver_building ADD COLUMNS (building_record_source STRING)")
            DeltaTable.forName(spark, spec["table"]).update(
                condition=F.col("building_record_source").isNull(),
                set={"building_record_source": F.lit("building dataset")},
            )
    merge_silver(accepted, spec["table"], "building_id" if source_name == "buildings" else "violation_id")
    source_info["accepted_count"] = accepted_count
    source_info["candidate_count"] = accepted_count
    source_info["candidate_path"] = candidate_path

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
# ## Resolve only verified source coverage gaps
# Some official violations refer to IDs absent from the building dataset.
# The approved rule uses an address only when the official violation records agree
# on one address for that exact ID. Missing building details remain unknown, and the
# original relationship issue remains in the quality-review table.

# %%
if reference_keys:
    affected = raw.withColumn("building_id", F.expr("try_cast(buildingid as bigint)")).join(missing_ids, "building_id", "inner")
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
    enriched, reference_errors = prepare_records(
        spark.createDataFrame(reference_rows, source_schema("buildings")), "buildings"
    )
    if reference_errors.limit(1).count():
        reference_errors.write.format("delta").mode("append").saveAsTable("data_quality_rejected_rows")
        raise ValueError("The reference address fails the same building validation rules.")
    enriched = add_business_hash(enriched.withColumn("building_record_source", F.lit("violation dataset")))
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

manifest["status"] = "silver_validated"
notebookutils.fs.put(f"{run_folder}/manifest.json", json.dumps(manifest, indent=2), False)
print(json.dumps({"run_id": run_id, "status": manifest["status"], "sources": {
    name: info["accepted_count"] for name, info in manifest["sources"].items()
}}, indent=2))
notebookutils.notebook.exit(json.dumps({"run_id": run_id, "manifest_path": f"{run_folder}/manifest.json"}))
