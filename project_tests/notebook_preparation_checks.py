# %% [markdown]
# # Compare preparation results before release
# This check applies the saved and candidate preparation code to the same retained
# source records and isolated fixtures. It compares every accepted field and every
# rejected original and reason. It never writes to business or quality-review tables.

# %% parameters
settings_json = ""
baseline_source = ""
candidate_source = ""
baseline_run_id = ""
reference_run_id = ""

# %%
import ast
import json
import uuid

import notebookutils
from delta.tables import DeltaTable
from pyspark.sql import functions as F
from pyspark.sql import types as T

spark.conf.set("spark.sql.session.timeZone", "UTC")
settings = json.loads(settings_json)
test_id = str(uuid.uuid4())
bronze = (
    f"abfss://{settings['workspace_id']}@onelake.dfs.fabric.microsoft.com/"
    f"{settings['bronze_id']}/Files"
)


def load_preparation(source):
    tree = ast.parse(source)
    spec = next(
        node.value for node in tree.body
        if isinstance(node, ast.Assign)
        and any(isinstance(target, ast.Name) and target.id == "source_specs" for target in node.targets)
    )
    functions = [node for node in tree.body if isinstance(node, ast.FunctionDef)]
    namespace = {
        "spark": spark, "F": F, "T": T, "DeltaTable": DeltaTable,
        "settings": settings, "run_id": test_id, "source_specs": ast.literal_eval(spec),
    }
    exec(compile(ast.Module(body=functions, type_ignores=[]), "<preparation under test>", "exec"), namespace)
    return tree, namespace


old_tree, old = load_preparation(baseline_source)
new_tree, new = load_preparation(candidate_source)
for name in ("source_schema", "merge_silver", "read_source", "source_metadata"):
    old_function = next(node for node in old_tree.body if isinstance(node, ast.FunctionDef) and node.name == name)
    new_function = next(node for node in new_tree.body if isinstance(node, ast.FunctionDef) and node.name == name)
    if ast.dump(old_function) != ast.dump(new_function):
        raise AssertionError(f"The existing {name} behavior changes outside the preparation rewrite.")
old_pages = next(node for node in ast.walk(old_tree) if isinstance(node, ast.For) and isinstance(node.target, ast.Name) and node.target.id == "offset")
new_pages = next(node for node in ast.walk(new_tree) if isinstance(node, ast.For) and isinstance(node.target, ast.Name) and node.target.id == "offset")
if [ast.dump(node) for node in old_pages.body] != [ast.dump(node) for node in new_pages.body]:
    raise AssertionError("The bounded source-page request or completeness checks change.")

results = []


def compare_records(label, raw, source_name, expected_good=None, expected_bad=None, reference=False):
    before_good, before_bad = old["prepare_records"](raw, source_name)
    if source_name == "buildings":
        source = "violation dataset" if reference else "building dataset"
        after_good, after_bad = new["prepare_buildings"](raw, building_record_source=source)
        if reference:
            before_good = old["add_business_hash"](
                before_good.withColumn("building_record_source", F.lit("violation dataset"))
            )
    else:
        after_good, after_bad = new["prepare_violations"](raw)
    before_good.cache()
    after_good.cache()
    before_bad.cache()
    after_bad.cache()
    try:
        if before_good.schema != after_good.schema or before_bad.schema != after_bad.schema:
            raise AssertionError(f"{label}: output names, order, types or nullability change.")
        if before_good.exceptAll(after_good).limit(1).count() or after_good.exceptAll(before_good).limit(1).count():
            raise AssertionError(f"{label}: an accepted value or change fingerprint differs.")
        review_columns = [name for name in before_bad.columns if name != "rejected_at"]
        before_review = before_bad.select(*review_columns)
        after_review = after_bad.select(*review_columns)
        if before_review.exceptAll(after_review).limit(1).count() or after_review.exceptAll(before_review).limit(1).count():
            raise AssertionError(f"{label}: a rejected original, identifier, reason or review state differs.")
        good_count, bad_count = after_good.count(), after_bad.count()
        if expected_good is not None and (good_count, bad_count) != (expected_good, expected_bad):
            raise AssertionError(f"{label}: expected acceptance or rejection behavior fails.")
        results.append({"case": label, "accepted": good_count, "rejected": bad_count, "result": "passed"})
    finally:
        before_good.unpersist()
        after_good.unpersist()
        before_bad.unpersist()
        after_bad.unpersist()


# %% [markdown]
# ## Compare the retained full baseline
# Both versions read exactly the same raw files. No API is called and no current
# Silver table is changed. Execution timestamps are the only excluded review field.

