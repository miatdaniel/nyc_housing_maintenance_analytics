-- Validate the current business publication without changing data.
IF NOT EXISTS (SELECT 1 FROM dbo.load_history)
    THROW 51100, 'No committed Warehouse load exists.', 1;

IF EXISTS (SELECT building_id FROM dbo.dimension_building GROUP BY building_id HAVING COUNT_BIG(*) > 1)
    THROW 51101, 'The building dimension contains duplicate identifiers.', 1;
IF EXISTS (SELECT violation_id FROM dbo.fact_violation GROUP BY violation_id HAVING COUNT_BIG(*) > 1)
    THROW 51102, 'The current violation table contains duplicate identifiers.', 1;
IF EXISTS (
    SELECT 1 FROM dbo.fact_violation AS v
    LEFT JOIN dbo.dimension_building AS b ON b.building_id = v.building_id
    WHERE b.building_id IS NULL
) THROW 51103, 'A published violation has no building reference.', 1;
IF EXISTS (
    SELECT 1 FROM dbo.fact_violation AS v
    LEFT JOIN dbo.dimension_violation_class AS c ON c.source_class=v.source_class
    WHERE c.source_class IS NULL
) THROW 51108, 'A published violation has no documented source-class reference.', 1;

IF EXISTS (
    SELECT 1 FROM dbo.dimension_building
    WHERE building_record_source = 'violation dataset'
      AND (building_type IS NOT NULL OR residential_units IS NOT NULL OR source_record_status IS NOT NULL)
) THROW 51104, 'A reference-only building contains unsupported master details.', 1;

IF EXISTS (
    SELECT observation_date, building_id, source_class
    FROM dbo.fact_backlog_day
    GROUP BY observation_date, building_id, source_class
    HAVING COUNT_BIG(*) > 1
) THROW 51105, 'The observed backlog contains duplicate balances.', 1;

DECLARE @latest_date date = (SELECT MAX(observation_date) FROM dbo.fact_backlog_day);
IF (SELECT COALESCE(SUM(open_count), 0) FROM dbo.fact_backlog_day WHERE observation_date = @latest_date)
   <> (SELECT COUNT_BIG(*) FROM dbo.fact_violation WHERE record_status = 'open')
    THROW 51106, 'The latest observed backlog does not reconcile to current open records.', 1;

IF (SELECT COUNT_BIG(*) FROM dbo.load_checkpoint) <> 2
    THROW 51107, 'A completed publication requires two source checkpoints.', 1;

SELECT
    'passed' AS integrity_result,
    (SELECT COUNT_BIG(*) FROM dbo.dimension_building) AS buildings,
    (SELECT COUNT_BIG(*) FROM dbo.fact_violation) AS violations,
    (SELECT COUNT_BIG(*) FROM dbo.fact_violation WHERE record_status = 'open') AS open_violations,
    @latest_date AS observation_date;
