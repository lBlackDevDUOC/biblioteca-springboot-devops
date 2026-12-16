# Changelog

Este archivo registra los cambios relevantes del proyecto organizados por versión.

## [4.0.0] - 2026-12-16 - Evaluación Final Transversal

### Added
- Estrategia Git Flow (`main`, `develop`, `feature/*`, `hotfix/*`) documentada en `docs/estrategia-ramas.md`, con comparación de modelos y convenciones.
- Etapa `pruebas` en el Dockerfile: JUnit + JaCoCo de todos los módulos dentro de un contenedor.
- Escaneo de imágenes con Trivy (`.trivyignore` con las mismas excepciones de `.snyk`).
- Publicación de las imágenes en Docker Hub en cada push a `develop` y `main`.
- Etapa 5 del pipeline: pruebas de aceptación del sistema completo (`scripts/pruebas-aceptacion.sh`).
- Autoscaling horizontal (`k8s/hpa.yaml`) y metrics-server en EKS.
- Revisor obligatorio en los GitHub Environments `production` y `produccion-eks`.

### Changed
- Rama `dev` renombrada a `develop`; el pipeline corre en push a `develop` y en PR a `develop` y `main`.
- Los deploys pasan a ser las etapas 6 (EC2) y 7 (EKS) y dependen de las pruebas de aceptación.
- SonarCloud corre solo en los PR hacia `main` y en `main`.

## [3.0.0] - 2026-11-28 - Evaluación Parcial 3: observabilidad y cumplimiento

### Added
- Métricas Prometheus (`micrometer-registry-prometheus`, `/actuator/prometheus`) en los 5 microservicios.
- Stack de observabilidad en Docker Compose: Prometheus, Grafana, Loki, Alloy, Pushgateway y node-exporter (`observabilidad/`).
- Dashboard de Grafana *Biblioteca - Observabilidad y CI/CD* con métricas de la aplicación, del servidor y del pipeline.
- 5 reglas de alerta en Prometheus.
- `scripts/metricas-ci.sh`: cobertura, pruebas, tiempo de despliegue y lead time enviados al Pushgateway.
- Agente de Amazon CloudWatch (`deploy/cloudwatch-agent.json`) instalado por el pipeline.
- Manifiestos de Kubernetes (`k8s/`) para EKS con Istio, Kiali, Prometheus, Grafana y Jaeger.
- Etapa 0 de auditoría: Gitleaks, Hadolint, kubeconform y `scripts/auditoria-cumplimiento.sh` (13 controles).
- Etapa 6 del pipeline: deploy en EKS con imágenes en ECR etiquetadas por commit.
- `.github/CODEOWNERS`, plantilla de Pull Request, `scripts/proteger-rama-main.sh` y `scripts/demo-falla.sh`.
- Documentación en `docs/observabilidad.md` y `docs/cumplimiento.md`.

### Fixed
- Login con credenciales inválidas, cuenta desactivada o bloqueada respondía 500; ahora responde 401 con el mensaje correspondiente.
- Clave de prueba escrita en el workflow reemplazada por credenciales aleatorias generadas en cada ejecución.

## [2.0.0] - 2026-10-31 - Evaluación Parcial 2: pipeline CI/CD

### Added
- Pipeline `ci-cd.yml`: Snyk → pruebas JUnit + JaCoCo → SonarCloud → Docker multistage → deploy en AWS EC2.
- Pruebas unitarias con Mockito para `AuthService`, `UsuarioService`, `RecursoFisicoService` y `LibroProyeccionService` (71 pruebas en total).
- Perfil de pruebas con H2 en memoria (`application-test.yml`).
- JaCoCo con reporte XML/HTML y mínimo de 80 % de cobertura en la capa de servicios.
- Configuración de SonarCloud en el `pom.xml` con Quality Gate bloqueante.
- Dependabot para Maven, Docker y GitHub Actions.
- Política `.snyk` con excepción justificada y fecha de vencimiento.
- Buildx y swap de 2 GB en el User Data de EC2.

### Changed
- Contraseña de PostgreSQL y clave JWT leídas desde variables de entorno.
- H2 con scope `test`.
- Imagen de runtime Java ejecutada con un usuario sin privilegios.
- Spring Cloud 2025.0.3 y versiones parchadas de Tomcat (10.1.61), Netty, Jackson, httpclient5, Logback, PostgreSQL, BouncyCastle y dependencias de Eureka.
- Snyk escanea los 7 módulos y bloquea con severidad crítica; las altas quedan como alerta (reporte y monitoreo continuo).

### Fixed
- Esquema SQL con `BIGSERIAL`/`BIGINT` para coincidir con las entidades `Long` (los microservicios no arrancaban con `ddl-auto: validate`).
- `.env.example` ahora se versiona (el `.gitignore` lo excluía).

## [Unreleased]

### Added
- Documentación estándar del repositorio en Markdown.
- Workflow de GitHub Actions para validar Pull Requests y desplegar `main` en AWS EC2.
- Scripts de apoyo para preparar y reiniciar el entorno del laboratorio.
- Vista web `frontend/` para visualizar los cambios desplegados en AWS.
- Publicación automática de la vista web mediante Apache.
- Proxy de Apache hacia el API Gateway para comprobar su estado desde el navegador.

## [0.1.0] - 2026-08-28

### Added
- Proyecto Biblioteca con arquitectura de microservicios Spring Boot.
- Eureka Server.
- Microservicios de usuarios, catálogo y recursos.
- API Gateway.
- Scripts SQL para bases de datos PostgreSQL.

> En un proyecto real se recomienda actualizar este archivo en cada versión publicada y describir cambios que afecten a usuarios, operación o compatibilidad.

## [Semana 2 - Docker Compose]

- Se agrega `docker-compose.yml` para orquestar el proyecto completo.
- Se agrega PostgreSQL 16 como contenedor con volumen persistente.
- Se agregan `healthcheck` y `depends_on` con `condition: service_healthy`.
- Se agrega una red interna para resolución por nombre de servicio.
- Se agregan límites de CPU y memoria para fines didácticos.
- Se agrega Dockerfile Multi-stage reutilizable para los módulos Java.
- Se agrega Nginx como contenedor del frontend y reverse proxy al API Gateway.
- Se actualiza GitHub Actions para validar y desplegar mediante Docker Compose.
- EC2 ahora requiere Docker y Docker Compose; Java/Maven/BD/Nginx quedan dentro de contenedores.
