-- Use only the empty, isolated test environment. All fixture rows are removed.
SET NOCOUNT ON;
IF EXISTS (SELECT 1 FROM dbo.fact_violation) OR EXISTS (SELECT 1 FROM dbo.dimension_building)
    THROW 51200, 'The publication fixture test requires an empty isolated test Warehouse.', 1;

DECLARE @test_run varchar(36) = '00000000-0000-4000-8000-000000000101';
DECLARE @test_date date = '2026-01-10';
DECLARE @failed_as_expected bit = 0;

INSERT INTO dbo.staging_building (
    building_id, borough, house_number, street_name, postal_code, building_type,
    residential_units, source_record_status, building_record_source, source_updated_at, row_hash
) VALUES (
    900000001, 'TEST FIXTURE', '1', 'TEST ONLY', NULL, NULL,
    NULL, NULL, 'violation dataset', '2026-01-05T00:00:00', 'building_version_1'
);
INSERT INTO dbo.staging_violation (
    violation_id, building_id, source_class, record_status, inspection_date, status_date,
    original_deadline, order_code, violation_description, source_updated_at, row_hash
) VALUES (
    900000001, 900000001, 'C', 'open', '1990-01-01', '2026-01-01',
    NULL, 'TEST', 'Fixture only. Not a real violation.', '2026-01-01T00:00:00', 'violation_version_1'
);
INSERT INTO dbo.staging_checkpoint VALUES
('buildings', '2026-01-01T00:00:00', @test_run),
('violations', '2026-01-01T00:00:00', @test_run);

BEGIN TRY
    EXEC dbo.publish_housing @test_run, @test_date, 1, 1, 1;
    IF (SELECT COUNT_BIG(*) FROM dbo.fact_violation) <> 1
        THROW 51201, 'A new violation does not insert exactly once.', 1;

    EXEC dbo.publish_housing @test_run, @test_date, 1, 1, 1;
    IF (SELECT COUNT_BIG(*) FROM dbo.fact_violation) <> 1
       OR (SELECT COUNT_BIG(*) FROM dbo.fact_backlog_day) <> 1
        THROW 51202, 'Repeating the same publication creates duplicate records.', 1;

    UPDATE dbo.staging_violation
    SET record_status = 'closed', source_updated_at = '2026-01-02T00:00:00',
        row_hash = 'violation_version_2';
    UPDATE dbo.staging_checkpoint SET source_updated_at = '2026-01-02T00:00:00'
    WHERE source_name = 'violations';
    UPDATE dbo.staging_building
    SET building_record_source='building dataset', source_updated_at='2026-01-01T00:00:00',
        house_number='2', row_hash='verified_master_version';
    EXEC dbo.publish_housing @test_run, @test_date, 1, 1, 0;
    IF (SELECT COUNT_BIG(*) FROM dbo.fact_violation) <> 1
       OR NOT EXISTS (SELECT 1 FROM dbo.fact_violation WHERE record_status='closed' AND inspection_date='1990-01-01')
        THROW 51203, 'An update to an old violation does not update the existing record.', 1;
    IF NOT EXISTS (
        SELECT 1 FROM dbo.dimension_building
        WHERE building_record_source='building dataset' AND house_number='2'
    ) THROW 51207, 'A verified master record does not replace the reference-only building.', 1;

    UPDATE dbo.staging_building
    SET building_record_source='violation dataset', source_updated_at='2026-01-09T00:00:00',
        house_number='999', row_hash='lower_priority_reference';
    EXEC dbo.publish_housing @test_run, @test_date, 1, 1, 0;
    IF NOT EXISTS (
        SELECT 1 FROM dbo.dimension_building
        WHERE building_record_source='building dataset' AND house_number='2'
    ) THROW 51208, 'A lower-priority address replaces the verified master building.', 1;

    UPDATE dbo.staging_violation SET record_status='open', row_hash='rollback_fixture';
    BEGIN TRY
        EXEC dbo.publish_housing @test_run, @test_date, 1, 2, 1;
    END TRY
    BEGIN CATCH
        IF ERROR_NUMBER() <> 51008 THROW;
        SET @failed_as_expected = 1;
    END CATCH;
    IF @failed_as_expected = 0
        THROW 51204, 'The deliberate count mismatch does not stop publication.', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.fact_violation WHERE record_status='closed' AND row_hash='violation_version_2')
       OR NOT EXISTS (SELECT 1 FROM dbo.load_checkpoint WHERE source_name='violations' AND source_updated_at='2026-01-02T00:00:00')
        THROW 51205, 'A failed quality gate leaves partially published data.', 1;

    SET @failed_as_expected = 0;
    UPDATE dbo.staging_checkpoint SET source_updated_at='2025-01-01T00:00:00';
    BEGIN TRY
        EXEC dbo.publish_housing @test_run, @test_date, 1, 1, 1;
    END TRY
    BEGIN CATCH
        IF ERROR_NUMBER() <> 51009 THROW;
        SET @failed_as_expected = 1;
    END CATCH;
    IF @failed_as_expected = 0
        THROW 51206, 'An older replay can move the source checkpoint backwards.', 1;

    DELETE FROM dbo.fact_backlog_day WHERE building_id=900000001;
    DELETE FROM dbo.fact_violation WHERE violation_id=900000001;
    DELETE FROM dbo.dimension_building WHERE building_id=900000001;
    DELETE FROM dbo.load_checkpoint WHERE run_id=@test_run;
    DELETE FROM dbo.load_history WHERE run_id=@test_run;
    DELETE FROM dbo.staging_building WHERE building_id=900000001;
    DELETE FROM dbo.staging_violation WHERE violation_id=900000001;
    DELETE FROM dbo.staging_checkpoint WHERE run_id=@test_run;
END TRY
BEGIN CATCH
    IF @@TRANCOUNT > 0 ROLLBACK TRANSACTION;
    DELETE FROM dbo.fact_backlog_day WHERE building_id=900000001;
    DELETE FROM dbo.fact_violation WHERE violation_id=900000001;
    DELETE FROM dbo.dimension_building WHERE building_id=900000001;
    DELETE FROM dbo.load_checkpoint WHERE run_id=@test_run;
    DELETE FROM dbo.load_history WHERE run_id=@test_run;
    DELETE FROM dbo.staging_building WHERE building_id=900000001;
    DELETE FROM dbo.staging_violation WHERE violation_id=900000001;
    DELETE FROM dbo.staging_checkpoint WHERE run_id=@test_run;
    THROW;
END CATCH;

SELECT 'passed' AS publication_tests,
       'new record; identical rerun; old-record change; master priority; reference cannot overwrite master; transaction rollback; stale checkpoint rejection' AS verified_cases;
