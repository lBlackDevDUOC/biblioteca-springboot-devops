# Biblioteca Spring Boot 📚

[![Biblioteca CI-CD](https://github.com/lBlackDevDUOC/biblioteca-springboot-devops/actions/workflows/ci-cd.yml/badge.svg)](https://github.com/lBlackDevDUOC/biblioteca-springboot-devops/actions/workflows/ci-cd.yml)
[![Quality Gate](https://sonarcloud.io/api/project_badges/measure?project=lBlackDevDUOC_biblioteca-springboot-devops&metric=alert_status)](https://sonarcloud.io/summary/new_code?id=lBlackDevDUOC_biblioteca-springboot-devops)

Sistema de biblioteca construido con una **arquitectura de microservicios en Spring Boot**: usuarios, catálogo de libros y recursos físicos, con un API Gateway, descubrimiento de servicios con Eureka, PostgreSQL y una vista web.

Lo uso para las **Evaluaciones Parciales 2 y 3 y la Evaluación Final Transversal de Ingeniería DevOps (DOY0101)**. El foco está en automatizar todo el ciclo de vida del proyecto: cada cambio pasa por auditoría de cumplimiento, análisis de seguridad, pruebas unitarias con cobertura, análisis de calidad, construcción de imágenes Docker y despliegue automático en AWS (EC2 con Docker Compose y EKS con Kubernetes). Una vez desplegado, el sistema se monitorea con Prometheus, Grafana, Loki, CloudWatch y Kiali.

**Documentación:**

- [docs/estrategia-ramas.md](docs/estrategia-ramas.md): modelos de ramificación, estrategia Git Flow, convenciones de commits y PR, y flujo con comandos.
- [docs/observabilidad.md](docs/observabilidad.md): monitoreo, logs, dashboard, alertas y decisiones técnicas.
- [docs/cumplimiento.md](docs/cumplimiento.md): políticas de cumplimiento, auditoría automatizada y demostración de que el pipeline se detiene.

## Arquitectura

| Servicio | Función | Puerto |
| --- | --- | ---: |
| `frontend` | Nginx: vista web y proxy hacia el API Gateway | 80 |
| `api-gateway` | Punto de entrada único a los microservicios | 9000 |
| `eureka` | Descubrimiento de servicios | 8761 |
| `ms-usuarios` | Usuarios y autenticación con JWT | 9001 |
| `ms-catalogo` | Catálogo de libros y categorías | 9002 |
| `ms-recursos` | Recursos físicos (libros, notebooks, tablets…) | 9003 |
| `postgres` | PostgreSQL 16, una base de datos por microservicio | 5432 (interno) |
| `common` | Librería compartida: seguridad JWT y manejo de errores | — |

```mermaid
flowchart LR
    U[Usuario] -->|:80| F[frontend<br/>Nginx]
    F -->|/api| G[api-gateway]
    G --> MU[ms-usuarios]
    G --> MC[ms-catalogo]
    G --> MR[ms-recursos]
    MU & MC & MR --> P[(PostgreSQL)]
    MU & MC & MR & G -.registro.-> E[eureka]
```

Todos los servicios corren como contenedores en una sola instancia EC2, orquestados con Docker Compose. Solo el puerto 80 (y opcionalmente 8761 para ver Eureka) queda expuesto a Internet; PostgreSQL y los microservicios se comunican por la red interna de Docker.

## Flujo CI/CD

```text
feature/* ──► PR ──► develop ──► PR ──► main ──► aprobación ──► AWS (EC2 + EKS)
hotfix/*  ──► PR ──────────────────────► main
```

El pipeline está en [`.github/workflows/ci-cd.yml`](.github/workflows/ci-cd.yml) y sigue este orden:

| # | Etapa | Qué hace | Si falla… |
| --- | --- | --- | --- |
| 0 | **Auditoría de cumplimiento** | Gitleaks (secretos), Hadolint (Dockerfiles), kubeconform (manifiestos K8s) y 13 controles de políticas | Se detiene con cualquier secreto, Dockerfile inseguro o política incumplida |
| 1 | **Snyk** | Busca vulnerabilidades en las dependencias Maven de los 7 módulos | Se detiene con cualquier vulnerabilidad crítica; las altas quedan como alerta |
| 2 | **Pruebas + JaCoCo** | Ejecuta las pruebas JUnit 5 + Mockito y genera la cobertura (XML y HTML) | Se detiene si una prueba falla o un servicio baja del 80 % de cobertura |
| 3 | **SonarCloud** | Analiza bugs, vulnerabilidades, code smells y cobertura | Se detiene si no se cumple el Quality Gate |
| 4 | **Docker multistage** | Ejecuta las pruebas unitarias **dentro de un contenedor** (etapa `pruebas` del Dockerfile), construye las imágenes, las escanea con **Trivy** y, en los push a `develop`/`main`, las publica en **Docker Hub** | Se detiene si una prueba falla, una imagen no compila o tiene vulnerabilidades críticas con parche |
| 5 | **Pruebas de aceptación** | Levanta el sistema completo y recorre el flujo de un usuario real ([`scripts/pruebas-aceptacion.sh`](scripts/pruebas-aceptacion.sh)): frontend, gateway, seguridad, registro, login con JWT y consultas | Se detiene si algún criterio de aceptación falla; no se despliega |
| 6 | **Deploy EC2** | Despliega por SSH con `docker compose up -d`, verifica la observabilidad, configura CloudWatch y publica las métricas del pipeline en Grafana | Muestra `docker compose logs` y `ps` para diagnosticar |
| 7 | **Deploy EKS** | Publica las imágenes en ECR, instala Istio + Kiali + Prometheus + Grafana + Jaeger, metrics-server y despliega los manifiestos de `k8s/` con autoscaling (HPA) | Muestra pods, eventos y logs del clúster |

Cuándo corre cada etapa:

| Evento | Etapas |
| --- | --- |
| Push a `develop` | 0 → 1 → 2 → 4 → 5 (y publica en Docker Hub) |
| Pull Request de `feature/*` a `develop` | 0 → 1 → 2 → 4 → 5 |
| Pull Request de `develop` o `hotfix/*` a `main` | 0 → 1 → 2 → 3 → 4 → 5 |
| Push (merge) a `main` | 0 → 1 → 2 → 3 → 4 → 5 → **aprobación** → 6 y 7 |

Los deploys (6 y 7) corren en los GitHub Environments `production` y `produccion-eks`, que exigen la **aprobación de un revisor** antes de desplegar y solo aceptan ramas protegidas.

La etapa 7 corre solo si existe la variable del repositorio `EKS_CLUSTER_NAME`.

SonarCloud corre en los Pull Requests y en `main` porque el plan gratuito solo analiza la rama principal y los PR. Los cambios igual se revisan antes de llegar a `main`, porque el Quality Gate del PR bloquea el merge.

## Pruebas y cobertura

Las pruebas están en `src/test` de cada microservicio y usan **JUnit 5 + Mockito** para aislar la lógica de negocio de la base de datos y de los otros servicios:

| Clase de prueba | Qué cubre | Cobertura del servicio |
| --- | --- | --- |
| `LibroServiceTest` | CRUD de libros, ISBN único, categorías, sincronización con ms-recursos | 100 % |
| `AuthServiceTest` | Login con JWT, cuentas inactivas, bloqueo tras 5 intentos fallidos, registro con BCrypt | 100 % |
| `UsuarioServiceTest` | CRUD de usuarios, email único, activar y desactivar | 97 % |
| `RecursoFisicoServiceTest` | SKU único, ISBN validado contra el catálogo, integridad referencial | 100 % |
| `LibroProyeccionServiceTest` | Copia local de libros e integridad referencial | 100 % |
| `GlobalExceptionHandlerTest` | Login fallido responde 401 con el motivo (credenciales, cuenta desactivada o bloqueada) | — |
| `*ApplicationTests` | Que el contexto de Spring levante en cada microservicio | — |

En total son **75 pruebas**. Para que corran sin PostgreSQL ni Eureka, cada microservicio tiene un perfil de pruebas (`src/test/resources/application-test.yml`) con H2 en memoria.

**Política de calidad**, aplicada por **JaCoCo** en el `pom.xml` padre:

- Todas las pruebas deben pasar.
- Cada clase de la capa de servicios (`*.service.*`) debe tener al menos **80 % de cobertura de líneas**.
- Quedan fuera del cálculo las clases sin lógica: DTO, entidades, mappers, configuración, clientes Feign y las clases `*Application`.

Para correrlas en local (Java 21 y Maven 3.9):

```bash
mvn verify
```

Los reportes quedan en `<modulo>/target/site/jacoco/index.html` y en el pipeline se descargan como artefacto `reportes-pruebas-jacoco`.

## Seguridad

- **Snyk** revisa las dependencias de los 7 módulos (`--maven-aggregate-project`) en cada ejecución:
  - **Bloqueo:** el pipeline se detiene con cualquier vulnerabilidad **crítica**.
  - **Alerta:** las de severidad **alta** se publican en el artefacto `reporte-snyk` de cada ejecución y quedan en monitoreo continuo en el panel de Snyk (`snyk monitor`), que avisa por correo cuando aparece algo nuevo.
- **Dependabot** ([`.github/dependabot.yml`](.github/dependabot.yml)) revisa cada semana Maven, las imágenes Docker y las GitHub Actions, y abre PR hacia `develop`.
- **SonarCloud** analiza el código y bloquea con el Quality Gate.
- **Dependencias parchadas:** el `pom.xml` padre fija versiones corregidas de librerías transitivas vulnerables: Tomcat 10.1.61, Netty 4.1.138, Jackson 2.21.8, httpclient5 5.6.4, Logback 1.5.36, PostgreSQL 42.7.12, BouncyCastle 1.86, Spring Cloud 2025.0.3 y las dependencias de Eureka.
- **Deuda técnica conocida:** quedan alertas de severidad alta en Spring Framework 6.2, Reactor, Micrometer y Spring Cloud Gateway 4.3 que solo se corrigen con **Spring Boot 4** (Spring Framework 7 y Spring Cloud 5). Spring Boot 3.5 ya no recibe parches libres, así que la migración a Spring Boot 4 es el siguiente paso planificado.
- **Excepciones documentadas:** [`.snyk`](.snyk) solo ignora una vulnerabilidad de Spring Framework sin parche para la versión 6.2 y que no aplica al proyecto (vistas XSLT), con justificación y fecha de vencimiento.
- **Sin credenciales en el código:** la contraseña de PostgreSQL y la clave JWT se leen de variables de entorno (`DB_PASSWORD`, `JWT_SECRET`). En la EC2 el pipeline las escribe en un `.env` a partir de los GitHub Secrets.
- **Contenedores sin root:** los servicios Java corren con el usuario `biblioteca` (uid 1001).

## Orquestación y escalabilidad

El [`docker-compose.yml`](docker-compose.yml) define cómo conviven los 7 contenedores en la EC2:

- **Arranque ordenado por salud:** cada servicio espera a que sus dependencias estén `healthy` (`depends_on` + `healthcheck`), no solo encendidas. PostgreSQL → Eureka → microservicios → Gateway → frontend.
- **Límites de recursos** (`mem_limit` y `cpus`) por contenedor, ajustados a una instancia pequeña, y heap de Java acotado (`-Xmx192m`).
- **Reinicio automático** (`restart: unless-stopped`) si un contenedor se cae o la EC2 se reinicia.
- **Volumen persistente** para PostgreSQL: los datos sobreviven a cada despliegue.
- **Red interna** con DNS por nombre de servicio; solo se publican los puertos 80 y 8761.
- **Autoscaling en Kubernetes:** en EKS, [`k8s/hpa.yaml`](k8s/hpa.yaml) define HPA por CPU (70 %) para `api-gateway` (2–3 réplicas), `frontend` (2–4) y los microservicios (1–2), y los Service de Kubernetes balancean entre las réplicas.
- **Preparado para escalar horizontalmente:** el Gateway enruta con `lb://` usando Eureka, así que balancea entre todas las instancias registradas de cada microservicio. En este laboratorio corre una instancia por servicio (nombres de contenedor fijos) para ajustarse a la memoria de la EC2.

## Trazabilidad

Cada cambio se puede seguir desde el código hasta el servidor:

1. **Commit en una rama `feature/*` o `hotfix/*`** con mensajes del tipo `feat:`, `fix:`, `test:`, `ci:`… (ver [docs/estrategia-ramas.md](docs/estrategia-ramas.md)).
2. **Pull Request a `develop` y luego a `main`** con los resultados de Snyk, pruebas, SonarCloud y Docker visibles en el PR.
3. **Ejecución del pipeline** identificada por commit, autor y rama, con el resumen de cobertura por servicio y los reportes descargables.
4. **Deploy en el entorno `production`** de GitHub: queda registrado qué commit se desplegó y cuándo.
5. **Verificación final** del pipeline contra la IP pública de la EC2 (frontend y API Gateway en `UP`).

## Levantar el proyecto en local

Requisitos: Docker Desktop con al menos 6 GB de RAM asignados.

```bash
cp .env.example .env      # edita POSTGRES_PASSWORD, JWT_SECRET y GRAFANA_ADMIN_PASSWORD
docker compose up -d --build --wait
```

- Frontend: <http://localhost/>
- Eureka: <http://localhost:8761/>
- Estado del Gateway: <http://localhost/gateway-health>
- Grafana: <http://localhost:3000/>
- Prometheus: <http://localhost:9090/> (alertas en *Alerts*)
- Métricas de un servicio: `docker exec biblioteca-prometheus wget -qO- http://ms-usuarios:9001/actuator/prometheus`

Usuario de prueba de los datos iniciales: `ana@administrador.cl` / `Biblio@2026` (login en `POST /api/v1/auth/login`). Las colecciones de Postman están en [`postman/`](postman).

```bash
docker compose ps          # estado de los servicios
docker compose logs -f     # logs en vivo
docker compose down        # detener conservando los datos
docker compose down -v     # detener y borrar la base de datos
```

## Despliegue en AWS EC2

**Instancia:** Amazon Linux 2023, **t3.medium** (4 GB de RAM: la aplicación más el stack de observabilidad son 13 contenedores), con IP elástica para que la dirección no cambie entre sesiones del Learner Lab, y el rol IAM **LabInstanceProfile** para CloudWatch.

**Security Group:** puerto 22 (SSH, para GitHub Actions), 80 (aplicación) y **3000 (Grafana)**. El 8761 es opcional, para ver Eureka.

**User Data:** el contenido de [`deploy/ec2-user-data.sh`](deploy/ec2-user-data.sh). Instala Docker, Docker Compose, Buildx y 2 GB de swap, y deja el marcador `/opt/biblioteca/.bootstrap-ready` que el pipeline espera antes de desplegar.

**GitHub Secrets** (Settings → Secrets and variables → Actions):

| Secret | Uso |
| --- | --- |
| `SNYK_TOKEN` | Token de la cuenta de Snyk |
| `SONAR_TOKEN` | Token de SonarCloud |
| `AWS_HOST` | IP elástica de la EC2 |
| `AWS_USER` | Usuario SSH (`ec2-user` en Amazon Linux) |
| `AWS_SSH_KEY` | Contenido completo de la clave privada `.pem` |
| `POSTGRES_PASSWORD` | Contraseña de PostgreSQL en la EC2 |
| `JWT_SECRET` | Clave JWT en Base64 (`openssl rand -base64 48`) |
| `GRAFANA_ADMIN_PASSWORD` | Contraseña del administrador de Grafana |

> Nunca subas al repositorio archivos `.pem`, `.env`, contraseñas ni tokens.

Después de un deploy correcto:

- Aplicación: `http://<IP-ELASTICA>/`
- Grafana: `http://<IP-ELASTICA>:3000/` (lectura sin login; usuario `admin` para editar)

## Observabilidad

Resumen (detalle en [docs/observabilidad.md](docs/observabilidad.md)):

- **Métricas:** los 5 microservicios exponen `/actuator/prometheus` (Micrometer) y Prometheus las lee cada 15 s, junto con la CPU, memoria y disco de la EC2 (node-exporter).
- **Logs:** Grafana Alloy envía los logs de todos los contenedores a Loki.
- **Dashboard:** *Biblioteca - Observabilidad y CI/CD* en Grafana, versionado en `observabilidad/grafana/dashboards/`. Muestra disponibilidad, peticiones, errores 4xx/5xx, latencia, CPU, memoria, logs y las **métricas del pipeline**: tiempo de despliegue, *lead time*, cobertura de pruebas y pruebas fallidas.
- **Alertas:** 5 reglas en `observabilidad/prometheus/alertas.yml` (servicio caído, errores 5xx, memoria, CPU y cobertura).
- **CloudWatch:** el deploy instala el agente en la EC2 y publica métricas (`Biblioteca/EC2`) y logs (`/biblioteca/contenedores`).
- **Kubernetes:** en EKS, Istio + Kiali muestran el grafo de tráfico entre servicios, con métricas en Prometheus y trazas en Jaeger.

## Cumplimiento y auditoría

Resumen (detalle en [docs/cumplimiento.md](docs/cumplimiento.md)):

- **Etapa 0 del pipeline:** Gitleaks, Hadolint, kubeconform y [`scripts/auditoria-cumplimiento.sh`](scripts/auditoria-cumplimiento.sh), con 13 controles asociados a OWASP, CIS Docker/Kubernetes e ISO 27001.
- **Branch protection** en `main` ([`scripts/proteger-rama-main.sh`](scripts/proteger-rama-main.sh)): solo PR, con todos los checks en verde y sin force push.
- **CODEOWNERS** y **plantilla de Pull Request** con checklist de cumplimiento.
- **Demostración de fallas** ([`scripts/demo-falla.sh`](scripts/demo-falla.sh)): una credencial escrita, una dependencia crítica (Log4Shell) o una prueba fallida detienen el pipeline antes de desplegar.

## Despliegue en Kubernetes (AWS EKS)

Los manifiestos están en [`k8s/`](k8s), agrupados con `kustomization.yaml`:

| Recurso | Detalle |
| --- | --- |
| `namespace.yaml` | Namespace `biblioteca` con `istio-injection=enabled` |
| `postgres.yaml` | StatefulSet de PostgreSQL con los mismos scripts de `init-multi-db/` (ConfigMap) |
| `eureka`, `ms-*`, `api-gateway` | Deployments con sondas de Actuator, límites de recursos, usuario no root, anotaciones de Prometheus y etiquetas `app`/`version` para Kiali |
| `frontend.yaml` | Nginx expuesto con un Service `LoadBalancer` |
| `istio/kiali-lb.yaml`, `istio/grafana-lb.yaml` | Acceso público a Kiali (`:20001`) y a la Grafana de Istio (`:3000`) |

**Clúster:** `biblioteca-eks` en el Learner Lab (us-east-1, subredes de us-east-1a/b/c), con el rol **LabEksClusterRole** para el clúster y **LabEksNodeRole** para el grupo de nodos (3 nodos `t3.medium`).

**Configuración en GitHub:**

| Tipo | Nombre | Valor |
| --- | --- | --- |
| Variable | `EKS_CLUSTER_NAME` | Nombre del clúster (activa la etapa 7) |
| Variable | `AWS_REGION` | `us-east-1` (opcional) |
| Secret | `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY`, `AWS_SESSION_TOKEN` | Credenciales de *AWS Details* del Learner Lab (cambian en cada sesión) |

El pipeline publica las imágenes en ECR con el SHA del commit, instala Istio 1.31 (la versión del material del curso, 1.26, no soporta Kubernetes 1.37 del clúster) con sus addons, crea el Secret de la aplicación desde los GitHub Secrets, aplica los manifiestos, espera que todos los pods estén listos y deja en el resumen de la ejecución las URLs del frontend, Kiali y Grafana.

## Estado del proyecto

**Hecho:**

- [x] Repositorio con ramas `main` y `dev` (renombrada a `develop` en la EFT).
- [x] Perfil de pruebas con H2: las pruebas de contexto ya no dependen de PostgreSQL.
- [x] Pruebas unitarias JUnit 5 + Mockito para todos los servicios (71 pruebas).
- [x] JaCoCo con reporte XML/HTML y mínimo de 80 % en servicios.
- [x] Pipeline encadenado: Snyk → Pruebas → SonarCloud → Docker → Deploy EC2.
- [x] Dependabot para Maven, Docker y GitHub Actions.
- [x] Dependencias vulnerables actualizadas: Snyk sin vulnerabilidades críticas en los 7 módulos y política `.snyk` documentada.
- [x] Pull Request `dev` → `main` con Snyk, pruebas, SonarCloud (Quality Gate aprobado) y Docker en verde.
- [x] Credenciales fuera del código (variables de entorno y GitHub Secrets).
- [x] Imagen Java sin root; User Data de EC2 con Buildx y swap.
- [x] Corrección del esquema SQL (`BIGSERIAL`/`BIGINT`): con el perfil `prod` los microservicios no arrancaban porque las tablas usaban `SERIAL` y las entidades `Long`.
- [x] Stack completo probado en local: 7 contenedores `healthy`, login JWT y consultas a los 3 microservicios.

- [x] SonarCloud configurado con análisis desde el pipeline.
- [x] EC2 con IP elástica y User Data; primer despliegue en EC2 completado.

**EP3 - Observabilidad y cumplimiento (hecho):**

- [x] Métricas Prometheus (`/actuator/prometheus`) en los 5 microservicios.
- [x] Stack de observabilidad en Docker Compose: Prometheus, Grafana, Loki, Alloy, Pushgateway y node-exporter.
- [x] Dashboard de Grafana con disponibilidad, errores, latencia, CPU, memoria, logs y métricas del pipeline (tiempo de despliegue, *lead time*, cobertura y pruebas).
- [x] 5 reglas de alerta en Prometheus.
- [x] Agente de CloudWatch con métricas y logs de la EC2, instalado por el pipeline.
- [x] Manifiestos de Kubernetes para EKS con Istio, Kiali, Prometheus, Grafana y Jaeger, desplegados por el pipeline (etapa 7).
- [x] Etapa 0 de auditoría: Gitleaks, Hadolint, kubeconform y 13 controles de cumplimiento.
- [x] CODEOWNERS, plantilla de Pull Request y script de branch protection.
- [x] Script de demostración de fallas críticas (secreto, dependencia y prueba).
- [x] Corrección detectada con el dashboard: el login fallido respondía 500 y ahora responde 401 (con 4 pruebas nuevas en `common`, 75 en total).
- [x] Probado en local: 13 contenedores `healthy`, 8/8 objetivos de Prometheus en `up`, logs en Loki y dashboard con datos.

**Pendiente:**

- [x] Branch protection activa en `main`.
- [x] Demostraciones de falla ejecutadas: PR #19 (auditoría), #20 (Snyk) y #21 (pruebas), todos detenidos y bloqueados ([evidencia](docs/cumplimiento.md#evidencia-de-las-demostraciones)).
- [x] Clúster EKS `biblioteca-eks` desplegado por el pipeline (etapa 7), con Istio, Kiali, Prometheus, Grafana y Jaeger.
- [x] Alarmas de CloudWatch (memoria, CPU y disco) con notificación por correo vía el tema SNS `biblioteca-alertas`.
- [ ] Migración a Spring Boot 4 para cerrar las alertas de severidad alta (deuda técnica).

**EFT - Evaluación Final Transversal:**

- [x] Estrategia Git Flow documentada ([docs/estrategia-ramas.md](docs/estrategia-ramas.md)): `main`, `develop`, `feature/*` y `hotfix/*`, con comparación de modelos y convenciones.
- [x] Pipeline disparado en cada push a `develop` y en los Pull Requests a `develop` y `main`.
- [x] Pruebas unitarias ejecutadas dentro de un contenedor (etapa `pruebas` del Dockerfile).
- [x] Escaneo de imágenes con Trivy (bloquea vulnerabilidades críticas con parche).
- [x] Publicación de las imágenes en Docker Hub cuando las pruebas pasan.
- [x] Pruebas de aceptación del sistema completo antes de cualquier despliegue (8 criterios).
- [x] Aprobación obligatoria de un revisor para desplegar (GitHub Environments `production` y `produccion-eks`).
- [x] Autoscaling horizontal (HPA) en EKS con metrics-server.
- [x] Ambiente AWS recreado en el nuevo Learner Lab: EC2 con IP elástica, EKS con 3 nodos, SNS y alarmas de CloudWatch.
- [ ] Demostración de `feature/*` y `hotfix/*` con Pull Requests.

## Documentación del repositorio

- [CONTRIBUTING.md](CONTRIBUTING.md): flujo de ramas y commits.
- [CHANGELOG.md](CHANGELOG.md): historial de versiones.
- [CODE_OF_CONDUCT.md](CODE_OF_CONDUCT.md): normas de convivencia.
- [LICENSE.md](LICENSE.md): condiciones de uso.

## Uso de inteligencia artificial

Durante este proyecto utilicé **Claude Code (Anthropic)** como asistente de apoyo. Lo usé principalmente para:

- **Entender el proyecto base:** me ayudó a recorrer los microservicios, el Dockerfile multi-stage y el docker-compose para entender cómo se conectaba todo antes de empezar a modificarlo.
- **Resolver errores que aparecieron en el camino:** por ejemplo, las pruebas que fallaban porque buscaban PostgreSQL, el esquema SQL que no coincidía con las entidades, las vulnerabilidades que detectó Snyk, el conflicto con `curl` en Amazon Linux que impedía instalar Docker en la EC2 y la configuración de SonarCloud.
- **Pipeline y pruebas:** me ayudó a construir el workflow de GitHub Actions siguiendo el flujo de la infografía del curso (Snyk, pruebas con JaCoCo, SonarCloud, Docker y deploy en EC2) y a escribir las pruebas unitarias con JUnit y Mockito, que luego revisé y ajusté.
- **Documentación:** me apoyó en la redacción del README.

Todo lo generado lo revisé, lo probé y lo validé antes de integrarlo. La creación y configuración de las cuentas (SonarCloud, Snyk), la instancia EC2 con su IP elástica, los secretos de GitHub y las decisiones sobre qué cambios aceptar las hice yo.

Referencia de uso de IA: Anthropic. (2026). *Claude Code* [Asistente de programación con IA]. https://claude.com/claude-code — según la guía de Bibliotecas Duoc UC: https://bibliotecas.duoc.cl/ia

### Reflexion personal

**1. Lo que ya sabía y lo que aprendí**

Ya sabía qué era un pipeline y para qué servían herramientas como Snyk y SonarCloud. Lo que aprendí fue cómo se integran en el proceso, además de entender mejor que JaCoCo mide la cobertura de las pruebas y que el multi-stage permite dejar una imagen final más liviana.

**2. Lo que me costó**

Lo que más me costó fue integrar Snyk y SonarCloud, porque si bien sabía para qué servían, nunca los había implementado. También me complicó ingresar los secretos desde PowerShell, hasta que probé con Git Bash y me resultó mucho más sencillo.

**3. Lo que hice yo**

Mi aporte fue principalmente plantear lo que se iba a realizar y decidir qué cosas cambiar y cuáles mantener. También creé la instancia EC2, configuré el grupo de seguridad, la IP elástica y los secretos de GitHub. Además, revisé las etapas del pipeline y partí del deploy que ya teníamos, actualizándolo y buscando información para agregar lo que faltaba.

**4. Lo que me llevo**

Me llevo que automatizar los controles de seguridad y calidad facilita mucho el trabajo, ya que permite seguir siempre los mismos pasos y evita que se nos pase algo. También aprendí que la IA puede ser un buen apoyo cuando uno no sabe cómo hacer algo: ayuda a llevar una idea a la práctica, pero las decisiones y el criterio siguen siendo de uno.