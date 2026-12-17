# Test results

Status: implementation in progress.

| Check | Result | Evidence |
| --- | --- | --- |
| Correct Microsoft account and supplied capacity | Passed after fresh project sign-in | Fabric lists the intended active F2 capacity |
| Personal GitHub identity | Passed | Project-scoped sign-in identifies the approved portfolio account |
| Source volume | Passed | Staten Island: 22,481 buildings and 194,296 violations at the 17 December 2026 check |
| Scope approval | Confirmed | The first release covers Staten Island |
| Cloud runtime | Passed | Fabric Spark 4.1; a 10-row count returns 10; supported Warehouse connector is available |
| Encrypted Warehouse connection | Passed | The intended development database returns the SQL connection check |
| Focused PySpark quality rules | Passed: 5 cases | Valid row with optional missing dates; invalid building ID; unknown status; invalid date; duplicate identifier |
| Warehouse schema and initial procedure | Passed | SQL definitions deploy after removing an unsupported setting |
| Native release stages | Passed: dev-to-test promotion | Target notebook, pipeline and model bindings pass; production promotion is pending |
| Reporting semantic model | Passed: SQL and DAX reconciliation | Three business measures match the development Warehouse |
| Native monitoring data collection | Blocked by tenant setting | Agent work is deferred; no tenant setting changes |
| Full development daily pipeline | Passed | Preparation, checked Warehouse publication and report refresh complete in approximately 4 minutes 16 seconds |
| Full independent testing load | Passed | Fresh API baseline through the testing report completes in approximately 20 minutes 34 seconds |
| Rendered overview cards | Passed | The exported PDF displays 71,658, 8,976 and 6,560 beside their exact card titles |
| Report-only recovery | Passed | Cloud refresh completes in approximately 32 seconds; exit result confirms the Warehouse load is not repeated |
| Budget and billing rules | Passed: 7 focused cases | Actual/forecast boundaries, missing forecast, invalid amounts, named billing columns, credits and mixed currencies |
| Isolated budget test pipeline | Passed: 3 cloud cases | 84.99 percent succeeds; 85 percent actual and 85 percent forecast produce the exact named test failure, without messages |
| Native HTTP connection and output shape | Passed | `WebForPipeline` reads official public metadata; a following activity verifies the JSON root; temporary test resources are removed |
| Real billing persistence | Passed: authenticated API test | Fresh actual/forecast responses produce one Warehouse billing observation and a completed report refresh; financial amounts stay private |
| Native automated billing connection | Pending | Separate connection authorization and native pipeline integration remain separate from the manual API test |
| Outlook delivery test | Blocked: connection sign-in | The new test mailbox has no authorized project Outlook connection; no test email is sent |
| Production schedules | Not enabled | Production approval and remaining operational checks are required |

## Verified development publication

17 December 2026:

- Raw source: 22,481 building records and 194,296 violation records.
- Building dimension: 22,493 rows, including 12 approved, explicitly labelled official violation-address references.
- Quality review: 285 original relationship issues retained and marked resolved with source-backed addresses.
- Unsupported invented master details: zero.
- Unmatched building references after resolution: zero.
- Gold and Power BI: 71,658 open violations, 8,976 open class-C violations, and 6,560 affected buildings. All three measures match SQL.
- Full daily pipeline: completed, including report refresh, in approximately 4 minutes 16 seconds.
- Native dev-to-test promotion and target environment bindings: passed.
- Isolated publication tests: seven cases pass, covering inserts, duplicate-safe reruns, updates to old records, master-source priority, prevention of lower-priority overwrite, transaction rollback, and stale-checkpoint rejection.
- Remaining test fixture business rows: zero.

## Verified operational checks

17 December 2026:

- The real billing test uses authenticated Azure Cost Management responses, not demonstration amounts.
- The actual-cost response contains 17 daily rows; the month-end forecast contains 31 daily rows.
- The monitoring notebook records healthy project status with zero unresolved quality rows, persists the reported forecast and completes the report refresh.
- A separate SQL read confirms one billing observation with a reported forecast. The business counts remain 71,658 open violations and 8,976 open class-C violations.
- This test validates parsing, persistence and reporting. It does not prove an unattended billing connection or a scheduled run.
- The below-threshold cloud notebook returns `alert_condition=false` for 84.99 percent.
- Throwing the deliberate 85 percent failure inside Spark produces a generic session-cancellation reason. The corrected test pipeline verifies a successful 84.99 percent case and the exact named failures at 85 percent actual and forecast.
- No budget-test pipeline contains a message activity. No test changes an Azure budget or housing business records.
- Missing Outlook authorization blocks the test before submission. An earlier sender attempt fails on expired OAuth before sending; it is not automatically repeated.

Notification delivery, complete scheduled execution, the remaining report pages, production release and native agent diagnosis remain separate checks.

No example counts or planned tests represent executed processing results.
