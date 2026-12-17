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
| Native release stages | Passed: configuration | Development, testing and production workspaces are assigned; content promotion is not yet tested |
| Reporting semantic model | Created; queries pending | Direct Lake model points to the environment's Gold Warehouse |
| Native monitoring data collection | Blocked by tenant setting | Agent work is deferred; no tenant setting changes |
| Full extraction, publication, reports and schedule | In progress / not run | Each receives its own evidence before completion |

No example counts or planned tests represent executed processing results.
