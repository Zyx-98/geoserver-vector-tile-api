-- SET client_min_messages TO NOTICE;

-- -- ============================================
-- -- 1. TABLE PARTITIONING BY SPATIAL GRID
-- -- ============================================

-- -- Create parent table for spatial partitioning
-- DROP TABLE IF EXISTS vector_data.polygons_partitioned CASCADE;

-- CREATE TABLE vector_data.polygons_partitioned (
--     LIKE vector_data.polygons INCLUDING ALL
-- ) PARTITION BY RANGE (ST_X(ST_Centroid(geom)));

-- -- Create 8 partitions by longitude
-- DO $$
-- DECLARE
--     i INTEGER;
--     min_x NUMERIC;
--     max_x NUMERIC;
-- BEGIN
--     FOR i IN 0..7 LOOP
--         min_x := -180 + (i * 45);
--         max_x := -180 + ((i + 1) * 45);
        
--         EXECUTE format('
--             CREATE TABLE vector_data.polygons_part_%s 
--             PARTITION OF vector_data.polygons_partitioned
--             FOR VALUES FROM (%s) TO (%s)',
--             i, min_x, max_x
--         );
        
--         RAISE NOTICE 'Created partition % for longitude % to %', i, min_x, max_x;
--     END LOOP;
-- END $$;

-- -- Copy data to partitioned table (this will take time!)
-- RAISE NOTICE 'Copying data to partitioned table... This may take 5-10 minutes';
-- INSERT INTO vector_data.polygons_partitioned SELECT * FROM vector_data.polygons;

-- -- Create indexes on each partition
-- DO $$
-- DECLARE
--     i INTEGER;
-- BEGIN
--     FOR i IN 0..7 LOOP
--         EXECUTE format('
--             CREATE INDEX idx_polygons_part_%s_geom 
--             ON vector_data.polygons_part_%s 
--             USING GIST(geom)',
--             i, i
--         );
--         RAISE NOTICE 'Created index for partition %', i;
--     END LOOP;
-- END $$;

-- -- ============================================
-- -- 2. EXTREME SIMPLIFICATION FOR LOW ZOOMS
-- -- ============================================

-- -- Zoom 0-5: Super simplified (country borders only)
-- DROP TABLE IF EXISTS vector_data.polygons_z0_5 CASCADE;
-- CREATE TABLE vector_data.polygons_z0_5 AS
-- SELECT 
--     id,
--     name,
--     category,
--     ST_SimplifyPreserveTopology(geom, 0.1) as geom  -- ~10km tolerance
-- FROM vector_data.polygons
-- WHERE ST_Area(geom) > 0.01  -- Only large features
--   AND ST_NPoints(geom) > 20;

-- CREATE INDEX idx_polygons_z0_5_geom ON vector_data.polygons_z0_5 USING GIST(geom);

-- RAISE NOTICE 'Created super-simplified table for zoom 0-5';

-- -- Zoom 6-9: Heavily simplified (state/province level)
-- DROP TABLE IF EXISTS vector_data.polygons_z6_9 CASCADE;
-- CREATE TABLE vector_data.polygons_z6_9 AS
-- SELECT 
--     id,
--     name,
--     category,
--     ST_SimplifyPreserveTopology(geom, 0.01) as geom  -- ~1km tolerance
-- FROM vector_data.polygons
-- WHERE ST_Area(geom) > 0.0001
--   AND ST_NPoints(geom) > 10;

-- CREATE INDEX idx_polygons_z6_9_geom ON vector_data.polygons_z6_9 USING GIST(geom);

-- -- Zoom 10-13: Moderately simplified (city level)
-- DROP TABLE IF EXISTS vector_data.polygons_z10_13 CASCADE;
-- CREATE TABLE vector_data.polygons_z10_13 AS
-- SELECT 
--     id,
--     name,
--     category,
--     attributes,
--     ST_SimplifyPreserveTopology(geom, 0.001) as geom  -- ~100m tolerance
-- FROM vector_data.polygons
-- WHERE ST_NPoints(geom) > 5;

-- CREATE INDEX idx_polygons_z10_13_geom ON vector_data.polygons_z10_13 USING GIST(geom);

-- -- Zoom 14-16: Lightly simplified (neighborhood)
-- DROP TABLE IF EXISTS vector_data.polygons_z14_16 CASCADE;
-- CREATE TABLE vector_data.polygons_z14_16 AS
-- SELECT 
--     id,
--     name,
--     category,
--     attributes,
--     ST_SimplifyPreserveTopology(geom, 0.0001) as geom  -- ~10m tolerance
-- FROM vector_data.polygons
-- WHERE ST_NPoints(geom) > 3;

