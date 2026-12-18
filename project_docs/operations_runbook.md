# Operations and recovery

Status: production loading, integrity, health and reporting are validated. The approved release-only mode leaves all production schedules off. Enabling recurring execution requires a new explicit decision.

## Normal operation

The intended recurring trigger starts at 02:00 UTC each day. The pipeline waits for preparation to succeed before publication. Report refresh follows the checked Warehouse publication.

Development and test have no standing schedules. A bounded testing proof uses one UTC time slot and removes that exact schedule afterward. Run only one business publication per environment at a time; each environment has its own staging and control data.

## Resume after a capacity pause

1. Resume the intended Fabric capacity.
2. Confirm that no previous project job is active.
3. Run the daily pipeline and verify its checked publication and report refresh.
4. Run independent monitoring and review its latest health observation.

Do not assume missed schedules replay automatically. The source checkpoint retrieves changes since the last committed load; it does not invent daily observations for dates when the project does not run. Existing Azure VMs are not dependencies of this implementation.

## Manual production operation

The approved release-only mode leaves schedules off. Run the business load first, then its independent check:

```powershell
.\deployment\run_pipeline.ps1 -SubscriptionId $subscription -StatePath $statePath -Environment prod -Kind daily
.\deployment\run_pipeline.ps1 -SubscriptionId $subscription -StatePath $statePath -Environment prod -Kind monitor
```

Set the subscription, state path and project-specific Azure CLI configuration from private runtime settings. Do not copy their real values or sign-in cache into the portfolio repository.

The daily command waits for the real cloud outcome, including report refresh. The monitor independently checks the committed publication and quality-review state. A successful command is not permission to enable a schedule.

## Release controls

Use the native release helper to promote checked definitions from development to testing. Verify the environment bindings, data checks, reporting and scheduled testing proof before requesting production approval.

Production promotion requires the explicit `-ApproveProduction` switch. Definitions and reference labels move through the release; housing facts and raw responses do not. Production establishes its own checked baseline and observations.

Releasing a definition does not change schedules. Keep the approved release mode visible in the handover, and configure recurring execution separately only after explicit approval.

### Preparation changes

Keep the current production definition before replacing a preparation notebook. Check a candidate against the same retained raw files with [the preparation comparison notebook](../project_tests/notebook_preparation_checks.py). It compares accepted schemas, every field, change fingerprints and rejected originals/reasons; only execution-time rejection timestamps are excluded.

The comparison is read-only. Follow it with the normal rule tests and real development/testing pipelines, including a repeated run, integrity checks, reporting reconciliation and independent monitoring.

Run publication fixtures only in a separate empty Warehouse. The fixture script refuses a populated business Warehouse; never clear project tables to make that check run.

Do not promote a candidate merely because its syntax or row counts match. A release must retain the recorded values, source-reference priority, rejection history and successful-checkpoint behavior.

### Reporting-only updates

Use the release helper's `-ReportingOnly` switch for business-report and measure changes. It saves the existing target report/model definitions privately, promotes only those two items, rebinds them to the destination Warehouse and checks both bindings. Production still requires explicit approval.

Run the publication notebook in `refresh_only` mode afterward; do not repeat ingestion for a visual change. Run [the decision-page checks](../project_tests/test_report_decisions.ps1) to reconcile the all-area, selected-street and selected-property cards, a real zero-class-C property, the top-eight street ranking and the latest actual observation comparison.

Inspect both unfiltered and property-filtered exports. A PDF that merely opens is not proof of readable labels, useful visual hierarchy or correct filter behavior. The export helper accepts `-FilterExpression` using the supported Power BI URL-filter syntax.

## Failed source or quality check

1. Open the failed activity and inspect its explicit error.
2. Locate the run's source files and any entries in `data_quality_rejected_rows`.
3. Identify the source issue or processing defect using the recorded evidence.
4. Correct the cause and run the relevant test.
5. Reprocess the accepted source window or retained batch.
6. Confirm reconciled totals and the final publication status.

Do not delete bad rows to make totals look correct. Do not move the load checkpoint after a failure.

## Silver completes but Gold fails

Use the retained accepted batch and manifest. The Warehouse checkpoint still identifies the last committed load, so a fresh extraction includes any uncommitted changes again.

A Silver update alone does not imply a successful business publication.

## Warehouse completes but the report fails

