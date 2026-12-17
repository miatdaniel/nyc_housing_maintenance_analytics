# %% [markdown]
# # Validate and publish the reporting data
# This notebook checks the accepted Silver batch, stages it in the Warehouse,
# and calls a SQL procedure that publishes the business data and checkpoint together.
# It does not repair rejected records or mark a report refresh as successful.

# %% parameters
settings_json = ""
run_id = ""
run_mode = "publish"

# %% [markdown]
# ## Connect with the current project identity
# The connection uses the notebook's Microsoft identity and encrypted SQL transport.
# No password or access token appears in settings, output, or source control.

# %%
import json
import struct
import uuid
from datetime import datetime
from time import monotonic, sleep
from urllib.parse import urlsplit

import notebookutils
import pyodbc
import requests
from pyspark.sql import functions as F
from pyspark.sql import types as T

import com.microsoft.spark.fabric

spark.conf.set("spark.sql.session.timeZone", "UTC")
settings = json.loads(settings_json)
if not {"workspace_id", "silver_id", "warehouse_id"}.issubset(settings):
    raise ValueError("The publication environment settings are incomplete.")
if run_mode not in {"publish", "connection_test", "refresh_only"}:
    raise ValueError("The publication mode is not recognized.")
if run_mode != "connection_test" and not settings.get("semantic_model_id"):
    raise ValueError("The reporting model is missing from this environment's publication settings.")
run_id = str(uuid.UUID(run_id)) if run_id else str(uuid.uuid4())
silver_files = (
    f"abfss://{settings['workspace_id']}@onelake.dfs.fabric.microsoft.com/"
    f"{settings['silver_id']}/Files"
)


def refresh_reporting_model():
    model_id = str(uuid.UUID(settings["semantic_model_id"]))
    refresh_base = (
        f"https://api.powerbi.com/v1.0/myorg/groups/{settings['workspace_id']}"
        f"/datasets/{model_id}/refreshes"
    )
    headers = {"Authorization": "Bearer " + notebookutils.credentials.getToken("pbi")}
    refresh = requests.post(
        refresh_base, headers=headers,
        json={"type": "full", "commitMode": "transactional", "retryCount": 0},
        timeout=(15, 60),
    )
    refresh.raise_for_status()
    location = refresh.headers.get("Location")
    if not location:
        raise RuntimeError("Power BI accepts no identifiable refresh job; inspect publication before retrying.")
    refresh_path = urlsplit(location).path
    if not refresh_path.startswith(urlsplit(refresh_base).path + "/"):
        raise RuntimeError("Power BI returns an unexpected refresh job path.")
    refresh_url = "https://api.powerbi.com" + refresh_path
    deadline = monotonic() + 600
    while True:
        progress = requests.get(refresh_url, headers=headers, timeout=(15, 60))
        progress.raise_for_status()
        details = progress.json()
        status = details["status"]
        if status == "Completed":
            return "completed"
        if status in {"Failed", "Cancelled", "TimedOut", "Disabled"}:
            raise RuntimeError(f"Power BI refresh {status}: {details.get('messages', [])}")
        if monotonic() >= deadline:
            raise TimeoutError("Power BI refresh exceeds the publication wait limit.")
        sleep(max(15, int(progress.headers.get("Retry-After", "15"))))


if run_mode == "refresh_only":
    outcome = {"report_refresh": refresh_reporting_model(), "warehouse_load": "not_repeated"}
    print(json.dumps(outcome))
    notebookutils.notebook.exit(json.dumps(outcome))

response = requests.get(
    f"https://api.fabric.microsoft.com/v1/workspaces/{settings['workspace_id']}/warehouses/{settings['warehouse_id']}",
    headers={"Authorization": "Bearer " + notebookutils.credentials.getToken("pbi")},
    timeout=(15, 60),
)
response.raise_for_status()
warehouse_endpoint = response.json()["properties"]["connectionString"]
if not warehouse_endpoint.endswith(".datawarehouse.fabric.microsoft.com"):
    raise ValueError("The Warehouse endpoint does not match the supported Fabric SQL service.")
sql_token = notebookutils.credentials.getToken("https://database.windows.net/").encode("utf-16-le")
token_buffer = struct.pack("<I", len(sql_token)) + sql_token
connection = pyodbc.connect(
    "Driver={ODBC Driver 18 for SQL Server};"
    f"Server=tcp:{warehouse_endpoint},1433;Database=warehouse_housing_gold;"
    "Encrypt=yes;TrustServerCertificate=no;",
    attrs_before={1256: token_buffer}, autocommit=True, timeout=60,
)
del sql_token, token_buffer

