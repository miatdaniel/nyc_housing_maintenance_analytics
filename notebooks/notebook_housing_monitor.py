# %% [markdown]
# # Check project health and spending
# This independent check records the latest pipeline state and unresolved quality
# records. The separate billing mode also records reported capacity spending. It does not
# treat the entire shared capacity bill as this project's exact cost.
#
# The separate budget demonstration uses labelled test values only. It never
# creates Azure charges to reach a threshold.

# %% parameters
settings_json = ""
run_mode = "monitor"
test_budget = "100"
test_spend = "0"
test_forecast = ""
actual_cost_json = ""
forecast_cost_json = ""

# %%
import json
import uuid
from datetime import datetime, timedelta, timezone
from decimal import Decimal, InvalidOperation

import notebookutils
import requests
from pyspark.sql import functions as F
from pyspark.sql import types as T

import com.microsoft.spark.fabric

spark.conf.set("spark.sql.session.timeZone", "UTC")
settings = json.loads(settings_json)
if run_mode not in {"monitor", "health_only", "budget_demo"}:
    raise ValueError("The monitoring mode must be monitor, health_only or budget_demo.")
if not {"workspace_id", "silver_id", "warehouse_id", "semantic_model_id"}.issubset(settings):
    raise ValueError("The monitoring environment settings are incomplete.")
now = datetime.now(timezone.utc)
snapshot_time = now.replace(tzinfo=None)
snapshot_id = str(uuid.uuid4())
folder = f"Files/monitoring/{snapshot_id}"
notebookutils.fs.mkdirs(folder)


def refresh_report():
    result = notebookutils.notebook.run(
        "notebook_housing_validate", 900,
        {"settings_json": settings_json, "run_mode": "refresh_only"},
    )
    if json.loads(result)["report_refresh"] != "completed":
        raise RuntimeError("The operational report refresh does not complete.")


def budget_demo_values(budget_value, spend_value, forecast_value=""):
    amounts = {}
    for label, raw in (("budget", budget_value), ("spend", spend_value), ("forecast", forecast_value)):
        if label == "forecast" and (raw is None or not str(raw).strip()):
            amounts[label] = None
            continue
        try:
            amount = Decimal(str(raw))
        except InvalidOperation as error:
            raise ValueError(f"The test {label} must be a valid amount.") from error
        if not amount.is_finite() or not 0 <= amount < Decimal("10000000000000000"):
            raise ValueError(f"The test {label} must be finite, non-negative, and fit the stored amount.")
        if label == "budget" and amount == 0:
            raise ValueError("The test budget must be greater than zero.")
        if amount.quantize(Decimal("0.01")) != amount:
            raise ValueError(f"The test {label} supports at most two decimal places; extra precision is not rounded.")
        amounts[label] = amount
    budget, spend, forecast = amounts["budget"], amounts["spend"], amounts["forecast"]
    return {
        **amounts,
        "used_percent": spend / budget * 100,
        "forecast_percent": forecast / budget * 100 if forecast is not None else None,
        "alert_condition": spend * 100 >= budget * 85 or (forecast is not None and forecast * 100 >= budget * 85),
    }


def health_outcome(pipeline_status, last_publication, pending, observed_at):
    due = observed_at.replace(hour=2, minute=0, second=0, microsecond=0)
    if observed_at.hour < 3:
        due -= timedelta(days=1)
    healthy = (
        pipeline_status == "Completed" and pending == 0
        and last_publication is not None and last_publication >= due.replace(tzinfo=None)
    )
    return {
        "pipeline_status": pipeline_status, "unresolved_quality_rows": pending,
        "health_status": "healthy" if healthy else "needs_attention",
        "alert_condition": not healthy,
    }


# %% [markdown]
# ## Demonstrate the exact 85 percent condition
# This mode records test values in a separate table. A value of 84.99 percent does
# not trigger the demonstration; 85 percent or more does. The notebook returns
# the condition; a separate test pipeline creates the explicit expected failure.
# No housing records or Azure budget resources change.

