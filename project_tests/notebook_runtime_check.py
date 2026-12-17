# %% [markdown]
# # Check the cloud runtime
# This notebook checks Spark and the built-in connection tools before the data load.
# It does not install packages, download the source dataset, or change business tables.

# %%
import importlib.util
import json

import notebookutils
from pyspark.sql import functions as F

spark.conf.set("spark.sql.session.timeZone", "UTC")
result = {
    "spark_version": spark.version,
    "spark_count": spark.range(10).select(F.count("*")).first()[0],
    "pyodbc_available": importlib.util.find_spec("pyodbc") is not None,
    "requests_available": importlib.util.find_spec("requests") is not None,
}
if result["pyodbc_available"]:
    import pyodbc

    result["odbc_drivers"] = pyodbc.drivers()

import com.microsoft.spark.fabric

result["warehouse_read_available"] = hasattr(spark.read, "synapsesql")
result["warehouse_write_available"] = hasattr(spark.range(1).write, "synapsesql")
assert result["spark_count"] == 10, "The basic Spark count does not match the test input."
print(json.dumps(result, indent=2))
notebookutils.fs.mkdirs("Files/test_results")
notebookutils.fs.put("Files/test_results/runtime_check.json", json.dumps(result, indent=2), True)
notebookutils.notebook.exit(json.dumps(result))
