select
    location_id,
    location_name,
    city,
    region,
    clinic_type,
    is_hospital_based
from {{ ref('stg_locations') }}
