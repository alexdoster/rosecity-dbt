-- Incremental fact keyed on encounter_id, watermarked on
-- extract_batch_date. First run loads whatever is in the source at that
-- point; subsequent runs only pull rows from a batch newer than what's
-- already loaded, and merge (not append) on encounter_id — so an
-- encounter re-sent in a later batch updates the existing row instead of
-- creating a duplicate. See dbt/README.md for the two-run demo that
-- exercises this (swap in data_raw/raw_encounters_full.csv and re-run).

{{
    config(
        materialized='incremental',
        unique_key='encounter_id',
        incremental_strategy='merge'
    )
}}

select
    encounter_id,
    service_date,
    patient_id,
    npi,
    location_id,
    specialty_id,
    service_line_id,
    payer_id,
    encounter_type,
    cpt_code,
    units,
    wrvu,
    charge_amount,
    extract_batch_date
from {{ ref('stg_encounters') }}

{% if is_incremental() %}
where extract_batch_date > (select max(extract_batch_date) from {{ this }})
{% endif %}
