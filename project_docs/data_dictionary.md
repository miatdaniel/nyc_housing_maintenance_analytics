# Data dictionary

## Silver records

`silver_building` has one accepted record per Building ID. `silver_violation` has one accepted record per Violation ID.

| Field | Meaning |
| --- | --- |
| `building_id` | Official HPD building identifier |
| `violation_id` | Official HPD violation identifier |
| `borough` | Published borough name |
| `house_number`, `street_name`, `postal_code` | Published building address components |
| `building_type` | Published building classification |
| `residential_units` | Published class-A apartment count; not an invented occupancy measure |
| `source_record_status` | Published building-record status |
| `building_record_source` | `building dataset` or `violation dataset`; the second identifies a verified address reference whose master building details remain unknown |
| `source_class` | Published violation class; I is not assigned an invented hazard rank |
| `record_status` | `open` or `closed`, mapped from the dedicated source status field |
| `inspection_date` | Date the source records the observed violation |
| `status_date` | Date the source records the current status taking effect |
| `original_deadline` | Original published correction date; not a calculated legal deadline |
| `order_code` | Published violation-condition reference |
| `violation_description` | Published finding text |
| `source_updated_at` | Source update timestamp for the stored source version |
| `row_hash` | Comparison value for the normalized business fields |

## Gold tables

| Table | Grain |
| --- | --- |
| `dimension_building` | One accepted building |
| `dimension_violation_class` | One source class and its reporting description |
| `fact_violation` | One violation's current accepted state |
| `fact_backlog_day` | One building, source class, and successful observation date |
| `load_checkpoint` | One source dataset's last committed update position |
| `load_history` | One committed publication run |
| `alert_test_values` | One clearly labelled demonstration observation, not real spending |

`fact_backlog_day.open_count` is a balance at an observation date. Do not sum several observation dates and call that the number of open violations.

## Rejected records

`data_quality_rejected_rows` stores the run, source, record key where valid, original selected record values, failure reason, rejection time, and review status.

Null in an optional field means unknown. A malformed supplied value differs from a legitimately missing value.

The approved reference rule keeps exact building IDs from real violation records when the building master lacks them. It accepts an address only when the official violation source supplies one consistent address and its reference count reconciles. It does not invent missing building details.

## Reporting views

- `view_building_priority` counts open findings and highlights source B/C classes without a hidden weighted score.
- `view_housing_summary` groups records by source class and recorded status.
- `view_alert_demo` calculates a labelled test percentage from test budget and spend.

The oldest inspection date measures the age of an observed source finding. It is not a verified repair duration. A recorded closure is not independent proof of a physical repair.
