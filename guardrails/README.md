# Protecciones (guardrails)

Cada fichero `.yaml` de esta carpeta es una regla que la CI comprueba en cada Pull Request
(`ci/check_guardrails.py`) contra el plan de Terraform. Si el plan viola alguna regla, el job falla.

En la línea base no hay ninguna regla.
