-- location_name and region have no legitimate all-caps values (unlike
-- specialty), so initcap() here is safe. One duplicate location_id in the
-- raw extract disagrees only in casing (an ALL-CAPS re-send) — deduped by
-- preferring the row whose name isn't shouting.

with source as (

    select
        location_id,
        trim(location_name) as location_name,
        city,
        {{ title_case('trim(region)') }} as region,
        clinic_type,
        case
            when lower(trim(is_hospital_based)) in ('1', 'y', 'true') then true
            when lower(trim(is_hospital_based)) in ('0', 'n', 'false') then false
        end as is_hospital_based
    from {{ ref('raw_locations') }}

),

deduped as (

    select
        *,
        row_number() over (
            partition by location_id
            order by (location_name = upper(location_name)) asc
        ) as rn
    from source

)

select
    location_id,
    location_name,
    city,
    region,
    clinic_type,
    is_hospital_based
from deduped
where rn = 1
