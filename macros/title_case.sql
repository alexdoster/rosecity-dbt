{#
    DuckDB has no built-in initcap()/title-case function (ICU extension
    doesn't provide one either, unlike Postgres/Snowflake). This splits on
    spaces, upper-cases the first character of each word, and rejoins —
    good enough for the person names, regions, and encounter types in this
    project. Deliberately not used on specialty_name, which contains
    legitimate all-caps acronyms (OBGYN, ENT) that a blind title-case
    would corrupt — see stg_specialties.sql for that column's approach.
#}
{% macro title_case(column) %}
    array_to_string(
        list_transform(
            string_split(lower({{ column }}), ' '),
            x -> upper(substr(x, 1, 1)) || substr(x, 2)
        ),
        ' '
    )
{% endmacro %}