-- CREATE INDEX idx_polygons_z14_16_geom ON vector_data.polygons_z14_16 USING GIST(geom);

-- RAISE NOTICE 'Created zoom-level simplified tables';

-- -- ============================================
-- -- 3. SPATIAL FILTERING FUNCTION
-- -- ============================================

-- -- Function to get appropriate table based on zoom level
-- CREATE OR REPLACE FUNCTION vector_data.get_polygons_for_zoom(
--     bbox GEOMETRY,
--     zoom_level INTEGER,
--     feature_limit INTEGER DEFAULT 5000
-- )
-- RETURNS TABLE (
--     id INTEGER,
--     name VARCHAR,
--     category VARCHAR,
--     geom GEOMETRY
-- ) AS $$
-- BEGIN
--     CASE
--         WHEN zoom_level <= 5 THEN
--             RETURN QUERY
--             SELECT p.id, p.name, p.category, p.geom
--             FROM vector_data.polygons_z0_5 p
--             WHERE ST_Intersects(p.geom, bbox)
--             LIMIT feature_limit;
            
--         WHEN zoom_level <= 9 THEN
--             RETURN QUERY
--             SELECT p.id, p.name, p.category, p.geom
--             FROM vector_data.polygons_z6_9 p
--             WHERE ST_Intersects(p.geom, bbox)
--             LIMIT feature_limit;
            
--         WHEN zoom_level <= 13 THEN
--             RETURN QUERY
--             SELECT p.id, p.name, p.category, p.geom
--             FROM vector_data.polygons_z10_13 p
--             WHERE ST_Intersects(p.geom, bbox)
--             LIMIT feature_limit;
            
--         WHEN zoom_level <= 16 THEN
--             RETURN QUERY
--             SELECT p.id, p.name, p.category, p.geom
--             FROM vector_data.polygons_z14_16 p
--             WHERE ST_Intersects(p.geom, bbox)
--             LIMIT feature_limit;
            
--         ELSE
--             RETURN QUERY
--             SELECT p.id, p.name, p.category, p.geom
--             FROM vector_data.polygons p
--             WHERE ST_Intersects(p.geom, bbox)
--             LIMIT feature_limit;
--     END CASE;
-- END;
-- $$ LANGUAGE plpgsql STABLE;

-- -- ============================================
-- -- 4. MATERIALIZED VIEW FOR TILE GRID
-- -- ============================================

-- -- Pre-calculate which features intersect which tiles at zoom 10
-- DROP MATERIALIZED VIEW IF EXISTS vector_data.tile_index_z10 CASCADE;
-- CREATE MATERIALIZED VIEW vector_data.tile_index_z10 AS
-- SELECT 
--     p.id as feature_id,
--     FLOOR((ST_XMin(p.geom) + 180) / 360 * POWER(2, 10))::INTEGER as tile_x,
--     FLOOR((1 - LN(TAN(RADIANS(ST_YMax(p.geom))) + 1/COS(RADIANS(ST_YMax(p.geom)))) / PI()) / 2 * POWER(2, 10))::INTEGER as tile_y,
--     10 as zoom
-- FROM vector_data.polygons_z10_13 p;

-- CREATE INDEX idx_tile_index_z10 ON vector_data.tile_index_z10 (tile_x, tile_y, zoom);
-- CREATE INDEX idx_tile_index_z10_feature ON vector_data.tile_index_z10 (feature_id);

-- RAISE NOTICE 'Created tile index materialized view';

-- -- ============================================
-- -- 5. AGGRESSIVE CLUSTERING
-- -- ============================================

-- -- Cluster simplified tables
-- CLUSTER vector_data.polygons_z0_5 USING idx_polygons_z0_5_geom;
-- CLUSTER vector_data.polygons_z6_9 USING idx_polygons_z6_9_geom;
-- CLUSTER vector_data.polygons_z10_13 USING idx_polygons_z10_13_geom;
-- CLUSTER vector_data.polygons_z14_16 USING idx_polygons_z14_16_geom;

-- RAISE NOTICE 'Clustered all simplified tables';

-- -- ============================================
-- -- 6. FEATURE COUNT BY ZOOM LEVEL
-- -- ============================================

