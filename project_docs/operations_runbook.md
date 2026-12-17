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
