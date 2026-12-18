# Test results

Status: core development, testing and production validation passes. Production is approved for manual operation only; schedules and deferred features are identified separately.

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
| Native release stages | Passed: dev to test to production | Notebook, pipeline, Lakehouse, Warehouse and reporting bindings pass in each target |
| Complete operational release | Passed: 11 dev-to-test items | Health monitoring, all notebook attachments and both pipelines' environment bindings pass |
| Native scheduled execution | Passed in testing | A new run reports `invokeType=Scheduled` and completes in approximately 5 minutes 3 seconds; its exact temporary UTC schedule is removed |
| Reporting semantic model | Passed: SQL and DAX reconciliation | Three business measures match the development Warehouse |
| Native monitoring data collection | Blocked by tenant setting | Agent work is deferred; no tenant setting changes |
| Native agent investigation side test | Blocked before execution | On 18 December, approved Development activation is rejected by tenant policy; the current admin API scope and portal access cannot change that policy. Collection stays off and no agent diagnosis is claimed |
| Full development daily pipeline | Passed | Preparation, checked Warehouse publication and report refresh complete in approximately 4 minutes 16 seconds |
| Full independent testing load | Passed | Fresh API baseline through the testing report completes in approximately 20 minutes 34 seconds |
| Rendered production overview cards | Passed | The exported PDF displays 71,584, 8,959 and 6,562 beside their exact card titles; SQL and DAX match |
| Complete report rendering | Passed: all 8 current pages | Overview, redesigned building detail/progress, separate findings register, load health, independent checks, private recorded billing and labelled budget tests render |
| Report-only recovery | Passed | Cloud refresh completes in approximately 32 seconds; exit result confirms the Warehouse load is not repeated |
| Monitoring rules | Passed: 9 focused cases | Budget/forecast boundaries, invalid inputs, billing currencies/credits, the 03:00 UTC freshness boundary and failed/incomplete publications |
| Independent health-only deployment | Passed: stale-load and recovery runs | A stale publication produces `HOUSING_HEALTH_CHECK_FAILED`; today's incremental load and subsequent independent check complete |
| Isolated budget test pipeline | Passed: 3 cloud cases | 84.99 percent succeeds; 85 percent actual and 85 percent forecast produce the exact named test failure, without messages |
| Native HTTP connection and output shape | Passed | `WebForPipeline` reads official public metadata; a following activity verifies the JSON root; temporary test resources are removed |
| Real billing persistence | Passed: authenticated API test | Fresh actual/forecast responses produce one Warehouse billing observation and a completed report refresh; financial amounts stay private |
| Native automated billing connection | Pending | Separate connection authorization and native pipeline integration remain separate from the manual API test |
| Native scheduled-run alert delivery | Not configured | A tested failure is not delivery proof; configure and verify delivery only with separately approved schedules |
| Production schedules | Intentionally off | Release-only approval; all three production notebooks and both pipelines have zero enabled schedules |
| Independent production baseline | Passed | Production loads its own official source records; full daily pipeline completes in approximately 10 minutes 55 seconds |
| Production integrity and health | Passed | Gold integrity checks pass; independent monitoring completes and the rendered report shows healthy with zero pending quality records |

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

These checks do not prove native notification delivery, unattended billing or agent diagnosis. Later sections record the separately executed release, rendering and scheduler checks.

No example counts or planned tests represent executed processing results.

## Restart and incremental recovery

18 December 2026:

- The existing F2 capacity is active after the planned pause. No VM is required by these Fabric pipelines.
- Before a new publication, the independent monitor identifies yesterday's load as stale and exposes the exact `HOUSING_HEALTH_CHECK_FAILED` code.
- The daily incremental pipeline completes in approximately 4 minutes 6 seconds. It keeps existing records and source checkpoints rather than downloading a new baseline.
- The refreshed Warehouse contains 194,362 violations, including 71,584 recorded open violations and 8,959 open class-C violations across 6,562 affected buildings.
- Observed backlog history contains two dates. A source-record status change is not presented as evidence of a physical repair.
- The independent monitor then completes in approximately 1 minute 16 seconds with current publication and zero unresolved quality records.
- Building-detail, observed-history and load-health report pages render through the export API. The detail page is refined to identify the street as well as the house number.
- The refreshed overview's exact displayed cards reconcile with SQL: 71,584 open violations, 8,959 open class-C violations and 6,562 affected buildings.
- The health page displays `healthy` and zero records awaiting review, while retaining the earlier stale observation as `needs_attention`.
- A displayed detail record's house number, street, violation identifier, class, status and inspection date match a direct SQL join.
- SQL and Power BI agree on the observed backlog for each of the two recorded dates, not just the current total.
- All seven report pages render. Private billing card values match the recorded SQL observation without printing financial amounts; the labelled test cards match their separate test table.
- Pylance is unavailable in the current editor connection. Standard-library parsing and nine focused runtime rule cases pass; no Pylance result is claimed.

## Complete testing release and scheduler proof

18 December 2026:

