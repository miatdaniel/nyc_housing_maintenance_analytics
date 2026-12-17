-- Publish accepted records, one daily observation, and checkpoints together.
CREATE OR ALTER PROCEDURE dbo.publish_housing
    @run_id varchar(36),
    @observation_date date,
    @expected_buildings bigint,
    @expected_violations bigint,
    @expected_open bigint
AS
BEGIN
    SET NOCOUNT ON;

    IF EXISTS (SELECT building_id FROM dbo.staging_building GROUP BY building_id HAVING COUNT_BIG(*) > 1)
        THROW 51001, 'Building staging contains duplicate identifiers.', 1;
    IF EXISTS (SELECT violation_id FROM dbo.staging_violation GROUP BY violation_id HAVING COUNT_BIG(*) > 1)
        THROW 51002, 'Violation staging contains duplicate identifiers.', 1;
    IF EXISTS (SELECT 1 FROM dbo.staging_checkpoint WHERE run_id <> @run_id)
        THROW 51003, 'The staged checkpoint belongs to another run.', 1;
    IF (SELECT COUNT_BIG(*) FROM dbo.staging_checkpoint) <> 2
        THROW 51004, 'Exactly two source checkpoints are required.', 1;
    IF EXISTS (
        SELECT 1 FROM dbo.staging_checkpoint AS candidate
        JOIN dbo.load_checkpoint AS completed ON completed.source_name = candidate.source_name
        WHERE candidate.source_updated_at < completed.source_updated_at
    ) THROW 51009, 'A replay cannot move a completed source checkpoint backwards.', 1;

    BEGIN TRY
        BEGIN TRANSACTION;

        UPDATE target
        SET borough = source.borough, house_number = source.house_number,
            street_name = source.street_name, postal_code = source.postal_code,
            building_type = source.building_type, residential_units = source.residential_units,
            source_record_status = source.source_record_status,
            building_record_source = source.building_record_source,
            source_updated_at = source.source_updated_at, row_hash = source.row_hash
        FROM dbo.dimension_building AS target
        JOIN dbo.staging_building AS source ON source.building_id = target.building_id
        WHERE (source.building_record_source = 'building dataset' AND target.building_record_source = 'violation dataset')
           OR (source.building_record_source = target.building_record_source
               AND source.source_updated_at >= target.source_updated_at
               AND (source.row_hash <> target.row_hash OR source.source_updated_at > target.source_updated_at));

        INSERT INTO dbo.dimension_building (
            building_id, borough, house_number, street_name, postal_code, building_type,
            residential_units, source_record_status, building_record_source, source_updated_at, row_hash
        )
        SELECT source.building_id, source.borough, source.house_number, source.street_name,
               source.postal_code, source.building_type, source.residential_units,
               source.source_record_status, source.building_record_source, source.source_updated_at, source.row_hash
        FROM dbo.staging_building AS source
        WHERE NOT EXISTS (SELECT 1 FROM dbo.dimension_building AS target WHERE target.building_id = source.building_id);

        UPDATE target
        SET building_id = source.building_id, source_class = source.source_class,
            record_status = source.record_status, inspection_date = source.inspection_date,
            status_date = source.status_date, original_deadline = source.original_deadline,
            order_code = source.order_code, violation_description = source.violation_description,
            source_updated_at = source.source_updated_at, row_hash = source.row_hash
        FROM dbo.fact_violation AS target
        JOIN dbo.staging_violation AS source ON source.violation_id = target.violation_id
        WHERE source.source_updated_at >= target.source_updated_at
          AND (source.row_hash <> target.row_hash OR source.source_updated_at > target.source_updated_at);

        INSERT INTO dbo.fact_violation (
            violation_id, building_id, source_class, record_status, inspection_date, status_date,
            original_deadline, order_code, violation_description, source_updated_at, row_hash
        )
        SELECT source.violation_id, source.building_id, source.source_class, source.record_status,
               source.inspection_date, source.status_date, source.original_deadline, source.order_code,
               source.violation_description, source.source_updated_at, source.row_hash
        FROM dbo.staging_violation AS source
        WHERE NOT EXISTS (SELECT 1 FROM dbo.fact_violation AS target WHERE target.violation_id = source.violation_id);

        IF EXISTS (
            SELECT 1 FROM dbo.fact_violation AS v
            LEFT JOIN dbo.dimension_building AS b ON b.building_id = v.building_id
            WHERE b.building_id IS NULL
        ) THROW 51005, 'A violation has no matching building.', 1;
        IF EXISTS (
            SELECT 1 FROM dbo.fact_violation AS v
            LEFT JOIN dbo.dimension_violation_class AS c ON c.source_class = v.source_class
            WHERE c.source_class IS NULL
        ) THROW 51010, 'A violation has no documented source-class reference.', 1;

        IF EXISTS (SELECT violation_id FROM dbo.fact_violation GROUP BY violation_id HAVING COUNT_BIG(*) > 1)
            THROW 51006, 'Published violations contain duplicate identifiers.', 1;

        IF (SELECT COUNT_BIG(*) FROM dbo.dimension_building) <> @expected_buildings
           OR (SELECT COUNT_BIG(*) FROM dbo.fact_violation) <> @expected_violations
           OR (SELECT COUNT_BIG(*) FROM dbo.fact_violation WHERE record_status = 'open') <> @expected_open
            THROW 51008, 'Warehouse totals do not reconcile to the validated Silver tables.', 1;

        DELETE FROM dbo.fact_backlog_day WHERE observation_date = @observation_date;
        INSERT INTO dbo.fact_backlog_day
        SELECT @observation_date, building_id, source_class, COUNT_BIG(*), MIN(inspection_date), @run_id
        FROM dbo.fact_violation
        WHERE record_status = 'open'
        GROUP BY building_id, source_class;

        IF (SELECT COALESCE(SUM(open_count), 0) FROM dbo.fact_backlog_day WHERE observation_date = @observation_date)
           <> (SELECT COUNT_BIG(*) FROM dbo.fact_violation WHERE record_status = 'open')
            THROW 51007, 'The daily backlog does not reconcile to the current open records.', 1;

        DELETE target FROM dbo.load_checkpoint AS target
        JOIN dbo.staging_checkpoint AS source ON source.source_name = target.source_name;
        INSERT INTO dbo.load_checkpoint
        SELECT source_name, source_updated_at, @run_id, SYSUTCDATETIME()
        FROM dbo.staging_checkpoint;

        DELETE FROM dbo.load_history WHERE run_id = @run_id;
        INSERT INTO dbo.load_history
        SELECT @run_id, @observation_date, SYSUTCDATETIME(),
               (SELECT COUNT_BIG(*) FROM dbo.staging_building),
               (SELECT COUNT_BIG(*) FROM dbo.staging_violation),
               (SELECT COUNT_BIG(*) FROM dbo.dimension_building),
               (SELECT COUNT_BIG(*) FROM dbo.fact_violation),
               (SELECT COUNT_BIG(*) FROM dbo.fact_violation WHERE record_status = 'open'),
               'warehouse_committed';
        COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
        THROW;
    END CATCH;
END;
