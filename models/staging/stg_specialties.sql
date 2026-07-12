-- Specialty names include legitimate all-caps acronyms (OBGYN, ENT), so
-- this deliberately does NOT blind-initcap() the name — that would corrupt
-- real values. Instead it resolves the messy re-extract duplicate by
-- picking whichever casing is more common per specialty_id, which is safe
-- because the corruption only ever affects a minority of rows.

with source as (

    select
        specialty_id,
        trim(specialty_name) as specialty_name
    from {{ ref('raw_specialties') }}

),

counted as (

    select
        specialty_id,
        specialty_name,
        count(*) as name_frequency
    from source
    group by specialty_id, specialty_name

),

ranked as (

    select
        specialty_id,
        specialty_name,
        row_number() over (
            partition by specialty_id
            order by name_frequency desc, specialty_name
        ) as rn
    from counted

)

select
    specialty_id,
    specialty_name
from ranked
where rn = 1