- Native promotion deploys the complete 11-item operational release from development to testing.
- The release helper verifies the intended notebook IDs, Lakehouse attachments, Warehouse, model and monitored daily-pipeline bindings. Optional billing credentials do not block these checks.
- The one-time testing schedule starts a real pipeline job at 07:57:02 UTC, against its 07:57 UTC slot. The service reports `invokeType=Scheduled`, not a manual run.
- The scheduled pipeline completes at 08:02:05 UTC, including checked Warehouse publication and report refresh.
- The proof removes its exact temporary schedule and confirms cleanup. No production schedule is created.
- The testing independent health pipeline completes, and the model displays `healthy`.
- Testing SQL and reporting reconcile: 194,362 total violations, 71,584 open violations, 8,959 open class-C violations and 6,562 affected buildings.
- Current Gold integrity checks pass in both development and testing: identifiers, references, provenance, daily balances and the two source checkpoints.

## Validated production release

18 December 2026:

- The user approves production promotion and validation only, with schedules off.
- Native test-to-production promotion and all environment bindings pass.
- Production downloads its own official source baseline and completes the full daily pipeline from 08:19:45 to 08:30:39 UTC, including checked Warehouse publication and report refresh.
- Gold contains 194,362 violations, including 71,584 open violations and 8,959 open class-C violations across 6,562 affected buildings.
- Current Gold integrity checks pass. Production's observed history starts with its own 18 December baseline; development and testing facts are not copied.
- Independent production monitoring completes from 08:31:09 to 08:33:10 UTC.
- Production SQL, DAX and the exact rendered overview cards reconcile. The rendered health page displays `healthy` and zero quality records awaiting review.
- All three production notebooks and both production pipelines have zero enabled schedules.
- Optional billing automation, native notification delivery and the deferred agent are not part of this verified manual operating mode.

## Decision-page visual redesign

18 December 2026:

- The earlier page-value checks do not substitute for visual clarity. The text-heavy building page becomes a severity/priority dashboard; the full official text moves to a separate findings register.
- Three selected scopes reconcile with SQL in development, testing and production: the covered area, one street and one property. Property cards explicitly show zero where no class-C records exist.
- The eight urgent-street names, counts and order match an independent SQL aggregation. The chart uses official street spellings without silently merging similar names.
- For the selected property at 185 Park Hill Avenue, the exported page shows 421 open records, 164 class-C records and one building with class-C records.
- A different real property's filtered export shows one open record, zero class-C records and zero class-C buildings, not blank urgency cards.
- The two actual development/testing dates compare 71,658 with 71,584 open records: a net recorded change of -74, not a claim that 74 repairs occur.
- Production has one real observation. Its new progress page displays 71,584 latest open records, 8,959 latest class-C records, one saved date and **No comparison yet**. No earlier balances or zero-change comparison are fabricated.
- Exported production pages are visually inspected for readable, untruncated severity labels, consistent colors, exact KPI values and dated categorical columns. The model's blank severity member is not presented as a real category.
- The full findings register renders and retains the original descriptions and identifiers.
- Native reporting-only promotion moves just the model and business report. The maintenance overview, entire operations report and both pipeline definitions remain equivalent before/after, and all production schedules remain off.
- Target report/model definitions are retained privately before promotion. Source and previews contain no private connection state, contacts or financial amounts.

## Preparation candidate verification

18 December 2026:

- The preparation code separates building and violation transformations and saves each source batch in its own numbered step. The input parameters, output fields, review-record format and publication manifest remain compatible.
- Pylance and standard-library syntax checks pass.
- The candidate and preserved implementation process the same 22,481 retained buildings and 194,296 retained violations. Every accepted value, field order, type, nullability and business fingerprint matches.
- Empty batches, 12 retained official reference addresses and 31 isolated fixture records also match. Fixtures cover invalid identifiers, duplicate and missing identifiers, classes/statuses, supplied dates, unit counts and UTF-8 description boundaries.
- Rejected original payloads, identifiers, reasons and review states match. Execution-time `rejected_at` values are intentionally excluded from equality checks.
- The HTTP request functions, source schema function, Silver merge rules and bounded page-loop body remain unchanged.
- The normal five rule cases pass through the published candidate notebook in both Development and Test.
- Both environments complete two real daily pipeline runs, including Warehouse publication and report refresh. Current integrity checks pass after each of the four runs.
- Both independent monitoring pipelines complete. Their current SQL/reporting values, real-date comparisons, filtered property figures and top-eight street ranks reconcile.
- The seven publication cases pass in a separate empty temporary Warehouse, including insertion, identical publication rerun, old-record updates, reference/master priority, rollback and stale-checkpoint rejection. The exact temporary Warehouse is removed afterward.
- Before release approval, Production's preparation source, Lakehouse bindings, business publication and disabled schedules remain unchanged.

## Preparation production release

18 December 2026:

- The user approves only the preparation notebook promotion and one controlled production load and health check.
- Native promotion selects that notebook alone; its production Lakehouse bindings are reapplied. The deployed code matches the exact tested candidate.
- The production daily pipeline completes from 11:37:05 to 11:42:26 UTC. Integrity checks pass, and the report refresh completes.
- Independent production monitoring completes from 11:43:27 to 11:44:59 UTC.
- Production SQL and report decisions reconcile: 71,584 open violations, 8,959 immediately hazardous records, correct property filters and street ranking, and one real observation date.
- The publication notebook, monitoring notebook, both pipeline definitions, semantic-model definition and both report definitions remain unchanged.
- All production schedules remain off. The prior notebook definitions are retained privately for recovery.
