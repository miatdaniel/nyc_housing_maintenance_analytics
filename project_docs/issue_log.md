# Issues and decisions

## decision_page_clarity

**Observation:** Rendered-value checks pass, but the building-detail page remains dominated by long legal descriptions. The observed-progress page offers little decision context, especially with only one production observation.

**Correction:** Separate property triage from the full findings register. Add explicit KPI cards, consistent severity colors, a top-eight urgent-street chart and a short ranked property queue. Replace the sparse continuous line with categorical columns for actual saved dates, a latest-severity view and a comparison-state card.

**Data safeguards:** Keep the single-date comparison blank numerically and label it **No comparison yet**. Suppress the model's blank severity member rather than displaying a fake category. Show explicit zero counts on selected-property cards where class C is absent.

**Validation:** Development, testing and production SQL/DAX checks cover whole-area, street and property selections, a real no-class-C building and the exact street ranking. A selected-property export displays 421 open records and 164 class-C records for one building; a different real property displays one open record and zero class-C records. Testing compares its two actual dates with a net change of -74. Production correctly displays its one baseline date and **No comparison yet**.

**Release safeguards:** The native reporting-only release verifies both destination bindings and refreshes the model without ingestion. The existing maintenance overview, entire operations report, daily pipeline and monitor pipeline remain definition-equivalent. Production schedules stay off.

**Status:** Resolved; all three environments and actual production screenshots are verified.

## report_connection_normalization

**Observation:** Reporting-only promotion succeeds, but a strict readback check rejects the destination connection string even though it contains the correct model identifier.

**Cause:** Power BI expands `semanticmodelid` into a complete connection string. A second check exposes PowerShell's dictionary-style assignment behavior on `DbConnectionStringBuilder`: assigning `ConnectionString` creates a key rather than parsing the string.

**Correction:** Use the explicit connection-string setter, then compare the parsed `semanticmodelid` exactly. Do not compare the whole normalized string or accept a substring match.

**Verification:** The actual normalized testing response resolves to its expected model, and a different model identifier is rejected.

**Status:** Resolved; the production reporting-only release and its explicit model/report binding checks pass.

## account_context

**Observation:** The default command-line accounts do not match the project accounts. Cached Microsoft credentials also return no matching capacity in Fabric.

**Correction:** Separate project-scoped Microsoft and GitHub sign-ins avoid changing existing work-account settings.

**Verification:** A fresh Fabric request identifies the supplied active capacity. The personal GitHub identity check passes.

**Status:** Resolved. Tokens and private account configuration remain outside the repository.

## initial_scope

**Evidence:** The public source contains approximately 11.5 million violation records across NYC. Staten Island contains 194,296 violations and 22,481 buildings at the initial count check.

**Decision:** The first release covers the complete Staten Island borough baseline, with incremental updates.

**Status:** Approved. The scope is a parameter rather than a hard-coded assumption in transformations.

## operation_response_host

**Observation:** Warehouse creation returns a long-running operation URL on a regional Fabric host.

**Correction:** The deployment helper uses the operation path on the canonical Fabric API origin instead of sending its token to an arbitrary returned origin.

**Verification:** A canonical operation request returns `Succeeded`. A setup rerun verifies the three named environments without duplicate stores.

**Status:** Resolved.

## report_display_units

**Observation:** The rendered overview shows `72K` although the underlying measure is exactly 71,658. An earlier whole-page text check also finds 71,658 in the table total, which does not prove that the card itself is correct.

**Cause:** Visual display units apply after the measure's numeric format. The automatic setting scales the card independently of its `#,0` format.

**Correction:** Set the card's units to None, use plain-English visual field aliases, and check each card's title and exact adjacent value in the rendered export.

**Why:** A manager should see the exact count, and a table total must not substitute for checking the intended visual.

