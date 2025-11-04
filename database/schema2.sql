select generate_china_points(100000);

CREATE TABLE china_points (
    id SERIAL PRIMARY KEY,
    name VARCHAR(255),
    category VARCHAR(100),
    geom GEOMETRY(Point, 4326)
);

CREATE TABLE china_boundary (
    id SERIAL PRIMARY KEY,
    name VARCHAR(100),
    geom GEOMETRY(MultiPolygon, 4326)
);

CREATE OR REPLACE FUNCTION generate_china_points(num_points INTEGER)
RETURNS INTEGER AS $$
DECLARE
    china_boundary GEOMETRY;
    bbox_geom GEOMETRY;
    points_generated INTEGER := 0;
    random_point GEOMETRY;
    max_attempts INTEGER := num_points * 20;
    attempts INTEGER := 0;
BEGIN
    -- Get China boundary from your table
    SELECT geom INTO china_boundary FROM china_boundary LIMIT 1;

    IF china_boundary IS NULL THEN
        RAISE EXCEPTION 'China boundary not found. Please load boundary data first.';
    END IF;

    bbox_geom := ST_Envelope(china_boundary);

    WHILE points_generated < num_points AND attempts < max_attempts LOOP
        random_point := ST_SetSRID(
            ST_MakePoint(
                ST_XMin(bbox_geom) + random() * (ST_XMax(bbox_geom) - ST_XMin(bbox_geom)),
                ST_YMin(bbox_geom) + random() * (ST_YMax(bbox_geom) - ST_YMin(bbox_geom))
            ),
            4326
        );

        IF ST_Contains(china_boundary, random_point) THEN
            INSERT INTO china_points (name, category, geom)
            VALUES ('Point_' || points_generated, 'generated', random_point);
            points_generated := points_generated + 1;
        END IF;

        attempts := attempts + 1;
    END LOOP;

    RAISE NOTICE 'Generated % points in % attempts', points_generated, attempts;
    RETURN points_generated;
END;
$$ LANGUAGE plpgsql;

select * from china_points;