# Operations and recovery

Status: implementation in progress. Do not enable a production schedule before the documented checks and release approval.

## Normal operation

The intended recurring trigger starts at 02:00 UTC each day. The pipeline waits for preparation to succeed before publication. Report refresh follows the checked Warehouse publication.

Development and test schedules remain disabled. Run only one business publication per environment at a time; each environment has its own staging and control data.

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

### Authorize the single Outlook test

1. Open `housing_maintenance_dev` in Fabric and open `pipeline_housing_notifications`.
2. Open the `send_project_notification` activity inside `require_send_approval`.
3. In its connection settings, create a **new** Microsoft Outlook connection named `connection_housing_outlook`.
4. Sign in with the separately approved mailbox account and save only that new connection. Do not change an existing connection or the current Fabric sign-in.
5. Record the new connection ID in private runtime settings. Do not place an address, token or password in this repository.
6. Publish the notification pipeline against that exact connection and run the one-time sender test only after explicit approval.
7. Confirm receipt before considering delivery verified. A successful sender job alone is not inbox confirmation.

The API test checks the selected sender and pipeline binding before submission. Its private send state prevents automatic repeats, including after an uncertain outcome. Routine and production notifications remain disabled until separately approved.

### Check budget conditions without notifications

Run the seven focused monitoring-rule cases with:

```powershell
python -m unittest discover -s .\project_tests -p test_monitor_rules.py -v
```

`pipeline_housing_budget_test` keeps demonstration values separate from business records and real spending. The notebook returns the condition and refreshes the labelled test report; a named pipeline activity creates the expected threshold failure. This test pipeline contains no message activity and does not change an Azure budget.

Real capacity billing is separate. It includes other workloads on the supplied capacity and must not be labelled as the exact housing project's cost. A monthly real-budget limit and recurring notification policy require explicit configuration before production operation.

### Authorize independent billing

Create a separate connection from a Fabric **Web activity** and name it `connection_housing_billing`. Use `https://management.azure.com/` as the base URL and audience, and sign in with the approved project Azure account. No new user or role is required for this user-authorized route.

The REST API connection kind is `WebForPipeline`; the Power Query `Web` connection and REST Copy connector are not interchangeable with it. Keep existing connections unchanged.

Supply the saved connection ID to the monitoring publisher. The publisher checks the connector kind, ownership, name and HTTPS endpoint before binding it. Never pass the connector token to notebook code.

The independent pipeline retrieves actual costs and forecasts before running the monitor. Even when a billing Web activity fails, the monitor records and refreshes daily-pipeline health before reporting the missing billing response explicitly. It does not replace missing costs with zero.

The full automatic route and 03:00 UTC schedule still require their own verified run; the manual real-API test does not substitute for that check.
