{% macro get_batch_size() %}
  {# Keep INSERT statements for the wide event seed within Redshift's limit. #}
  {% if target.type == 'redshift' %}
    {{ return(100) }}
  {% endif %}
  {{ return(adapter.dispatch('get_batch_size', 'dbt')()) }}
{% endmacro %}
