#!/bin/bash

# Expected input:
# -d (database) target database for dbt

while getopts 'd:' opt
do
  case $opt in
    d) DATABASE=$OPTARG
  esac
done

declare -a SUPPORTED_DATABASES=("bigquery" "postgres" "databricks" "redshift" "snowflake" "spark_iceberg")

# set to lower case
DATABASE="$(echo "$DATABASE" | tr '[:upper:]' '[:lower:]')"

if [[ $DATABASE == "all" ]]; then
  DATABASES=( "${SUPPORTED_DATABASES[@]}" )
else
  DATABASES=( "$DATABASE" )
fi

for db in "${DATABASES[@]}"; do

  echo "Snowplow e-commerce integration tests: Seeding data"

  if [[ "$db" == "spark_iceberg" ]]; then
    # Glue model schemas do not exist until the first model run.
    dbt seed --cache-selected-only --full-refresh --target "$db" || exit 1
  else
    dbt seed --full-refresh --target "$db" || exit 1
  fi

  echo "Snowplow e-commerce integration tests: Execute models (no mobile) - run 0/4"

  dbt run --full-refresh --vars '{snowplow__allow_refresh: true, snowplow__backfill_limit_days: 30, snowplow__enable_mobile_events: false}' --target "$db" || exit 1

  echo "Snowplow e-commerce integration tests: Execute models - run 1/4"

  if [[ "${REQUIRE_V1_BOOTSTRAP:-false}" == "true" ]]; then
    if [[ -z "${DBT_INITIAL_RUN:-}" || ! -x "${DBT_INITIAL_RUN}" ]]; then
      echo "ERROR: REQUIRE_V1_BOOTSTRAP=true but DBT_INITIAL_RUN is unset or not executable."
      exit 1
    fi
    initial_version=$("${DBT_INITIAL_RUN}" --version 2>&1 || true)
    if ! echo "$initial_version" | grep -Eq "installed:[[:space:]]*1\." || echo "$initial_version" | grep -Eq "^dbt 2\."; then
      echo "ERROR: Expected DBT_INITIAL_RUN to be dbt Core 1.x, got:"
      echo "$initial_version"
      exit 1
    fi
  fi

  # The v2 jobs resume from a manifest and derived tables built with dbt v1.
  "${DBT_INITIAL_RUN:-dbt}" run --full-refresh --vars '{snowplow__allow_refresh: true, snowplow__backfill_limit_days: 30}' --target "$db" || exit 1

  for i in {2..4}
  do
    echo "Snowplow e-commerce integration tests: Execute models - run $i/4"

    dbt run --target "$db" || exit 1
  done

  echo "Snowplow e-commerce integration tests: Test models"

  dbt test --store-failures --target "$db" || exit 1

  echo "Snowplow e-commerce integration tests: All tests passed"

done
