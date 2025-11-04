-- \c spatial_db

-- -- Enable PostGIS extension
-- CREATE EXTENSION IF NOT EXISTS postgis;
-- CREATE EXTENSION IF NOT EXISTS postgis_topology;

-- -- Create schema for organizing data
-- CREATE SCHEMA IF NOT EXISTS vector_data;

-- -- ============================================
-- -- POLYGON TABLE
-- -- ============================================
-- CREATE TABLE IF NOT EXISTS vector_data.polygons (
--     id SERIAL PRIMARY KEY,
--     name VARCHAR(255),
--     category VARCHAR(100),
--     area_sqkm NUMERIC(10, 2),
--     population INTEGER,
--     attributes JSONB,
--     created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
--     updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
--     geom GEOMETRY(Polygon, 4326) NOT NULL
-- );

-- -- Add comments
-- COMMENT ON TABLE vector_data.polygons IS 'Polygon features for vector tile rendering';
-- COMMENT ON COLUMN vector_data.polygons.geom IS 'Geometry in WGS84 (EPSG:4326)';

-- -- Create spatial index (CRITICAL for performance!)
-- CREATE INDEX IF NOT EXISTS idx_polygons_geom 
--     ON vector_data.polygons USING GIST(geom);

-- -- Create additional indexes for filtering
-- CREATE INDEX IF NOT EXISTS idx_polygons_category 
--     ON vector_data.polygons(category);
-- CREATE INDEX IF NOT EXISTS idx_polygons_name 
--     ON vector_data.polygons(name);
-- CREATE INDEX IF NOT EXISTS idx_polygons_attributes 
--     ON vector_data.polygons USING GIN(attributes);

-- -- ============================================
-- -- LINE TABLE
-- -- ============================================
-- CREATE TABLE IF NOT EXISTS vector_data.lines (
--     id SERIAL PRIMARY KEY,
--     name VARCHAR(255),
--     road_type VARCHAR(50),
--     length_km NUMERIC(10, 3),
--     lanes INTEGER,
--     max_speed INTEGER,
--     attributes JSONB,
--     created_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
--     updated_at TIMESTAMP DEFAULT CURRENT_TIMESTAMP,
--     geom GEOMETRY(LineString, 4326) NOT NULL
-- );

-- -- Add comments
-- COMMENT ON TABLE vector_data.lines IS 'Line features for vector tile rendering';
-- COMMENT ON COLUMN vector_data.lines.geom IS 'Geometry in WGS84 (EPSG:4326)';

-- -- Create spatial index
-- CREATE INDEX IF NOT EXISTS idx_lines_geom 
--     ON vector_data.lines USING GIST(geom);

-- -- Create additional indexes
-- CREATE INDEX IF NOT EXISTS idx_lines_road_type 
--     ON vector_data.lines(road_type);
-- CREATE INDEX IF NOT EXISTS idx_lines_name 
--     ON vector_data.lines(name);

-- -- ============================================
-- -- SIMPLIFIED GEOMETRIES FOR ZOOM LEVELS
-- -- ============================================

-- -- Simplified polygons for low zoom levels (zoom < 10)
-- CREATE TABLE IF NOT EXISTS vector_data.polygons_simplified_low (
--     id SERIAL PRIMARY KEY,
--     original_id INTEGER REFERENCES vector_data.polygons(id),
--     name VARCHAR(255),
--     category VARCHAR(100),
--     geom GEOMETRY(Polygon, 4326) NOT NULL
-- );

-- CREATE INDEX IF NOT EXISTS idx_polygons_simplified_low_geom 
--     ON vector_data.polygons_simplified_low USING GIST(geom);

-- -- Simplified polygons for medium zoom levels (zoom 10-14)
-- CREATE TABLE IF NOT EXISTS vector_data.polygons_simplified_medium (
--     id SERIAL PRIMARY KEY,
--     original_id INTEGER REFERENCES vector_data.polygons(id),
--     name VARCHAR(255),
--     category VARCHAR(100),
--     geom GEOMETRY(Polygon, 4326) NOT NULL
-- );

-- CREATE INDEX IF NOT EXISTS idx_polygons_simplified_medium_geom 
--     ON vector_data.polygons_simplified_medium USING GIST(geom);

-- -- ============================================
-- -- HELPER FUNCTIONS
-- -- ============================================

-- -- Function to update the updated_at timestamp
-- CREATE OR REPLACE FUNCTION update_updated_at_column()
-- RETURNS TRIGGER AS $$
-- BEGIN
--     NEW.updated_at = CURRENT_TIMESTAMP;
--     RETURN NEW;
-- END;
-- $$ language 'plpgsql';

-- -- Triggers for updated_at
-- CREATE TRIGGER update_polygons_updated_at 
--     BEFORE UPDATE ON vector_data.polygons 
--     FOR EACH ROW EXECUTE FUNCTION update_updated_at_column();

-- CREATE TRIGGER update_lines_updated_at 
--     BEFORE UPDATE ON vector_data.lines 
--     FOR EACH ROW EXECUTE FUNCTION update_updated_at_column();

-- -- Function to simplify geometries for different zoom levels
-- CREATE OR REPLACE FUNCTION populate_simplified_geometries()
-- RETURNS void AS $$
-- BEGIN
--     -- Low zoom simplification (tolerance: 0.01 degrees ~1km)
--     TRUNCATE vector_data.polygons_simplified_low;
--     INSERT INTO vector_data.polygons_simplified_low (original_id, name, category, geom)
--     SELECT 
--         id,
--         name,
--         category,
--         ST_SimplifyPreserveTopology(geom, 0.01) as geom
--     FROM vector_data.polygons
--     WHERE ST_NPoints(geom) > 50;