Retry the report publication after resolving its connection or model error. Do not assume the committed Warehouse transaction rolls back because of a later report failure.

## Source replacement or disappearance

Compare source counts, revision markers, and original records. An unusually large change window can represent a full replacement.

Absence from a delta is not a confirmed deletion or a repair. Keep that limitation visible and agree any full reconciliation before adding an additional large refresh.

## Retention and rebuild

Keep the initial baseline and daily raw changes for the project lifetime. A known-good code version and retained data serve different recovery roles.

Rebuild into controlled candidate tables, run checks, and reconcile before replacing business outputs. Do not describe a rollback or rebuild as tested until the test evidence exists.

## Alerts and agent

Standard failure alerts and the clearly labelled 85% demonstration remain separate from AI diagnosis and actual billing.

The native pipeline monitoring agent, if supported and approved, recommends next checks. It does not repair records, bypass gates, or change deployments automatically.

### Native scheduled-run alerts

Use the pipeline scheduler's built-in failure notifications for the production daily and independent monitoring jobs. These alerts need no messaging activity or saved sender connection.

Configure approved recipients in Fabric's scheduler or Monitor hub when enabling production schedules. Keep recipient details out of source control. Native failure notifications apply to scheduled runs, not manual runs; verify a controlled scheduled failure and receipt before marking delivery complete.

The current release has no enabled production schedule or configured delivery proof. Pipeline failure records and operational report status remain visible separately. Do not describe the tested failure condition as a delivered alert.

Reference: [Fabric job alerts](https://learn.microsoft.com/en-us/fabric/admin/monitoring-hub-alerts).

### Prove native scheduling in testing

Run [the scheduled pipeline check](../project_tests/test_scheduled_pipeline.ps1) after the testing release. It refuses to run beside an active publication or another enabled schedule, creates a short-lived UTC schedule, and accepts only a new job whose native `invokeType` is `Scheduled`.

The check records the actual cloud outcome privately and removes only the schedule it creates. A manual pipeline run, or merely creating a schedule, is not scheduling proof. The final result is valid only when both the run succeeds and schedule cleanup is confirmed.

### Check budget conditions without notifications

Run the focused monitoring-rule cases with:

```powershell
python -m unittest discover -s .\project_tests -p test_monitor_rules.py -v
```

`pipeline_housing_budget_test` keeps demonstration values separate from business records and real spending. The notebook returns the condition and refreshes the labelled test report; a named pipeline activity creates the expected threshold failure. This test pipeline contains no message activity and does not change an Azure budget.

Real capacity billing is separate. It includes other workloads on the supplied capacity and must not be labelled as the exact housing project's cost. A monthly real-budget limit and recurring notification policy require explicit configuration before production operation.

### Independent health and optional billing

The standard monitoring deployment uses health-only mode. It needs no new connection and reports a named pipeline failure when daily publication is late, unsuccessful or has unresolved quality records. Before 03:00 UTC the previous day's publication is valid; from 03:00 UTC the check requires a publication since 02:00 UTC that day.

The quality review table must exist; a missing table is not interpreted as zero unresolved rows. The notebook records and refreshes the observation before the pipeline evaluates its failure condition.

For optional automatic costs, create a separate connection from a Fabric **Web activity** and name it `connection_housing_billing`. Use `https://management.azure.com/` as the base URL and audience, and sign in with the approved project Azure account. No new user or role is required for this user-authorized route.

The REST API connection kind is `WebForPipeline`; the Power Query `Web` connection and REST Copy connector are not interchangeable with it. Keep existing connections unchanged.

Supply the saved connection ID to the monitoring publisher to select billing mode. The publisher checks the connector kind, ownership, name and HTTPS endpoint before binding it. An invalid selected connection fails publication; it does not fall back to health-only mode. Never pass the connector token to notebook code.

The independent pipeline retrieves actual costs and forecasts before running the monitor. Even when a billing Web activity fails, the monitor records and refreshes daily-pipeline health before reporting the missing billing response explicitly. It does not replace missing costs with zero.

Billing authorization does not block the core data or health-monitoring release. Previously retrieved costs remain dated observations, not proof of a fresh billing load. The full automatic billing route and 03:00 UTC schedule still require their own verified run; the manual real-API test does not substitute for that check.

Production does not inherit development billing observations or budget-test rows. Until separately configured, those production pages have no observation to display; blank values are not zero costs. Business records and monitoring use production's own checked data.
