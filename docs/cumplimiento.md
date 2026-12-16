# Políticas de cumplimiento y auditoría

Este documento describe las políticas de seguridad, calidad y gobernanza que el pipeline aplica de forma automática, y cómo se demuestra que el pipeline se detiene ante una falla crítica.

## Dónde se aplica cada política

```mermaid
flowchart LR
    PR[Pull Request a main] --> A0[0. Auditoría]
    A0 --> S1[1. Snyk]
    S1 --> T2[2. Pruebas + JaCoCo]
    T2 --> Q3[3. SonarCloud]
    Q3 --> D4[4. Docker]
    D4 --> A5[5. Aceptación]
    A5 --> BP{Branch protection<br/>todos los checks en verde}
    BP -->|sí| M[Merge a main]
    BP -->|no| X[Merge bloqueado]
    M --> AP{Aprobación del revisor<br/>GitHub Environments}
    AP --> E6[6. Deploy EC2]
    AP --> E7[7. Deploy EKS]
```

| Etapa | Herramienta | Política | Qué detiene el pipeline |
| --- | --- | --- | --- |
| 0 | **Gitleaks** | Ningún secreto en el código | Cualquier contraseña, token o clave detectada |
| 0 | **Hadolint** | Dockerfiles con buenas prácticas | Cualquier advertencia (salvo DL3008, justificada en `.hadolint.yaml`) |
| 0 | **kubeconform** | Manifiestos de Kubernetes válidos | Un recurso que no cumple el esquema de Kubernetes 1.31 |
| 0 | **Auditoría propia** | 13 controles (tabla siguiente) | Cualquier control en FALLA |
| 1 | **Snyk** | Sin vulnerabilidades críticas en dependencias | Una vulnerabilidad crítica sin excepción vigente |
| 2 | **JUnit + JaCoCo** | Pruebas en verde y 80 % de cobertura en servicios | Una prueba fallida o cobertura bajo el mínimo |
| 3 | **SonarCloud** | Quality Gate *Sonar way* | Nuevos bugs, vulnerabilidades, duplicación o cobertura insuficiente |
| 4 | **Docker** | Pruebas dentro del contenedor e imágenes multistage que compilan | Una prueba fallida o un error de build |
| 4 | **Trivy** | Imágenes sin vulnerabilidades críticas con parche | Una vulnerabilidad crítica sin excepción en `.trivyignore` |
| 5 | **Pruebas de aceptación** | El sistema completo cumple el flujo de usuario | Cualquier criterio de aceptación en falla |
| 6-7 | **GitHub Environments** | Despliegue aprobado por un revisor | Sin aprobación no se despliega |
| — | **Branch protection** | `main` solo cambia por PR con todos los checks en verde | Merge directo, force push o borrado de la rama |
| — | **Dependabot** | Revisión semanal de dependencias | Abre PRs que pasan por todo el pipeline |

## Auditoría automatizada

[`scripts/auditoria-cumplimiento.sh`](../scripts/auditoria-cumplimiento.sh) corre en la etapa 0, genera el artefacto `reporte-auditoria` y publica la tabla en el resumen de cada ejecución.

| ID | Control | Norma o buena práctica |
| --- | --- | --- |
| C01 | Documentación de operación y contribución (README, LICENSE, CONTRIBUTING, CODE_OF_CONDUCT, CHANGELOG) | ISO 27001 A.5.37 |
| C02 | Gestión de cambios: CODEOWNERS y plantilla de Pull Request | ISO 27001 A.8.32 |
| C03 | Sin archivos de credenciales versionados (`.env`, `.pem`, `.key`) | OWASP ASVS V14.3 |
| C04 | Contraseñas y claves de Spring leídas desde variables de entorno | OWASP Top 10 A07 |
| C05 | Docker Compose sin contraseñas por defecto | CIS Docker 4.10 |
| C06 | Imagen de los microservicios con usuario no root | CIS Docker 4.1 |
| C07 | Imágenes de terceros con versión fija (sin `latest`) | CIS Docker 4.2 / SLSA |
| C08 | Límite de memoria en todos los contenedores | CIS Docker 5.10 |
| C09 | Manifiestos K8s con límites de recursos y sondas de salud | CIS Kubernetes 5.7 |
| C10 | Umbrales de calidad activos (JaCoCo ≥ 80 % y Quality Gate bloqueante) | ISO 25010 / ISO 27001 A.8.29 |
| C11 | Excepciones de `.snyk` con fecha de vencimiento vigente | ISO 27001 A.8.8 |
| C12 | Escaneo continuo de dependencias (Dependabot) | OWASP Top 10 A06 |
| C13 | Rama `main` protegida | ISO 27001 A.8.4 |

Se puede ejecutar en local con:

```bash
bash scripts/auditoria-cumplimiento.sh
```

## Branch protection en `main`

