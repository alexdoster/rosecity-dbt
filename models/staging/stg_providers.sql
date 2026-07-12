-- Cleans the current provider extract: name casing, boolean normalization,
-- three different hire_date formats coalesced via try_strptime (returns
-- null on a format mismatch rather than erroring, so each attempt just
-- falls through to the next), null-token collapse ('', 'NULL', 'N/A' all
-- mean the same thing), and removal of one exact-duplicate row from a
-- repeated extract.
--
-- Deliberately NOT built on top of stg_providers_snapshot_source even
-- though the cleaning logic is identical — that model is parameterized by
-- a --vars flag for the SCD2 snapshot demo, and dim_provider (the
-- "current state" dimension everything else joins to) should never be
-- able to shift underneath a mart just because someone ran the snapshot
-- demo with a different var. A small amount of duplicated SQL here is the
-- price of that isolation.

with source as (

    select distinct * from {{ ref('raw_providers_extract1') }}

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
