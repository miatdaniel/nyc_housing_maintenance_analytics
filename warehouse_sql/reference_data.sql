-- Keep the documented source-class labels consistent in every environment.
MERGE dbo.dimension_violation_class AS target
USING (
    SELECT 'A' AS source_class, 'Non-hazardous' AS class_description
    UNION ALL SELECT 'B', 'Hazardous'
    UNION ALL SELECT 'C', 'Immediately hazardous'
    UNION ALL SELECT 'I', 'Unranked source I'
) AS source ON source.source_class = target.source_class
WHEN MATCHED AND target.class_description <> source.class_description
    THEN UPDATE SET class_description = source.class_description
WHEN NOT MATCHED
    THEN INSERT (source_class, class_description) VALUES (source.source_class, source.class_description);
