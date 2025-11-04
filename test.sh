#!/bin/bash

# GeoServer Vector Tile URL Troubleshooter
# This script tests different URL formats to find the working one

set -e

# Configuration
GEOSERVER_URL="http://localhost:8080/geoserver"
WORKSPACE="spatial_workspace"
LAYER="china_points"
GRIDSET="EPSG:900913"
Z=4
X=15
Y=5

echo "=========================================="
echo "GeoServer Vector Tile URL Tester"
echo "=========================================="
echo ""
echo "Testing layer: ${WORKSPACE}:${LAYER}"
echo "Tile coordinates: z=$Z, x=$X, y=$Y"
echo ""

# Test 1: Standard TMS with @pbf
echo "Test 1: TMS with @pbf format"
URL1="${GEOSERVER_URL}/gwc/service/tms/1.0.0/${WORKSPACE}:${LAYER}@${GRIDSET}@pbf/${Z}/${X}/${Y}.pbf"
echo "URL: $URL1"
if curl -s -o /dev/null -w "%{http_code}" "$URL1" | grep -q "200"; then
    echo "✅ SUCCESS - This URL works!"
    echo ""
else
    echo "❌ FAILED - HTTP $(curl -s -o /dev/null -w '%{http_code}' "$URL1")"
    echo ""
fi

# Test 2: TMS with full MIME type
echo "Test 2: TMS with full MIME type"
URL2="${GEOSERVER_URL}/gwc/service/tms/1.0.0/${WORKSPACE}:${LAYER}@${GRIDSET}@application/x-protobuf/${Z}/${X}/${Y}.pbf"
echo "URL: $URL2"
if curl -s -o /dev/null -w "%{http_code}" "$URL2" | grep -q "200"; then
    echo "✅ SUCCESS - This URL works!"
    echo ""
else
    echo "❌ FAILED - HTTP $(curl -s -o /dev/null -w '%{http_code}' "$URL2")"
    echo ""
fi

# Test 3: TMS with alternative MIME type
echo "Test 3: TMS with alternative MIME type"
URL3="${GEOSERVER_URL}/gwc/service/tms/1.0.0/${WORKSPACE}:${LAYER}@${GRIDSET}@application/vnd.mapbox-vector-tile/${Z}/${X}/${Y}.pbf"
echo "URL: $URL3"
if curl -s -o /dev/null -w "%{http_code}" "$URL3" | grep -q "200"; then
    echo "✅ SUCCESS - This URL works!"
    echo ""
else
    echo "❌ FAILED - HTTP $(curl -s -o /dev/null -w '%{http_code}' "$URL3")"
    echo ""
fi

# Test 4: TMS with mvt extension
echo "Test 4: TMS with .mvt extension"
URL4="${GEOSERVER_URL}/gwc/service/tms/1.0.0/${WORKSPACE}:${LAYER}@${GRIDSET}@pbf/${Z}/${X}/${Y}.mvt"
echo "URL: $URL4"
if curl -s -o /dev/null -w "%{http_code}" "$URL4" | grep -q "200"; then
    echo "✅ SUCCESS - This URL works!"
    echo ""
else
    echo "❌ FAILED - HTTP $(curl -s -o /dev/null -w '%{http_code}' "$URL4")"
    echo ""
fi

# Test 5: WMTS style
echo "Test 5: WMTS GetTile request"
URL5="${GEOSERVER_URL}/gwc/service/wmts?REQUEST=GetTile&SERVICE=WMTS&VERSION=1.0.0&LAYER=${WORKSPACE}:${LAYER}&STYLE=&TILEMATRIX=${GRIDSET}:${Z}&TILEMATRIXSET=${GRIDSET}&FORMAT=application/x-protobuf&TILECOL=${X}&TILEROW=${Y}"
echo "URL: $URL5"
if curl -s -o /dev/null -w "%{http_code}" "$URL5" | grep -q "200"; then
    echo "✅ SUCCESS - This URL works!"
    echo ""
else
    echo "❌ FAILED - HTTP $(curl -s -o /dev/null -w '%{http_code}' "$URL5")"
    echo ""
fi

# Test 6: Check GetCapabilities
echo "Test 6: Checking GeoWebCache Capabilities"
URL6="${GEOSERVER_URL}/gwc/service/wmts?REQUEST=GetCapabilities"
echo "URL: $URL6"
if curl -s "$URL6" | grep -q "${WORKSPACE}:${LAYER}"; then
    echo "✅ Layer found in capabilities"
    echo ""
    
    # Check available formats
    echo "Available formats for this layer:"
    curl -s "$URL6" | grep -A 10 "${WORKSPACE}:${LAYER}" | grep "Format" | head -5
    echo ""
else
    echo "❌ Layer not found in capabilities"
    echo ""
fi

# Test 7: Check tile layer configuration
echo "Test 7: Checking tile layer configuration"
URL7="${GEOSERVER_URL}/gwc/rest/layers/${WORKSPACE}:${LAYER}.xml"
echo "URL: $URL7"
if curl -s -u admin:geoserver "$URL7" 2>/dev/null | grep -q "application/.*protobuf"; then
    echo "✅ Vector tile format is configured"
    echo ""
    echo "Configured formats:"
    curl -s -u admin:geoserver "$URL7" 2>/dev/null | grep -o "application/[^<]*" | head -5
    echo ""
else
    echo "❌ Vector tile format may not be configured"
    echo ""
fi

echo "=========================================="
echo "Summary"
echo "=========================================="
echo ""
echo "If all tests failed, try these solutions:"
echo ""
echo "1. Enable vector tile format in GeoServer:"
echo "   - Go to Tile Caching > Tile Layers"
echo "   - Click on your layer"
echo "   - Add 'application/x-protobuf' format"
echo "   - Save"
echo ""
echo "2. Check GeoServer logs:"
echo "   docker logs geoserver 2>&1 | tail -50"
echo ""
echo "3. Verify the gridset exists:"
echo "   curl \"${GEOSERVER_URL}/gwc/rest/gridsets/EPSG:900913.xml\""
echo ""
echo "4. Use the working demo URL pattern instead"
echo ""