-- CREATE OR REPLACE VIEW vector_data.features_by_zoom AS
-- SELECT 
--     '0-5' as zoom_range,
--     COUNT(*) as feature_count,
--     pg_size_pretty(pg_total_relation_size('vector_data.polygons_z0_5')) as table_size,
--     AVG(ST_NPoints(geom))::INTEGER as avg_points
-- FROM vector_data.polygons_z0_5
-- UNION ALL
-- SELECT 
--     '6-9' as zoom_range,
--     COUNT(*) as feature_count,
--     pg_size_pretty(pg_total_relation_size('vector_data.polygons_z6_9')) as table_size,
--     AVG(ST_NPoints(geom))::INTEGER as avg_points
-- FROM vector_data.polygons_z6_9
-- UNION ALL
-- SELECT 
--     '10-13' as zoom_range,
--     COUNT(*) as feature_count,
--     pg_size_pretty(pg_total_relation_size('vector_data.polygons_z10_13')) as table_size,
--     AVG(ST_NPoints(geom))::INTEGER as avg_points
-- FROM vector_data.polygons_z10_13
-- UNION ALL
-- SELECT 
--     '14-16' as zoom_range,
--     COUNT(*) as feature_count,
--     pg_size_pretty(pg_total_relation_size('vector_data.polygons_z14_16')) as table_size,
--     AVG(ST_NPoints(geom))::INTEGER as avg_points
-- FROM vector_data.polygons_z14_16
-- UNION ALL
-- SELECT 
--     '17+' as zoom_range,
--     COUNT(*) as feature_count,
--     pg_size_pretty(pg_total_relation_size('vector_data.polygons')) as table_size,
--     AVG(ST_NPoints(geom))::INTEGER as avg_points
-- FROM vector_data.polygons;

-- -- ============================================
-- -- 7. SPATIAL EXTENT CACHING
-- -- ============================================

-- -- Cache spatial extents for faster bbox queries
-- DROP TABLE IF EXISTS vector_data.feature_extents CASCADE;
-- CREATE TABLE vector_data.feature_extents AS
-- SELECT 
--     id,
--     ST_XMin(geom) as xmin,
--     ST_YMin(geom) as ymin,
--     ST_XMax(geom) as xmax,
--     ST_YMax(geom) as ymax,
--     ST_Envelope(geom) as bbox
-- FROM vector_data.polygons;

-- CREATE INDEX idx_feature_extents_bbox ON vector_data.feature_extents USING GIST(bbox);
-- CREATE INDEX idx_feature_extents_id ON vector_data.feature_extents(id);

-- -- ============================================
-- -- 8. LINES OPTIMIZATION
-- -- ============================================

-- -- Similar optimization for lines
-- DROP TABLE IF EXISTS vector_data.lines_z0_9 CASCADE;
-- CREATE TABLE vector_data.lines_z0_9 AS
-- SELECT 
--     id,
--     name,
--     road_type,
--     ST_SimplifyPreserveTopology(geom, 0.01) as geom
-- FROM vector_data.lines
-- WHERE ST_Length(geom) > 0.01  -- Only significant lines
--   AND ST_NPoints(geom) > 5;

-- CREATE INDEX idx_lines_z0_9_geom ON vector_data.lines_z0_9 USING GIST(geom);

-- DROP TABLE IF EXISTS vector_data.lines_z10_14 CASCADE;
-- CREATE TABLE vector_data.lines_z10_14 AS
-- SELECT 
--     id,
--     name,
--     road_type,
--     ST_SimplifyPreserveTopology(geom, 0.001) as geom
-- FROM vector_data.lines
-- WHERE ST_NPoints(geom) > 3;

-- CREATE INDEX idx_lines_z10_14_geom ON vector_data.lines_z10_14 USING GIST(geom);

-- CLUSTER vector_data.lines_z0_9 USING idx_lines_z0_9_geom;
-- CLUSTER vector_data.lines_z10_14 USING idx_lines_z10_14_geom;

-- -- ============================================
-- -- 9. VACUUM AND ANALYZE ALL TABLES
-- -- ============================================

-- VACUUM ANALYZE vector_data.polygons_partitioned;
-- VACUUM ANALYZE vector_data.polygons_z0_5;
-- VACUUM ANALYZE vector_data.polygons_z6_9;
-- VACUUM ANALYZE vector_data.polygons_z10_13;
-- VACUUM ANALYZE vector_data.polygons_z14_16;
-- VACUUM ANALYZE vector_data.feature_extents;
-- VACUUM ANALYZE vector_data.lines_z0_9;
-- VACUUM ANALYZE vector_data.lines_z10_14;

-- -- ============================================
-- -- 10. PERFORMANCE STATISTICS
-- -- ============================================

-- DO $$
-- DECLARE
--     total_features BIGINT;
--     total_size TEXT;
--     simplified_size TEXT;
-- BEGIN
--     SELECT COUNT(*) INTO total_features FROM vector_data.polygons;
--     SELECT pg_size_pretty(pg_total_relation_size('vector_data.polygons')) INTO total_size;
    
