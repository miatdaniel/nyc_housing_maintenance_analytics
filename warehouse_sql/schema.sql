-- Create the business and operational tables without replacing existing data.
IF OBJECT_ID('dbo.dimension_building', 'U') IS NULL
CREATE TABLE dbo.dimension_building (
    building_id bigint NOT NULL,
    borough varchar(40) NOT NULL,
    house_number varchar(40) NULL,
    street_name varchar(200) NULL,
    postal_code varchar(20) NULL,
    building_type varchar(200) NULL,
    residential_units bigint NULL,
    source_record_status varchar(40) NULL,
    building_record_source varchar(30) NOT NULL,
    source_updated_at datetime2(6) NOT NULL,
    row_hash varchar(64) NOT NULL
);

IF NOT EXISTS (
    SELECT 1 FROM sys.columns
    WHERE object_id = OBJECT_ID('dbo.dimension_building') AND name = 'building_record_source'
)
    ALTER TABLE dbo.dimension_building ADD building_record_source varchar(30) NULL;

IF OBJECT_ID('dbo.fact_violation', 'U') IS NULL
CREATE TABLE dbo.fact_violation (
    violation_id bigint NOT NULL,
    building_id bigint NOT NULL,
    source_class varchar(10) NOT NULL,
    record_status varchar(10) NOT NULL,
    inspection_date date NULL,
    status_date date NULL,
    original_deadline date NULL,
    order_code varchar(40) NULL,
    violation_description varchar(8000) NULL,
    source_updated_at datetime2(6) NOT NULL,
    row_hash varchar(64) NOT NULL
);

IF OBJECT_ID('dbo.dimension_violation_class', 'U') IS NULL
BEGIN
    CREATE TABLE dbo.dimension_violation_class (
        source_class varchar(10) NOT NULL,
        class_description varchar(100) NOT NULL
    );
    INSERT INTO dbo.dimension_violation_class VALUES
    ('A', 'Non-hazardous'),
    ('B', 'Hazardous'),
    ('C', 'Immediately hazardous'),
    ('I', 'Source class I: not assigned a hazard rank');
END;

IF OBJECT_ID('dbo.fact_backlog_day', 'U') IS NULL
CREATE TABLE dbo.fact_backlog_day (
    observation_date date NOT NULL,
    building_id bigint NOT NULL,
    source_class varchar(10) NOT NULL,
    open_count bigint NOT NULL,
    oldest_inspection_date date NULL,
    run_id varchar(36) NOT NULL
);

IF OBJECT_ID('dbo.load_checkpoint', 'U') IS NULL
CREATE TABLE dbo.load_checkpoint (
    source_name varchar(30) NOT NULL,
    source_updated_at datetime2(6) NOT NULL,
    run_id varchar(36) NOT NULL,
    completed_at datetime2(6) NOT NULL
);

IF OBJECT_ID('dbo.load_history', 'U') IS NULL
CREATE TABLE dbo.load_history (
    run_id varchar(36) NOT NULL,
    observation_date date NOT NULL,
    completed_at datetime2(6) NOT NULL,
    candidate_buildings bigint NOT NULL,
    candidate_violations bigint NOT NULL,
    total_buildings bigint NOT NULL,
    total_violations bigint NOT NULL,
    open_violations bigint NOT NULL,
    load_status varchar(30) NOT NULL
);

IF OBJECT_ID('dbo.alert_test_values', 'U') IS NULL
CREATE TABLE dbo.alert_test_values (
    observation_time datetime2(6) NOT NULL,
    test_budget decimal(18,2) NOT NULL,
    test_spend decimal(18,2) NOT NULL,
    threshold_percent decimal(5,2) NOT NULL,
    is_test bit NOT NULL,
    test_forecast decimal(18,2) NULL
);

IF NOT EXISTS (
    SELECT 1 FROM sys.columns
    WHERE object_id=OBJECT_ID('dbo.alert_test_values') AND name='test_forecast'
)
    ALTER TABLE dbo.alert_test_values ADD test_forecast decimal(18,2) NULL;

IF OBJECT_ID('dbo.cost_history', 'U') IS NULL
CREATE TABLE dbo.cost_history (
    observed_at datetime2(6) NOT NULL,
    period_start date NOT NULL,
    actual_cost decimal(18,6) NOT NULL,
    forecast_cost decimal(18,6) NULL,
    currency varchar(10) NOT NULL,
    scope_label varchar(100) NOT NULL,
    source_status varchar(40) NOT NULL
);

IF OBJECT_ID('dbo.pipeline_health', 'U') IS NULL
CREATE TABLE dbo.pipeline_health (
    observed_at datetime2(6) NOT NULL,
    pipeline_status varchar(40) NOT NULL,
    started_at datetime2(6) NULL,
    ended_at datetime2(6) NULL,
    last_publication_at datetime2(6) NULL,
    unresolved_quality_rows bigint NOT NULL,
    health_status varchar(40) NOT NULL
);
GO

CREATE OR ALTER VIEW dbo.view_building_priority AS
SELECT b.building_id, b.borough, b.house_number, b.street_name, b.postal_code,
       COUNT_BIG(*) AS open_violations,
       SUM(CASE WHEN v.source_class = 'C' THEN CAST(1 AS bigint) ELSE 0 END) AS immediately_hazardous,
       SUM(CASE WHEN v.source_class = 'B' THEN CAST(1 AS bigint) ELSE 0 END) AS hazardous,
       MIN(v.inspection_date) AS oldest_inspection_date
FROM dbo.dimension_building AS b
JOIN dbo.fact_violation AS v ON v.building_id = b.building_id
WHERE v.record_status = 'open'
GROUP BY b.building_id, b.borough, b.house_number, b.street_name, b.postal_code;
GO

CREATE OR ALTER VIEW dbo.view_housing_summary AS
SELECT source_class, record_status, COUNT_BIG(*) AS violation_count,
       MIN(inspection_date) AS oldest_inspection_date
FROM dbo.fact_violation
GROUP BY source_class, record_status;
GO

CREATE OR ALTER VIEW dbo.view_alert_demo AS
SELECT observation_time, test_budget, test_spend, threshold_percent, is_test,
       CAST(100.0 * test_spend / NULLIF(test_budget, 0) AS decimal(9,2)) AS used_percent
FROM dbo.alert_test_values;