[`scripts/proteger-rama-main.sh`](../scripts/proteger-rama-main.sh) configura la protección con la API de GitHub:

- Solo se integra por Pull Request.
- Checks obligatorios: Auditoría, Snyk, Pruebas + JaCoCo, SonarCloud y Docker.
- Conversaciones del PR resueltas antes del merge.
- Sin force push ni borrado de la rama.
- Las reglas también aplican a los administradores.

El control **C13** de la auditoría verifica en cada ejecución que la protección siga activa.

## Demostración: el pipeline se detiene ante fallas críticas

[`scripts/demo-falla.sh`](../scripts/demo-falla.sh) crea una rama desde `develop` con una falla intencional y abre un Pull Request a `main`:

| Comando | Falla introducida | Etapa que la detiene |
| --- | --- | --- |
| `bash scripts/demo-falla.sh secreto` | Contraseña escrita en `ms-catalogo/application.yml` | **0. Auditoría** (control C04) |
| `bash scripts/demo-falla.sh dependencia` | `log4j-core 2.14.1` (Log4Shell, CVE-2021-44228, crítica) | **1. Snyk** |
| `bash scripts/demo-falla.sh prueba` | Una prueba de `UsuarioServiceTest` espera un resultado incorrecto | **2. Pruebas + JaCoCo** |

En los tres casos:

- Las etapas siguientes quedan en *skipped*.
- **No se construyen imágenes ni se despliega.**
- La **branch protection impide el merge** del PR.

Después de revisar el resultado, el PR se cierra con `gh pr close <número> --delete-branch`.

### Bloqueo real: vulnerabilidades críticas nuevas (PR #17)

El primer pipeline del Pull Request de la EP3 ([#17](https://github.com/lBlackDevDUOC/biblioteca-springboot-devops/pull/17)) se detuvo en **1. Snyk**: entre la EP2 y la EP3 se publicaron vulnerabilidades críticas nuevas en dependencias que antes estaban limpias. Las etapas siguientes quedaron en *skipped*, nada se desplegó y la branch protection bloqueó el merge.

| Hallazgo | Decisión |
| --- | --- |
| PostgreSQL JDBC 42.7.12: 4 críticas (SQL Injection, Failing Open, NUL byte) | **Corregido:** actualización a 42.7.15 |
| Spring Security 6.5.11: Eval Injection (CVE-2026-59273) | **Excepción temporal** hasta el 2026-12-31: arreglo solo en Spring Security 7 |
| Spring Boot 3.5.15: rutas no canónicas en autorización (CVE-2026-59414, 2 alertas) | **Excepción temporal** hasta el 2026-12-31: arreglo solo en Spring Boot 4 |
| Spring Boot Actuator 3.5.15: función crítica sin autenticación (CVE-2026-59411) | **Excepción temporal** hasta el 2026-12-31: arreglo solo en Spring Boot 4 |

Cada excepción está en [`.snyk`](../.snyk) con su mitigación (puertos no publicados, Actuator limitado a `health`, `info` y `prometheus` en `prod`). El control **C11** de la auditoría hace fallar el pipeline cuando una excepción vence, lo que obliga a volver a revisarla. La migración a Spring Boot 4 queda como deuda técnica para cerrarlas de forma definitiva.

Además, el primer push de la EP3 a `dev` se detuvo en **0. Auditoría** porque el control **C13** detectó que `main` aún no tenía branch protection.

### Evidencia de las demostraciones

| Demostración | Pull Request | Ejecución | Resultado |
| --- | --- | --- | --- |
| Credencial escrita | [#19](https://github.com/lBlackDevDUOC/biblioteca-springboot-devops/pull/19) | [run](https://github.com/lBlackDevDUOC/biblioteca-springboot-devops/actions/runs/46199628272) | Detenido en **0. Auditoría**: control C04 en FALLA (`ms-catalogo/src/main/resources/application.yml:13`) |
| Dependencia crítica | [#20](https://github.com/lBlackDevDUOC/biblioteca-springboot-devops/pull/20) | [run](https://github.com/lBlackDevDUOC/biblioteca-springboot-devops/actions/runs/46199646536) | Detenido en **1. Snyk**: *Remote Code Execution* crítica en `log4j-core@2.14.1` (Log4Shell) |
| Prueba fallida | [#21](https://github.com/lBlackDevDUOC/biblioteca-springboot-devops/pull/21) | [run](https://github.com/lBlackDevDUOC/biblioteca-springboot-devops/actions/runs/46199662596) | Detenido en **2. Pruebas**: `UsuarioServiceTest.findAllDevuelveTodosLosUsuarios` (`expected: <3> but was: <2>`) |

En los tres casos las etapas siguientes quedaron en *skipped*, no se construyeron imágenes ni se desplegó, y la branch protection dejó el merge **bloqueado**. Los Pull Requests se cerraron sin integrar.
