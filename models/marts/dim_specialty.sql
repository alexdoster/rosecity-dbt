select
    specialty_id,
    specialty_name
from {{ ref('stg_specialties') }}