# %%
for source_name in ("buildings", "violations"):
    raw = spark.read.schema(old["source_schema"](source_name)).option("multiLine", True).json(
        f"{bronze}/raw_{source_name}/{baseline_run_id}/page_*.json"
    )
    compare_records(f"full_baseline_{source_name}", raw, source_name)
    compare_records(f"empty_{source_name}", spark.createDataFrame([], old["source_schema"](source_name)), source_name, 0, 0)

# %% [markdown]
# ## Compare rejected records and field boundaries
# Fixtures cover invalid identifiers, statuses, classes, dates and unit counts.
# Duplicate and missing identifiers remain rejected. Description limits use UTF-8
# bytes, including values exactly at and immediately above the reporting limit.

# %%
building = {
    "source_updated_at": "2026-01-01T00:00:00.000Z",
    "buildingid": "100", "boroid": str(settings["borough_id"]), "boro": " STATEN ISLAND ",
    "housenumber": " 10 ", "streetname": " TEST STREET ", "zip": "10301",
    "dobbuildingclass": " A1 ", "legalclassa": "2", "recordstatus": " Active ",
}
building_rows = [
    building,
    {**building, "buildingid": "101", "legalclassa": None},
    {**building, "buildingid": "102", "legalclassa": "1.5"},
    {**building, "buildingid": "103", "boro": None},
    {**building, "buildingid": "invalid"},
    {**building, "buildingid": "104", "boroid": "4"},
    {**building, "buildingid": "105", "source_updated_at": "bad time"},
    {**building, "buildingid": "-1"},
    {**building, "buildingid": None},
    {**building, "buildingid": None},
    {**building, "buildingid": "106"},
    {**building, "buildingid": "106"},
]
compare_records(
    "building_checks", spark.createDataFrame(building_rows, old["source_schema"]("buildings")),
    "buildings", 2, 10,
)
violation = {
    "source_updated_at": "2026-01-01T00:00:00.000Z",
    "violationid": "201", "buildingid": "100", "boroid": str(settings["borough_id"]),
    "class": "C", "inspectiondate": "2025-12-01T00:00:00.000",
    "currentstatusdate": None, "originalcorrectbydate": None,
    "ordernumber": " TEST ", "novdescription": "Fixture only.", "violationstatus": " Open ",
}
violation_rows = [
    violation,
    {**violation, "violationid": "202", "inspectiondate": None},
    {**violation, "violationid": "203", "class": "I"},
    {**violation, "violationid": "204", "violationstatus": "Close"},
    {**violation, "violationid": "205", "buildingid": "invalid"},
    {**violation, "violationid": "invalid"},
    {**violation, "violationid": "206", "class": "Z"},
    {**violation, "violationid": "207", "violationstatus": "unknown"},
    {**violation, "violationid": "208", "inspectiondate": "bad date"},
    {**violation, "violationid": "209", "currentstatusdate": "bad date"},
    {**violation, "violationid": "210", "originalcorrectbydate": "bad date"},
    {**violation, "violationid": "211", "source_updated_at": None},
    {**violation, "violationid": "212", "boroid": "4"},
    {**violation, "violationid": "213", "novdescription": "\u00e9" * 4000},
    {**violation, "violationid": "214", "novdescription": "\u00e9" * 4001},
    {**violation, "violationid": "215"},
    {**violation, "violationid": "215"},
    {**violation, "violationid": None},
    {**violation, "violationid": None},
]
compare_records(
    "violation_checks", spark.createDataFrame(violation_rows, old["source_schema"]("violations")),
    "violations", 5, 14,
)

# %% [markdown]
# ## Compare the approved source-address references
# Missing building-master attributes stay unknown. Both versions use the same
# retained official addresses and must produce the same provenance and fingerprints.

# %%
addresses = json.loads(notebookutils.fs.head(
    f"{bronze}/reference_addresses/{reference_run_id}/response.json", 1024 * 1024
))
reference_rows = [
    {**row, "boroid": str(settings["borough_id"]), "dobbuildingclass": None,
     "legalclassa": None, "recordstatus": None}
    for row in addresses
]
compare_records(
    "verified_reference_addresses",
    spark.createDataFrame(reference_rows, old["source_schema"]("buildings")),
    "buildings", len(reference_rows), 0, reference=True,
)
evidence = {
    "run_id": test_id, "cases": results, "result": "passed",
    "accepted_fields_and_hashes_match": True, "rejected_originals_and_reasons_match": True,
    "http_and_silver_merge_rules_unchanged": True, "business_tables_written": False,
}
notebookutils.fs.mkdirs("Files/test_results")
notebookutils.fs.put(f"Files/test_results/preparation_equivalence_{test_id}.json", json.dumps(evidence, indent=2), False)
print(json.dumps(evidence, indent=2))
notebookutils.notebook.exit(json.dumps(evidence))
