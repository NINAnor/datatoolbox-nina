#!/bin/bash
set -euo pipefail

get_features_for_tippercanoe() {
    set -euo pipefail
    local source_file="$1"
    local layer_name="$2"
    local generate_labels="$3"
    geojson=/dev/null
    if [[ "$generate_labels" == "1" ]]; then
        geojson=$(mktemp)
        trap 'rm -f "$geojson"' EXIT
    fi
    # DuckDB needs the input again after the original features stream to Tippecanoe.
    ogr2ogr -of GeoJSONSeq -dsco RS=YES -t_srs EPSG:4326 \
        -mapFieldType Date=String /vsistdout/ "$source_file" "$layer_name" |
        tee "$geojson" |
        jq -c --arg layer "$layer_name" '.tippecanoe.layer = $layer'
    if [[ "$generate_labels" == "1" ]]; then
        duckdb -no-agent -init /dev/null -c "
            LOAD spatial;
            SET geometry_always_xy = true;
            COPY (
                SELECT * REPLACE (ST_PointOnSurface(geom) AS geom)
                FROM ST_Read('/vsistdin/')
            ) TO '/vsistdout/' WITH (FORMAT GDAL, DRIVER 'GeoJSONSeq');
        " < "$geojson" |
            jq -c --arg layer "${layer_name}_labels" '.tippecanoe.layer = $layer'
    fi
}
export -f get_features_for_tippercanoe

generate_labels=0
if [[ "${1:-}" == "--labels" ]]; then
    generate_labels=1
    shift
fi
source_file="$1"
if [[ "$generate_labels" == "1" ]]; then
    duckdb -no-agent -init /dev/null -c 'INSTALL spatial; LOAD spatial;'
fi
if full_path=$(realpath "$source_file" 2>/dev/null); then
    temporary=$(dirname "$full_path")
else
    temporary=$(pwd)
fi
ogrinfo -json "$source_file" | jq -r .layers[].name |
    parallel --line-buffer -- get_features_for_tippercanoe "$source_file" "{}" "$generate_labels" |
    tippecanoe --force -t "$temporary" -o "$temporary/$(basename "${source_file%.*}").pmtiles" \
        -zg --drop-densest-as-needed --extend-zooms-if-still-dropping -pk