if run_mode == "connection_test":
    with connection.cursor() as cursor:
        value = cursor.execute("SELECT CAST(1 AS int)").fetchone()[0]
    assert value == 1, "The SQL connection check does not return the expected value."
    result = {"connection_test": "passed", "encrypted_transport": True, "password_in_code": False}
    notebookutils.fs.mkdirs("Files/test_results")
    notebookutils.fs.put("Files/test_results/sql_connection.json", json.dumps(result, indent=2), True)
    connection.close()
    print(json.dumps(result, indent=2))
    notebookutils.notebook.exit(json.dumps(result))

# %% [markdown]
# ## Reconcile the accepted batch
# The batch manifest identifies the exact extraction run. Counts and identifiers
# must match before the notebook stages any business changes.

# %%
manifest_path = f"{silver_files}/runs/{run_id}/manifest.json"
manifest = json.loads(notebookutils.fs.head(manifest_path, 1024 * 1024))
if manifest["run_id"] != run_id or manifest["status"] != "silver_validated":
    raise ValueError("The source run does not have a validated Silver manifest.")

stage_tables = {"buildings": "staging_building", "violations": "staging_violation"}
for source_name, stage_name in stage_tables.items():
    info = manifest["sources"][source_name]
    candidate = spark.read.format("delta").load(info["candidate_path"])
    if candidate.count() != info["candidate_count"]:
        raise ValueError(f"{source_name}: candidate records do not match the extraction manifest.")
    key = "building_id" if source_name == "buildings" else "violation_id"
    if candidate.groupBy(key).count().where(F.col("count") > 1).limit(1).count():
        raise ValueError(f"{source_name}: the candidate batch contains duplicate identifiers.")
    candidate.write.mode("overwrite").synapsesql(f"warehouse_housing_gold.dbo.{stage_name}")

checkpoint_rows = [
    (
        source_name,
        datetime.fromisoformat(info["upper"].replace("Z", "+00:00")).replace(tzinfo=None),
        run_id,
    )
    for source_name, info in manifest["sources"].items()
]
checkpoint_schema = T.StructType([
    T.StructField("source_name", T.StringType(), False),
    T.StructField("source_updated_at", T.TimestampType(), False),
    T.StructField("run_id", T.StringType(), False),
])
spark.createDataFrame(checkpoint_rows, checkpoint_schema).write.mode("overwrite").synapsesql(
    "warehouse_housing_gold.dbo.staging_checkpoint"
)
expected_buildings = spark.table("silver_building").count()
expected_violations = spark.table("silver_violation").count()
expected_open = spark.table("silver_violation").where(F.col("record_status") == "open").count()

# %% [markdown]
# ## Publish through the SQL quality gate
# SQL checks relationships and totals inside the transaction. A failure rolls back
# business changes and the checkpoint. Repeating a successful batch does not add
# another copy of a violation or that day's backlog.

# %%
try:
    connection.timeout = 600
    with connection.cursor() as cursor:
        cursor.execute(
            "EXEC dbo.publish_housing @run_id=?, @observation_date=?, "
            "@expected_buildings=?, @expected_violations=?, @expected_open=?",
            run_id, manifest["observation_date"], expected_buildings, expected_violations, expected_open,
        )
        row = cursor.execute(
            "SELECT total_buildings, total_violations, open_violations, load_status "
            "FROM dbo.load_history WHERE run_id=?", run_id,
        ).fetchone()
        if row is None:
            raise RuntimeError("The Warehouse does not contain the committed load result.")
        if tuple(row[:3]) != (expected_buildings, expected_violations, expected_open):
            raise RuntimeError("The committed Warehouse result does not match the Silver checks.")
finally:
    connection.close()

result = {
    "run_id": run_id, "status": row[3], "observation_date": manifest["observation_date"],
    "total_buildings": row[0], "total_violations": row[1], "open_violations": row[2],
    "source_reconciliation": "passed", "report_refresh": "not_started",
}
notebookutils.fs.mkdirs("Files/test_results")
notebookutils.fs.put(f"Files/test_results/gold_{run_id}.json", json.dumps(result, indent=2), True)

# %% [markdown]
# ## Refresh and verify Power BI
# The Warehouse transaction already succeeds before this step starts. A failed
# report refresh leaves that data intact and reports a separate publication failure.
# The pipeline does not report overall success until the refresh completes.

# %%
result["report_refresh"] = refresh_reporting_model()
result["status"] = "published"
notebookutils.fs.put(f"Files/test_results/gold_{run_id}.json", json.dumps(result, indent=2), True)
print(json.dumps(result, indent=2))
notebookutils.notebook.exit(json.dumps(result))
