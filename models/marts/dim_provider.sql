-- Current-state provider dimension. provider_key is a surrogate key
-- (dbt_utils.generate_surrogate_key) kept separate from the natural key
-- (npi) — standard Kimball practice so downstream facts and the SCD2
-- snapshot aren't coupled to the source system's identifier scheme.
-- Full change history lives in the provider_snapshot (see snapshots/),
-- not here — this model is deliberately "as of now" only.

with providers as (
    select * from {{ ref('stg_providers') }}
),

specialties as (
    select * from {{ ref('dim_specialty') }}
),

locations as (
    select * from {{ ref('dim_location') }}
)

select
    {{ dbt_utils.generate_surrogate_key(['providers.npi']) }} as provider_key,
    providers.npi,
    providers.provider_name,
    providers.specialty_id,
    specialties.specialty_name,
    providers.credential,
    providers.fte,
    providers.is_active,
    providers.hire_date,
    providers.primary_location_id,
    locations.location_name as primary_location_name
from providers
left join specialties on providers.specialty_id = specialties.specialty_id
left join locations on providers.primary_location_id = locations.location_id
