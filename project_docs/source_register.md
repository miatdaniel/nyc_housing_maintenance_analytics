# Source register

Review date: 17 December 2026.

| Source | Official dataset | Scope and key |
| --- | --- | --- |
| HPD buildings | [kj4p-ruqc](https://data.cityofnewyork.us/d/kj4p-ruqc) | Staten Island, `boroid=5`; `buildingid` identifies a building |
| HPD violations | [wvxf-dwi5](https://data.cityofnewyork.us/d/wvxf-dwi5) | Staten Island, `boroid=5`; `violationid` identifies a violation |

The dataset metadata provides field descriptions and types. API tests confirm that the datasets expose `:updated_at` and accept ordered timestamp filters.

The initial count check returns 22,481 buildings and 194,296 violations. These are source observations at the review time, not hard-coded acceptance totals for future runs.

## Use and limitations

Attribute the data to NYC HPD and link to the official datasets. The project is independent and does not imply agency endorsement.

[NYC Open Data terms](https://data.cityofnewyork.us/stories/s/Terms-of-Use/k9k7-3cje) and linked agency terms apply. The source is informational and can change, correct, replace, or remove records. Public access does not imply a particular Creative Commons licence or guaranteed fitness.

The endpoint serves selected published fields without a source account. Request limits and availability still apply. The project uses bounded requests and retries rather than attempting to bypass source restrictions.

Apartment identifiers, owner names, and contact details are outside the selected field list. The code repository does not contain downloaded records.

## Dates and statuses

- `:updated_at` identifies a source-row update. It is not the inspection date or the date a physical repair occurs.
- Business calendar fields remain dates. The project does not assume that a timezone-free inspection date represents midnight UTC.
- `violationstatus` explicitly describes `Open` and `Close`; the normalized values are `open` and `closed`.
- Source classes A, B, and C represent increasing hazard categories. Class I remains visible and unranked until its meaning has an explicit supported definition.
- [HPD violation guidance](https://www.nyc.gov/site/hpd/services-and-information/clear-violations.page) describes A as non-hazardous, B as hazardous, and C as immediately hazardous.

## Pagination and corrections

Use explicit ordering when reading pages. Check source count and dataset revision before accepting the extraction.

A full replacement can update every row timestamp. The incremental filter is not a deletion feed. Retained original responses support investigation and replay; the project does not depend on the source retaining earlier versions.

References: [Socrata system fields](https://dev.socrata.com/docs/system-fields), [explicit ordering](https://dev.socrata.com/docs/queries/order).
