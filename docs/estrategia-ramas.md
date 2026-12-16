# Estrategia de ramas y control de versiones

## Modelos de ramificación considerados

| Modelo | Cómo funciona | Cuándo conviene | Desventajas |
| --- | --- | --- | --- |
| **Git Flow** | Dos ramas permanentes (`main` y `develop`) y ramas temporales `feature/*`, `release/*` y `hotfix/*` | Proyectos con versiones planificadas, varios ambientes y necesidad de corregir producción sin arrastrar trabajo a medio terminar | Más ramas y merges; requiere disciplina para volver a integrar los hotfix en `develop` |
| **GitHub Flow** | Una sola rama permanente (`main`) y ramas cortas por cambio con Pull Request | Equipos pequeños con despliegue continuo desde `main` | No separa lo que está "en integración" de lo que está en producción |
| **Trunk-based** | Todos integran en `main` (trunk) varias veces al día, con ramas de horas y *feature flags* | Equipos maduros, con muchas pruebas automatizadas y despliegues muy frecuentes | Exige feature flags y una suite de pruebas muy confiable; un error llega rápido a producción |

## Estrategia elegida: Git Flow simplificado

```text
feature/*  ──PR──▶  develop  ──PR (release)──▶  main  ──▶ Deploy EC2 + EKS
                       ▲                          │
                       └────── merge de vuelta ───┤
hotfix/*  ─────────────────────PR────────────────▶┘
```

| Rama | Tipo | Propósito | Se crea desde | Se integra en | Qué corre en el pipeline |
| --- | --- | --- | --- | --- | --- |
| `main` | Permanente, protegida | Código en producción. Cada merge despliega en AWS EC2 y EKS | — | — | Todas las etapas (0 a 7), con aprobación del revisor antes de desplegar |
| `develop` | Permanente | Integración de funcionalidades terminadas; base de la siguiente versión | `main` | `main` (PR de release) | Auditoría, Snyk, pruebas, Docker, aceptación y publicación en Docker Hub |
| `feature/<descripcion>` | Temporal | Una funcionalidad o mejora | `develop` | `develop` (PR) | En el PR: auditoría, Snyk, pruebas, Docker y aceptación |
| `hotfix/<descripcion>` | Temporal | Corrección urgente de algo que ya está en producción | `main` | `main` (PR) y luego `develop` | En el PR: todas las etapas de validación, incluido SonarCloud |
| `dependabot/*` | Temporal (automática) | Actualizaciones de dependencias | `develop` | `develop` (PR) | Igual que un `feature/*` |

No usamos ramas `release/*` porque `develop` cumple ese papel: el PR `develop → main` es la "liberación".

### Justificación de la elección

<!-- Esta sección la redacta el equipo, sin IA (pauta de la EFT). -->

## Convenciones

### Nombres de ramas

- En minúsculas y con guiones: `feature/autoscaling-hpa`, `hotfix/timeout-gateway`.
- Una rama por cambio; se elimina después del merge.

### Mensajes de commit (Conventional Commits)

```text
<tipo>(<alcance opcional>): <descripción en imperativo>

<cuerpo: qué se hizo, por qué y qué decisión se tomó>
```

| Tipo | Uso |
| --- | --- |
| `feat` | Funcionalidad nueva |
| `fix` | Corrección de un error |
| `ci` | Cambios en el pipeline de GitHub Actions |
| `build` | Dockerfile, Maven, Docker Compose |
| `docs` | Documentación |
| `test` | Pruebas nuevas o modificadas |
| `chore` | Mantenimiento (dependencias, limpieza) |

Ejemplo:

```text
feat(k8s): autoscaling horizontal con HPA

Se agregan HPA para api-gateway, frontend y los microservicios,
escalando por CPU al 70 %. Eureka y PostgreSQL quedan fuera porque
son el registro de servicios y la base con estado.
```

### Pull Requests

- Todo cambio entra por Pull Request; `main` no acepta push directo.
- El PR usa la plantilla `.github/pull_request_template.md`: qué cambia, por qué y cómo se probó.
- Para hacer merge, los checks obligatorios deben estar en verde (auditoría, Snyk, pruebas, SonarCloud, Docker y aceptación).
- `CODEOWNERS` asigna la revisión de los cambios.

## Reglas en GitHub (gobernanza)

| Regla | Dónde | Efecto |
| --- | --- | --- |
| Branch protection en `main` | Settings → Branches | Sin push directo ni force push; los checks obligatorios deben pasar; también aplica a administradores |
| Environments `production` y `produccion-eks` con revisor requerido | Settings → Environments | El pipeline se detiene antes de desplegar hasta que un revisor apruebe el despliegue |
| Secretos en GitHub Secrets | Settings → Secrets | Ninguna credencial queda en el código (lo verifica Gitleaks y el control C04) |

## Flujo de trabajo con comandos

### Nueva funcionalidad (feature)

```bash
git switch develop
git pull origin develop
git switch -c feature/autoscaling-hpa
# ... cambios ...
git add k8s/hpa.yaml k8s/kustomization.yaml
git commit -m "feat(k8s): autoscaling horizontal con HPA"
git push -u origin feature/autoscaling-hpa
gh pr create --base develop --title "feat(k8s): autoscaling horizontal con HPA"
# checks en verde -> merge del PR
git switch develop && git pull origin develop
git branch -d feature/autoscaling-hpa
```

### Liberación a producción (release)

```bash
gh pr create --base main --head develop --title "release: <resumen de la versión>"
# checks en verde -> merge -> el pipeline pide aprobación y despliega en EC2 y EKS
git tag -a v4.0.0 -m "EFT: <resumen>" origin/main
git push origin v4.0.0
```

### Corrección urgente (hotfix)

```bash
git switch main
git pull origin main
git switch -c hotfix/<descripcion>
# ... corrección ...
git commit -am "fix: <descripción>"
git push -u origin hotfix/<descripcion>
gh pr create --base main --title "fix: <descripción>"
# merge a main (despliega) y luego se lleva la corrección a develop:
git switch develop && git pull origin develop
git merge origin/main
git push origin develop
```

## Trazabilidad

Cada cambio en producción se puede seguir de punta a punta:

1. **Commit** con mensaje convencional en una rama `feature/*` o `hotfix/*`.
2. **Pull Request** con descripción, checks y revisión.
3. **Ejecución del pipeline** asociada al commit (GitHub Actions).
4. **Imágenes** etiquetadas con el SHA del commit en Docker Hub y ECR.
5. **Deployment** en EKS anotado con el commit (`kubectl rollout history`).
6. **Métrica** `biblioteca_ci_info` en Prometheus con el commit desplegado.
