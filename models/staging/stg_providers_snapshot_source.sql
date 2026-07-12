-- Same cleaning logic as any other staging model, but parameterized by
-- the `provider_extract` var so it can point at either simulated extract
-- run (raw_providers_extract1 or raw_providers_extract2). This is what
-- drives both stg_providers (the "current" dimension, always defaulted to
-- extract1) and the provider_snapshot SCD2 table, which is built by
-- re-running this model against extract1, snapshotting, then re-running
-- it against extract2 and snapshotting again — see dbt/README.md for the
-- exact two-run sequence.

{% set seed_name = var('provider_extract', 'raw_providers_extract1') %}

with source as (

    select distinct * from {{ ref(seed_name) }}

),

cleaned as (

    select
        npi,
        {{ title_case('trim(provider_name)') }} as provider_name,
        trim(specialty_id) as specialty_id,
        nullif(lower(trim(credential)), 'null') as credential_step1,
        cast(trim(cast(fte as varchar)) as double) as fte,
        case
            when lower(trim(is_active)) in ('1', 'y', 'true') then true
            when lower(trim(is_active)) in ('0', 'n', 'false') then false
        end as is_active,
        coalesce(
            try_strptime(trim(hire_date), '%Y-%m-%d'),
            try_strptime(trim(hire_date), '%m/%d/%Y'),
            try_strptime(trim(hire_date), '%b %d, %Y')
        )::date as hire_date,
        primary_location_id
    from source

)

select
    npi,
    provider_name,
    specialty_id,
    case
        when credential_step1 in ('n/a', '') then null
        else upper(credential_step1)
    end as credential,
    fte,
    is_active,
    hire_date,
    primary_location_id
from cleaned
