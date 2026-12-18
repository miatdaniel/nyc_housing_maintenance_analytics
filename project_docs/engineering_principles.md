# Engineering and governance

The project follows clear, testable controls rather than treating a document as proof of implementation.

| Principle | Control |
| --- | --- |
| Traceable sources | Official dataset links, source keys, UTC update times, run manifests, and original response files |
| Explicit grain | Documented record keys and balance dates prevent duplicate counts |
| Checked layers | Bronze completeness checks, Silver record checks, and Gold transaction checks |
| Honest rejection | Original rejected rows and reasons remain available for review |
| Repeatability | Business-key updates and repeatable daily observations avoid duplicate facts |
| Safe progress | The Warehouse checkpoint moves with a successful transaction, not at download time |
| Clear failures | Invalid responses and required-data failures stop publication instead of returning empty success |
| Recovery | Retained baseline and daily change files support replay; Git is not a data backup |
| Minimum access | Project-scoped permissions and supported identity-based connections |
| Public-repository safety | No credentials, private deployment state, operational datasets, or sensitive outputs |
| Alert privacy | Native alert recipients stay in private service settings, never project documentation, public code, examples, or screenshots |
| Clear business definitions | Source classes and recorded statuses retain their documented meaning |
| Governed changes | Development/test checks and reviewed Fabric releases |

Original source files remain available for the project's lifetime. Rejected-record and operational-log retention require an explicit policy before automated cleanup; the project does not silently delete evidence.

Fabric lineage covers supported item relationships. The architecture and notebook notes explain connections that the service does not capture.

Capacity billing is private operational data. Public portfolio previews exclude the spending page. Financial rendering checks use the validator's private mode so report text and expected amounts do not enter command output. No report access is granted to other people without reviewing source permissions and the operational data in the shared model.

Native failure alerts apply to scheduled production runs. Development and test runs do not send routine messages. A tested alert condition is not proof of notification delivery.

## Writing convention

Descriptions use present tense and active voice: "The pipeline checks the source count." Procedures use direct actions: "Run the validation notebook."

Each notebook starts with purpose, inputs and outputs, explains its main steps in Markdown, and displays actual results. Native item descriptions explain purpose in one or two sentences.

Test and issue records distinguish observations, expected outcomes, corrections, and pending work. They do not switch between personal "I" and "we" narratives.

References: [Microsoft writing guidance](https://learn.microsoft.com/en-us/style-guide/grammar/verbs), [Fabric lineage](https://learn.microsoft.com/en-us/fabric/governance/lineage), [workspace roles](https://learn.microsoft.com/en-us/fabric/fundamentals/roles-workspaces).
