# Issues and decisions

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

## lakehouse_endpoint_names

**Observation:** A Lakehouse and its generated SQL analytics endpoint share a display name.

**Correction:** Resource lookup matches both the item type and display name.

**Verification:** Setup reruns complete without treating generated endpoints as duplicate Lakehouses.

**Status:** Resolved.

## warehouse_transaction_setting

**Observation:** Fabric Warehouse rejects `SET XACT_ABORT`.

**Correction:** The publication procedure uses its explicit `TRY`/`CATCH`, rollback, and rethrow path without the unsupported setting.

**Verification:** The corrected procedure deploys successfully. Transaction rollback behavior still requires its runtime test.

**Status:** Syntax/deployment resolved; runtime transaction verification pending.

## native_agent_data_collection

**Observation:** The native monitoring item is created, but the enable operation returns `WSMDataCollectionDisabledByTenantAdmin`.

**Cause:** The Fabric tenant's `Allow monitoring data collection` setting is off.

**Response:** No tenant policy changes or bypass is attempted. The user defers native agent setup until the data project is ready.

**Impact:** The monitoring item is not proof of active telemetry or working agent diagnosis. Normal project load/checkpoint records remain part of the application.

**Status:** Pending administrator decision at the final agent stage.
