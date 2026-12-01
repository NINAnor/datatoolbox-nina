#! /usr/bin/bash

set -e
export FILENAME=$1

process_table() {
    export TABLENAME=$(echo $1 | xargs)
    if [ -z "${TABLENAME}" ]; then
        return
    fi
    echo "${TABLENAME}"
    mdb-json -U "${FILENAME}" "${TABLENAME}" > "${TABLENAME}.json"
    duckdb "${FILENAME}.duckdb" "$(envsubst <<'SQL'
create or replace table "$TABLENAME" AS SELECT * FROM read_ndjson("${TABLENAME}.json")
SQL
)"
    rm "${TABLENAME}.json"
    echo 'Inserted.'
}

export -f process_table

mdb-tables -T "${FILENAME}" | awk '{print $2" "$3}' | parallel -j1 process_table {1}
