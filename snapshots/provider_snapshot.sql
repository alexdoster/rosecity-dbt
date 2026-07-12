-- SCD Type 2 history of the provider roster. Tracks specialty, primary
-- location, active status, FTE, and credential changes over time via
-- dbt's check strategy — each run compares the current state of
-- stg_providers_snapshot_source against the last-recorded snapshot row
-- per npi and opens a new history row (with dbt_valid_from/dbt_valid_to)
-- whenever one of the watched columns has changed.
--
-- To see real history rather than a single point-in-time load, run this
-- twice against the two simulated extracts (see dbt/README.md):
--
--   dbt run --select stg_providers_snapshot_source --vars '{provider_extract: raw_providers_extract1}'
--   dbt snapshot
--   dbt run --select stg_providers_snapshot_source --vars '{provider_extract: raw_providers_extract2}'
--   dbt snapshot

{% snapshot provider_snapshot %}

{{
    config(
        target_schema='snapshots',
        unique_key='npi',
        strategy='check',
        check_cols=['specialty_id', 'primary_location_id', 'is_active', 'fte', 'credential']
    )
}}

select * from {{ ref('stg_providers_snapshot_source') }}

{% endsnapshot %}