# %%
if run_mode == "budget_demo":
    values = budget_demo_values(test_budget, test_spend, test_forecast)
    budget, spend, forecast = values["budget"], values["spend"], values["forecast"]
    schema = T.StructType([
        T.StructField("observation_time", T.TimestampType(), False),
        T.StructField("test_budget", T.DecimalType(18, 2), False),
        T.StructField("test_spend", T.DecimalType(18, 2), False),
        T.StructField("threshold_percent", T.DecimalType(5, 2), False),
        T.StructField("is_test", T.BooleanType(), False),
        T.StructField("test_forecast", T.DecimalType(18, 2), True),
    ])
    spark.createDataFrame(
        [(snapshot_time, budget, spend, Decimal("85"), True, forecast)], schema
    ).write.mode("append").synapsesql("warehouse_housing_gold.dbo.alert_test_values")
    current_percent = values["used_percent"]
    forecast_percent = values["forecast_percent"]
    triggered = values["alert_condition"]
    evidence = {
        "is_test": True, "uses_simulated_amounts": True, "spending_actions_used_to_reach_threshold": False,
        "test_used_percent": str(current_percent),
        "test_forecast_percent": str(forecast_percent) if forecast_percent is not None else None,
        "threshold_percent": "85", "alert_condition": bool(triggered),
        "report_refresh": "not_started",
    }
    notebookutils.fs.put(f"{folder}/budget_demo.json", json.dumps(evidence, indent=2), False)
    refresh_report()
    evidence["report_refresh"] = "completed"
    notebookutils.fs.put(f"{folder}/budget_demo.json", json.dumps(evidence, indent=2), True)
    print(json.dumps(evidence))
    notebookutils.notebook.exit(json.dumps(evidence))

# %% [markdown]
# ## Observe the daily pipeline independently
# Reading the project's own job status does not enable tenant diagnostic collection
# or replace the deferred native agent. The check compares the latest committed
# publication with the agreed 02:00 UTC run and one-hour completion window.

# %%
if not settings.get("pipeline_id"):
    raise ValueError("The monitored daily pipeline is missing.")
headers = {"Authorization": "Bearer " + notebookutils.credentials.getToken("pbi")}
jobs = requests.get(
    f"https://api.fabric.microsoft.com/v1/workspaces/{settings['workspace_id']}"
    f"/items/{settings['pipeline_id']}/jobs/instances",
    headers=headers, timeout=(15, 60),
)
jobs.raise_for_status()
instances = jobs.json()["value"]
if not instances:
    raise ValueError("No pipeline execution exists to monitor.")
latest = max(instances, key=lambda row: row.get("startTimeUtc") or "")


def utc_value(value):
    if not value:
        return None
    stamp = datetime.fromisoformat(value.replace("Z", "+00:00"))
    if stamp.tzinfo is None:
        stamp = stamp.replace(tzinfo=timezone.utc)
    return stamp.astimezone(timezone.utc).replace(tzinfo=None)


last_publication = spark.read.synapsesql("warehouse_housing_gold.dbo.load_history").agg(
    F.max("completed_at").alias("latest")
).first()["latest"]
if not spark.catalog.tableExists("data_quality_rejected_rows"):
    raise ValueError("The quality review table is missing; pipeline health cannot be verified.")
pending = spark.table("data_quality_rejected_rows").where(
    F.col("review_status").isNull()
    | ~F.col("review_status").isin("resolved", "resolved_with_source_address")
).count()
health = health_outcome(latest["status"], last_publication, pending, now)
health_schema = T.StructType([
    T.StructField("observed_at", T.TimestampType(), False),
    T.StructField("pipeline_status", T.StringType(), False),
    T.StructField("started_at", T.TimestampType(), True),
    T.StructField("ended_at", T.TimestampType(), True),
    T.StructField("last_publication_at", T.TimestampType(), True),
    T.StructField("unresolved_quality_rows", T.LongType(), False),
    T.StructField("health_status", T.StringType(), False),
])
spark.createDataFrame([(
    snapshot_time, latest["status"], utc_value(latest.get("startTimeUtc")),
    utc_value(latest.get("endTimeUtc")), last_publication, pending, health["health_status"],
)], health_schema).write.mode("append").synapsesql("warehouse_housing_gold.dbo.pipeline_health")
notebookutils.fs.put(f"{folder}/pipeline_health.json", json.dumps(health, indent=2), False)
refresh_report()
if run_mode == "health_only":
    summary = {**health, "report_refresh": "completed", "billing_source_status": "not_requested"}
    print(json.dumps(summary))
    notebookutils.notebook.exit(json.dumps(summary))

