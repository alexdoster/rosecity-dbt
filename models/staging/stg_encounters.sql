-- Cleans the raw encounter extract: mixed date formats, currency strings
-- ("$1,234.56") cast to numeric, encounter_type case standardized, wrvu
-- null-token collapse, and de-duplication of encounter_ids that were
-- re-sent in a later batch (keeps the latest extract_batch_date per
-- encounter_id — a real re-extract should win over the stale one).
--
-- Deliberately does NOT drop or correct the handful of negative-units
-- rows here — that's a data-quality signal, not a formatting problem, and
-- silently "fixing" it would hide a real extract issue. It's caught
-- instead by a warn-severity test (see _marts__schema.yml) so it surfaces
-- without blocking the build.

with source as (

    select * from {{ source('raw', 'raw_encounters') }}

),

typed as (

    select
        encounter_id,
        coalesce(
            try_strptime(trim(service_date), '%Y-%m-%d'),
            try_strptime(trim(service_date), '%m/%d/%Y'),
            try_strptime(trim(service_date), '%b %d, %Y')
        )::date as service_date,
        patient_id,
        npi,
        location_id,
        specialty_id,
        service_line_id,
        payer_id,
        {{ title_case('trim(encounter_type)') }} as encounter_type,
        cpt_code,
        cast(trim(cast(units as varchar)) as integer) as units,
        try_cast(
            case when lower(trim(wrvu)) in ('', 'null', 'n/a') then null else wrvu end
            as double
        ) as wrvu,
        cast(replace(replace(trim(charge_amount), '$', ''), ',', '') as double) as charge_amount,
        cast(extract_batch_date as date) as extract_batch_date
    from source

),

deduped as (

    select
        *,
        row_number() over (
            partition by encounter_id
            order by extract_batch_date desc
        ) as rn
    from typed

)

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
from deduped
where rn = 1