**Reference:** [Power BI display units](https://learn.microsoft.com/en-us/power-bi/create-reports/power-bi-display-units).

**Verification:** The exported PDF displays the three exact business values beside their intended card titles. An older PNG with rounded units is not used as verification.

**Status:** Resolved and rendered verification passed.

## reference_data_release

**Observation:** Fabric deployment moves Warehouse definitions, not the four source-class lookup rows.

**Correction:** An explicit versioned reference-data step maintains those four labels after deployment. Gold also checks the class relationship before committing.

**Why:** A schema-only release must not leave the target model without its reference labels.

**Verification:** The isolated SQL fixture suite runs successfully with the target reference data; no fixture business records remain afterward.

**Status:** Verified in testing.

## lakehouse_endpoint_names

**Observation:** A Lakehouse and its generated SQL analytics endpoint share a display name.

**Correction:** Resource lookup matches both the item type and display name.

**Verification:** Setup reruns complete without treating generated endpoints as duplicate Lakehouses.

**Status:** Resolved.

## warehouse_transaction_setting

**Observation:** Fabric Warehouse rejects `SET XACT_ABORT`.

**Correction:** The publication procedure uses its explicit `TRY`/`CATCH`, rollback, and rethrow path without the unsupported setting.

**Verification:** The corrected procedure deploys successfully. The isolated SQL runtime suite verifies rollback without advancing the checkpoint.

**Status:** Resolved and runtime rollback verified.

## native_agent_data_collection

**Observation:** The native monitoring item is created, but the enable operation returns `WSMDataCollectionDisabledByTenantAdmin`.

**Cause:** The Fabric tenant's `Allow monitoring data collection` setting is off.

**Response:** A Development-only investigation side test is approved on 18 December 2026. Activation again returns the tenant-policy error. A temporary change to the single monitoring setting is separately approved, but the current API sign-in lacks the admin scope and the user cannot change that setting in the portal. No tenant setting or role is changed; collection remains disabled.

**Impact:** The monitoring item is not proof of active telemetry or working agent diagnosis. Normal project load/checkpoint records remain part of the application.

**Status:** Blocked pending an existing Fabric tenant administrator. No controlled failure or agent investigation is executed, and the side test is not marked as passed. Production, schedules and the existing data flow remain unchanged.

## verified_building_reference_gap

**Observation:** The first complete download contains 22,481 building records and 194,296 violation records. The Silver relationship gate finds 285 violations referencing 12 building IDs absent from the building dataset. Of those violations, 56 are recorded open.

**Evidence:** The building API returns no records for the exact 12 IDs, even without the borough filter. Grouping the official violation addresses by those IDs returns one consistent address for each.

**Approved correction:** Use those verified official violation addresses for referenced building members. Keep missing building classification, unit count, and building-record status unknown. Record `building_record_source` explicitly rather than claiming the master dataset contains those records.

**Quality history:** Keep the original rejected relationship records with their review/resolution information. No violation disappears to make the relationship check pass.

**Recovery:** Reuse the retained complete baseline, check its source counts within the retained timestamp boundary, and record a new replay run. The first run does not advance the Warehouse checkpoint.

**Verification:** Retained-baseline replay completes without another full download. Silver has 22,493 referenced buildings, zero unmatched violations, and no invented master details. Gold and Power BI reconcile.

**Status:** Resolved under the approved source-provenance rule.

## baseline_page_performance

**Observation:** The initial baseline download and checks run for approximately 23 minutes before the relationship gate stops publication.

**Change:** Normal extraction uses ordered business-key continuation instead of repeatedly skipping increasingly large offsets. Raw baseline replay avoids downloading the retained records again.

**Verification:** The retained replay completes in approximately two minutes. The independent test environment's complete fresh load and report refresh take approximately 20 minutes 34 seconds.

**Status:** Replay and complete testing load verified. These different operations are not presented as a like-for-like performance comparison.

## warehouse_metadata_function

**Observation:** Fabric Warehouse rejects `COL_LENGTH`.

**Correction:** The schema migration checks the supported `sys.columns` catalog and uses the supported nullable-column addition.

**Verification:** Schema and publication procedure deploy successfully after the correction.

**Status:** Resolved.

## notebook_parameter_shape

**Observation:** A report-only test fails before notebook execution with `NotebookBadWebRequest`. Trying to fetch its execution snapshot then returns `ItemNotFound`, obscuring the original cause.

**Cause:** Notebook API parameters require separate `type` and `value` fields. Plain string values do not form a valid execution request.

**Correction:** Validate parameter objects before submission. Persist and report the generic failed-job reason before trying to read an execution snapshot.

**Verification:** Malformed input is rejected before submission. The corrected report-only cloud run completes in approximately 32 seconds and confirms that no Warehouse load repeats.

**Status:** Resolved.

## billing_authentication

**Observation:** Azure Management token acquisition in the monitoring notebook times out. The same project account can read real costs and forecasts through authenticated Azure API requests.

**Evidence:** NotebookUtils documents Storage, Power BI, Key Vault and Kusto audience keys; ARM is not listed. A working SQL resource token is not proof of ARM support.

**Correction:** Keep connector authentication outside notebook code. Authenticated pipeline responses supply billing data; the notebook validates, retains and publishes those responses without receiving connector tokens.

**Verification:** A clearly identified manual API test persists real actual/forecast data and refreshes reporting. Native connector integration and unattended execution still need verification.

**Status:** Parsing and reporting verified; automatic connection setup pending.

## independent_health_release

**Observation:** The monitoring publisher and release helper require billing authorization even though pipeline freshness and quality checks use only Fabric data.

**Correction:** Select an explicit health-only deployment when no billing connection is configured. Keep optional billing mode and its strict connection validation separate. Return health conditions to a named pipeline failure activity instead of deliberately failing the Spark session.

**Why:** An optional financial integration must not block independent operational checks or the core release. Missing billing data must not become invented zero costs.

**Validation:** Nine focused monitoring cases pass, including the 03:00 UTC freshness boundary, failed/running jobs, missing publication and pending quality records. On 18 December, the native pipeline exposes the exact stale-load error before the daily refresh and completes successfully afterward.

**Status:** Resolved and cloud recovery verified. Billing automation remains a separate optional gate.

## deliberate_budget_test_failure

**Observation:** Raising a test-only threshold exception inside Spark produces a generic cancelled-session job reason.

**Correction:** The notebook returns the exact labelled condition. An isolated test pipeline uses a named Fail activity when that condition is true.

**Why:** A deliberate operational test must expose its own reason rather than resemble a Spark engine fault.

**Verification:** The native test pipeline succeeds below the boundary and produces `EXPECTED_BUDGET_TEST_THRESHOLD` for both actual and forecast values exactly at 85 percent. No messages are sent.

**Status:** Resolved and complete pipeline tests passed.

## native_http_connection_kind

**Observation:** A `Web` connection triggers a missing-dataset-settings error. A `RestService` connection is rejected by the Web activity.

**Cause:** The supported connection catalog distinguishes the pipeline HTTP connector, `WebForPipeline`, from similarly named connectors. Display-name inference is not a reliable binding rule.

**Correction:** Select `WebForPipeline.Contents` from the actual supported-connection metadata. Validate its owner, project name and Azure Management HTTPS root before publishing billing.

**Verification:** An anonymous temporary pipeline reads official NYC metadata through `WebForPipeline`. A following activity checks the dataset identifier at the JSON root. The pipeline and all temporary connections are removed after success.

**Status:** Native connector and response shape verified. The real billing connection still requires its own saved authorization.