# %% [markdown]
# ## Read authoritative actual costs and the month-end forecast
# Authenticated pipeline Web activities supply both API responses, restricted to
# the supplied capacity resource. Notebook code does not receive their tokens.
# Billing data
# arrives with a provider delay. Errors remain visible; an unavailable forecast
# never becomes an invented zero.

# %%
if not {"azure_subscription_id", "capacity_resource_id"}.issubset(settings):
    raise ValueError("The capacity billing scope is missing from billing mode.")
subscription = str(uuid.UUID(settings["azure_subscription_id"]))
capacity = settings["capacity_resource_id"]
if not capacity.lower().startswith(f"/subscriptions/{subscription.lower()}/"):
    raise ValueError("The billing resource does not belong to the approved subscription.")
def billing_payload(value, operation):
    if not str(value).strip():
        raise ValueError(f"The pipeline does not supply the {operation} billing response. Check its Web activity.")
    try:
        payload = json.loads(value)
    except json.JSONDecodeError as error:
        raise ValueError(f"The {operation} billing response is not valid JSON.") from error
    if operation == "forecast" and (payload is None or isinstance(payload, dict) and payload.get("statusCode") == 204):
        return None
    if not isinstance(payload, dict) or not isinstance(payload.get("properties"), dict):
        raise ValueError(f"The {operation} response does not contain the expected billing properties.")
    return payload


def cost_values(payload):
    columns = {column["name"]: index for index, column in enumerate(payload["properties"]["columns"])}
    rows = payload["properties"]["rows"]
    if not rows or not {"Cost", "Currency"}.issubset(columns):
        raise ValueError("The billing response does not contain reported costs and currency.")
    currencies = {row[columns["Currency"]] for row in rows}
    if len(currencies) != 1:
        raise ValueError("Costs in different currencies cannot be added.")
    return sum(Decimal(str(row[columns["Cost"]])) for row in rows), next(iter(currencies))


actual = billing_payload(actual_cost_json, "query")
forecast_response = billing_payload(forecast_cost_json, "forecast")
for operation, payload in (("query", actual), ("forecast", forecast_response)):
    notebookutils.fs.put(f"{folder}/{operation}_response.json", json.dumps(payload), False)
first = now.replace(day=1, hour=0, minute=0, second=0, microsecond=0)
actual_amount, currency = cost_values(actual)
forecast_amount = None
source_status = "forecast_unavailable"
if forecast_response is not None:
    forecast_amount, forecast_currency = cost_values(forecast_response)
    if forecast_currency != currency:
        raise ValueError("Actual and forecast currencies do not match.")
    source_status = "available"
cost_schema = T.StructType([
    T.StructField("observed_at", T.TimestampType(), False),
    T.StructField("period_start", T.DateType(), False),
    T.StructField("actual_cost", T.DecimalType(18, 6), False),
    T.StructField("forecast_cost", T.DecimalType(18, 6), True),
    T.StructField("currency", T.StringType(), False),
    T.StructField("scope_label", T.StringType(), False),
    T.StructField("source_status", T.StringType(), False),
])
scale = Decimal("0.000001")
spark.createDataFrame([(
    snapshot_time, first.date(), actual_amount.quantize(scale),
    forecast_amount.quantize(scale) if forecast_amount is not None else None,
    currency, "Supplied capacity total, including other workloads", source_status,
)], cost_schema).write.mode("append").synapsesql("warehouse_housing_gold.dbo.cost_history")
refresh_report()
summary = {**health, "billing_source_status": source_status, "financial_amounts_omitted_from_log": True}
print(json.dumps(summary))
if health["alert_condition"]:
    raise RuntimeError("The daily pipeline is incomplete, late, or has unresolved quality records. Review pipeline_health.")
notebookutils.notebook.exit(json.dumps(summary))
