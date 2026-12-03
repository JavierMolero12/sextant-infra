# sextant-infra

Infraestructura de demo para sextant, el agente que detecta drift de Terraform en AWS.

## bootstrap/

Crea una sola vez el bucket del state (`sextant-tfstate-<account_id>`, versionado, cifrado y privado), el proveedor OIDC de GitHub y los tres roles (`sextant-readonly`, `sextant-ci-plan`, `sextant-ci-apply`). Los roles de CI solo confían en el `sub` inmutable que GitHub firma para este repo (`repo:<owner>@<owner_id>/<repo>@<repo_id>:…`, variable `github_sub_prefix`): si el repo se borrara y otro se creara con el mismo nombre, tendría otro id y ningún acceso. Lo aplica Javier a mano con el perfil `sextant-admin`: `terraform -chdir=bootstrap init` y después `apply`. Su state es local (`bootstrap/terraform.tfstate`), no se sube a Git y vive solo en el portátil de Javier.

## envs/demo/

El entorno de demo: un security group `web` sin reglas y un bucket `sextant-demo-datos-<account_id>` con versionado suspendido. El backend S3 es parcial (el nombre del bucket lleva el id de cuenta y no se guarda en el repo), así que se inicializa con `terraform -chdir=envs/demo init -backend-config="bucket=<state_bucket>"`, usando el valor de la salida `state_bucket` del bootstrap.

## guardrails/

Reglas `.yaml` que la CI comprueba en cada Pull Request contra el plan. En la línea base no hay ninguna.

## ci/

`check_guardrails.py` lee el plan en JSON y falla si algún security group abre un puerto a una red prohibida por una regla; sus tests están en `test_check_guardrails.py`.

## .github/workflows/

`plan.yml` se ejecuta en cada PR: formato, validación, plan con el rol de solo lectura (`sextant-ci-plan`), tests, protecciones y un comentario en el PR. `apply.yml` se ejecuta en cada push a `main` y aplica con `sextant-ci-apply`. Variables del repositorio necesarias: `AWS_PLAN_ROLE_ARN`, `AWS_APPLY_ROLE_ARN` y `TF_STATE_BUCKET`.

`main` está protegida por un *ruleset*: todo cambio entra por Pull Request, así que nada llega a AWS sin pasar antes por el plan y las protecciones.