--     -- Medium zoom simplification (tolerance: 0.001 degrees ~100m)
--     TRUNCATE vector_data.polygons_simplified_medium;
--     INSERT INTO vector_data.polygons_simplified_medium (original_id, name, category, geom)
--     SELECT 
--         id,
--         name,
--         category,
--         ST_SimplifyPreserveTopology(geom, 0.001) as geom
--     FROM vector_data.polygons
--     WHERE ST_NPoints(geom) > 100;

--     RAISE NOTICE 'Simplified geometries populated successfully';
-- END;
-- $$ LANGUAGE plpgsql;

-- -- ============================================
-- -- SAMPLE DATA GENERATION (for testing)
-- -- ============================================

-- -- Function to generate sample polygon data
-- CREATE OR REPLACE FUNCTION generate_sample_polygons(num_records INTEGER DEFAULT 1000)
-- RETURNS void AS $$
-- DECLARE
--     i INTEGER;
--     categories TEXT[] := ARRAY['residential', 'commercial', 'industrial', 'park', 'water'];
-- BEGIN
--     FOR i IN 1..num_records LOOP
--         INSERT INTO vector_data.polygons (name, category, area_sqkm, population, attributes, geom)
--         VALUES (
--             'Polygon ' || i,
--             categories[1 + floor(random() * 5)::int],
--             random() * 100,
--             floor(random() * 100000)::int,
--             jsonb_build_object(
--                 'code', 'P' || i,
--                 'zone', 'Z' || floor(random() * 10)::int
--             ),
--             ST_MakeEnvelope(
--                 -180 + random() * 360,
--                 -85 + random() * 170,
--                 -180 + random() * 360,
--                 -85 + random() * 170,
--                 4326
--             )
--         );
        
--         -- Progress indicator
--         IF i % 10000 = 0 THEN
--             RAISE NOTICE 'Generated % polygons', i;
--         END IF;
--     END LOOP;
    
--     RAISE NOTICE 'Generated % total polygons', num_records;
-- END;
-- $$ LANGUAGE plpgsql;

-- -- Function to generate sample line data
-- CREATE OR REPLACE FUNCTION generate_sample_lines(num_records INTEGER DEFAULT 1000)
-- RETURNS void AS $$
-- DECLARE
--     i INTEGER;
--     road_types TEXT[] := ARRAY['highway', 'primary', 'secondary', 'residential', 'path'];
-- BEGIN
--     FOR i IN 1..num_records LOOP
--         INSERT INTO vector_data.lines (name, road_type, length_km, lanes, max_speed, geom)
--         VALUES (
--             'Line ' || i,
--             road_types[1 + floor(random() * 5)::int],
--             random() * 50,
--             1 + floor(random() * 4)::int,
--             30 + floor(random() * 100)::int,
--             ST_MakeLine(
--                 ST_MakePoint(-180 + random() * 360, -85 + random() * 170),
--                 ST_MakePoint(-180 + random() * 360, -85 + random() * 170)
--             )
--         );
        
--         -- Progress indicator
--         IF i % 10000 = 0 THEN
--             RAISE NOTICE 'Generated % lines', i;
--         END IF;
--     END LOOP;
    
--     RAISE NOTICE 'Generated % total lines', num_records;
-- END;
-- $$ LANGUAGE plpgsql;

-- -- ============================================
-- -- OPTIMIZATION QUERIES
-- -- ============================================

-- -- View for statistics
-- CREATE OR REPLACE VIEW vector_data.statistics AS
-- SELECT 
--     'polygons' as table_name,
--     COUNT(*) as feature_count,
--     pg_size_pretty(pg_total_relation_size('vector_data.polygons')) as total_size,
--     AVG(ST_NPoints(geom)) as avg_points,
--     MIN(ST_NPoints(geom)) as min_points,
--     MAX(ST_NPoints(geom)) as max_points
-- FROM vector_data.polygons
-- UNION ALL
-- SELECT 
--     'lines' as table_name,
--     COUNT(*) as feature_count,
--     pg_size_pretty(pg_total_relation_size('vector_data.lines')) as total_size,
--     AVG(ST_NPoints(geom)) as avg_points,
--     MIN(ST_NPoints(geom)) as min_points,
--     MAX(ST_NPoints(geom)) as max_points
-- FROM vector_data.lines;

-- -- Grant permissions
-- GRANT USAGE ON SCHEMA vector_data TO PUBLIC;
-- GRANT SELECT ON ALL TABLES IN SCHEMA vector_data TO PUBLIC;
-- GRANT ALL ON ALL SEQUENCES IN SCHEMA vector_data TO PUBLIC;

-- -- ============================================
-- -- INSTRUCTIONS
-- -- ============================================

-- -- To generate sample data for testing:
-- -- SELECT generate_sample_polygons(1000000);  -- 1M polygons
-- -- SELECT generate_sample_lines(1000000);     -- 1M lines
-- -- SELECT populate_simplified_geometries();   -- Create simplified versions

-- -- To view statistics:
-- -- SELECT * FROM vector_data.statistics;

-- -- To manually vacuum and analyze:
-- -- VACUUM ANALYZE vector_data.polygons;
-- -- VACUUM ANALYZE vector_data.lines;