--     SELECT pg_size_pretty(
--         pg_total_relation_size('vector_data.polygons_z0_5') +
--         pg_total_relation_size('vector_data.polygons_z6_9') +
--         pg_total_relation_size('vector_data.polygons_z10_13') +
--         pg_total_relation_size('vector_data.polygons_z14_16')
--     ) INTO simplified_size;
    
--     RAISE NOTICE '';
--     RAISE NOTICE '╔═══════════════════════════════════════════════════╗';
--     RAISE NOTICE '║  ADVANCED OPTIMIZATION COMPLETE                   ║';
--     RAISE NOTICE '║  Optimized for 2M+ Records                        ║';
--     RAISE NOTICE '╚═══════════════════════════════════════════════════╝';
--     RAISE NOTICE '';
--     RAISE NOTICE 'Original Table:';
--     RAISE NOTICE '  Features: %', to_char(total_features, '999,999,999');
--     RAISE NOTICE '  Size:     %', total_size;
--     RAISE NOTICE '';
--     RAISE NOTICE 'Optimizations Applied:';
--     RAISE NOTICE '  ✓ Spatial partitioning (8 partitions)';
--     RAISE NOTICE '  ✓ 5 zoom-level tables created';
--     RAISE NOTICE '  ✓ Tile index materialized view';
--     RAISE NOTICE '  ✓ Spatial extent caching';
--     RAISE NOTICE '  ✓ Aggressive clustering';
--     RAISE NOTICE '  ✓ All tables indexed and analyzed';
--     RAISE NOTICE '';
--     RAISE NOTICE 'Simplified Tables Size: %', simplified_size;
--     RAISE NOTICE '';
--     RAISE NOTICE 'View feature distribution:';
--     RAISE NOTICE '  SELECT * FROM vector_data.features_by_zoom;';
--     RAISE NOTICE '';
--     RAISE NOTICE 'Next Steps:';
--     RAISE NOTICE '  1. Configure GeoServer to use zoom-specific layers';
--     RAISE NOTICE '  2. Test query performance at different zooms';
--     RAISE NOTICE '  3. Enable aggressive caching';
--     RAISE NOTICE '  4. Consider using pg_tileserv for direct tile generation';
--     RAISE NOTICE '';
-- END $$;

-- -- Display statistics
-- SELECT * FROM vector_data.features_by_zoom;

-- -- ============================================
-- -- 11. RECOMMENDED GEOSERVER CONFIGURATION
-- -- ============================================

-- -- Output SQL view configurations for GeoServer
-- DO $$
-- BEGIN
--     RAISE NOTICE '';
--     RAISE NOTICE '═══════════════════════════════════════════════════';
--     RAISE NOTICE 'GeoServer SQL View Configurations';
--     RAISE NOTICE '═══════════════════════════════════════════════════';
--     RAISE NOTICE '';
--     RAISE NOTICE 'Create 5 separate layers in GeoServer:';
--     RAISE NOTICE '';
--     RAISE NOTICE '1. polygons_z0_5 (zoom 0-5):';
--     RAISE NOTICE '   SELECT * FROM vector_data.polygons_z0_5';
--     RAISE NOTICE '   WHERE geom && !BBOX!';
--     RAISE NOTICE '';
--     RAISE NOTICE '2. polygons_z6_9 (zoom 6-9):';
--     RAISE NOTICE '   SELECT * FROM vector_data.polygons_z6_9';
--     RAISE NOTICE '   WHERE geom && !BBOX!';
--     RAISE NOTICE '';
--     RAISE NOTICE '3. polygons_z10_13 (zoom 10-13):';
--     RAISE NOTICE '   SELECT * FROM vector_data.polygons_z10_13';
--     RAISE NOTICE '   WHERE geom && !BBOX!';
--     RAISE NOTICE '';
--     RAISE NOTICE '4. polygons_z14_16 (zoom 14-16):';
--     RAISE NOTICE '   SELECT * FROM vector_data.polygons_z14_16';
--     RAISE NOTICE '   WHERE geom && !BBOX!';
--     RAISE NOTICE '';
--     RAISE NOTICE '5. polygons_z17_plus (zoom 17+):';
--     RAISE NOTICE '   SELECT * FROM vector_data.polygons';
--     RAISE NOTICE '   WHERE geom && !BBOX!';
--     RAISE NOTICE '';
--     RAISE NOTICE 'Then create a Layer Group with zoom-based switching';
--     RAISE NOTICE '';
-- END $$;
