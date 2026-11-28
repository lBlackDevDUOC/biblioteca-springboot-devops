# Observabilidad y métricas

Este documento explica cómo se monitorea el sistema Biblioteca, qué herramientas se usan, cómo se integran en el pipeline CI/CD y qué decisiones técnicas permiten tomar.

## Los tres pilares en el proyecto

| Pilar | Herramienta | Qué se ve |
| --- | --- | --- |
| **Métricas** | Micrometer + Prometheus | Peticiones, errores 4xx/5xx, latencia, CPU y memoria de cada microservicio; CPU y memoria de la EC2; métricas del pipeline |
| **Logs** | Grafana Alloy + Loki | Logs de los 13 contenedores, filtrables por contenedor y por nivel (ERROR, WARN) |
| **Trazas** | Istio + Kiali + Jaeger (EKS) | Grafo del tráfico entre servicios, latencia y errores por llamada |
| **Dashboards** | Grafana | Dashboard *Biblioteca - Observabilidad y CI/CD*, versionado en el repositorio |
| **Alertas** | Reglas de Prometheus + CloudWatch | Servicio caído, tasa de errores, memoria, CPU y cobertura |

## Arquitectura en la EC2 (Docker Compose)

```mermaid
flowchart LR
    subgraph App[Microservicios]
        E[eureka]
        G[api-gateway]
        U[ms-usuarios]
        C[ms-catalogo]
        R[ms-recursos]
    end
    App -->|/actuator/prometheus| P[Prometheus]
    NE[node-exporter<br/>CPU, RAM, disco] --> P
    PG[Pushgateway] --> P
    GH[GitHub Actions<br/>job Deploy] -->|SSH: cobertura, pruebas,<br/>tiempo de deploy| PG
    D[(Logs de Docker)] --> A[Alloy] --> L[Loki]
    P --> GR[Grafana :3000]
    L --> GR
    CW[CloudWatch Agent] -->|métricas y logs| AWS[Amazon CloudWatch]
```

| Servicio | Imagen | Función | Acceso |
| --- | --- | --- | --- |
| `prometheus` | `prom/prometheus:v3.1.0` | Lee métricas cada 15 s y evalúa las alertas | Interno (127.0.0.1:9090) |
| `pushgateway` | `prom/pushgateway:v1.10.0` | Recibe las métricas que envía el pipeline | Interno (127.0.0.1:9091) |
| `node-exporter` | `prom/node-exporter:v1.8.2` | CPU, memoria y disco de la EC2 | Interno |
| `loki` | `grafana/loki:3.3.2` | Almacena los logs (7 días) | Interno |
| `alloy` | `grafana/alloy:v1.5.1` | Envía los logs de Docker a Loki | Interno |
| `grafana` | `grafana/grafana:11.4.0` | Dashboards (lectura sin login, edición con admin) | Puerto **3000** |

La configuración está en [`observabilidad/`](../observabilidad):

- `prometheus/prometheus.yml`: objetivos de recolección.
- `prometheus/alertas.yml`: reglas de alerta.
- `alloy/config.alloy`: recolección de logs.
- `grafana/provisioning/`: fuentes de datos y carga automática del dashboard.
- `grafana/dashboards/biblioteca-observabilidad.json`: el dashboard.

Todo queda como código: si se borra la EC2, el siguiente deploy la deja igual.

### Métricas de los microservicios

Cada servicio Spring Boot incluye `micrometer-registry-prometheus` y expone `/actuator/prometheus`. Las métricas más usadas son:

| Métrica | Uso |
| --- | --- |
| `up{job="microservicios"}` | Disponibilidad (1 = responde) |
| `http_server_requests_seconds_count` | Peticiones por servicio, ruta y código HTTP |
| `http_server_requests_seconds_sum` | Latencia (suma de tiempos de respuesta) |
| `process_cpu_usage` | CPU del proceso Java |
| `jvm_memory_used_bytes{area="heap"}` | Memoria heap de la JVM |

## Dashboard de Grafana

URL: `http://<IP-EC2>:3000` → carpeta **Biblioteca** → *Biblioteca - Observabilidad y CI/CD* (es la página de inicio).

| Sección | Paneles |
| --- | --- |
| Disponibilidad | Estado de los 5 microservicios y porcentaje de disponibilidad de las últimas 24 h |
| Tráfico, errores y latencia | Peticiones/s, errores 5xx y 4xx por servicio, latencia promedio, tasa de errores, alertas activas |
| Uso de recursos | CPU y heap por microservicio; CPU y memoria de la EC2 |
| **Pipeline CI/CD** | Último despliegue, **tiempo de despliegue**, *lead time* (commit a producción), pruebas ejecutadas y fallidas, **cobertura de pruebas** (servicios y total), historial de tiempos de despliegue |
| Logs | Líneas con error por contenedor, logs con errores/advertencias y logs del API Gateway |

### Cómo llegan las métricas del pipeline al dashboard

1. El job **2. Pruebas JUnit + JaCoCo** guarda los reportes `jacoco.csv` y `surefire-reports` como artefacto.
2. El job **5. Deploy en AWS EC2** mide cuánto demora y descarga esos reportes.
3. [`scripts/metricas-ci.sh`](../scripts/metricas-ci.sh) calcula la cobertura por módulo, la cantidad de pruebas, el tiempo de despliegue y el *lead time*, y los escribe en formato Prometheus.
4. El pipeline las envía por SSH al Pushgateway de la EC2 (no se expone ningún puerto adicional).
5. Prometheus las guarda como series de tiempo, así que el dashboard muestra la evolución entre despliegues.

| Métrica del pipeline | Significado |
| --- | --- |
| `biblioteca_ci_deploy_duracion_segundos` | Duración del job de deploy |
| `biblioteca_ci_lead_time_segundos` | Tiempo desde el commit hasta que quedó en producción (métrica DORA) |
| `biblioteca_ci_cobertura_servicios_ratio{modulo}` | Cobertura JaCoCo de la capa de servicios |
| `biblioteca_ci_cobertura_lineas_ratio{modulo}` | Cobertura JaCoCo total del módulo |
| `biblioteca_ci_pruebas_total` / `_fallidas` | Pruebas ejecutadas y fallidas |
| `biblioteca_ci_info{commit, run, rama}` | Commit y ejecución del último deploy (trazabilidad) |

## Alertas

Reglas en [`observabilidad/prometheus/alertas.yml`](../observabilidad/prometheus/alertas.yml), visibles en Grafana (*Alerting → Alert rules*) y en el panel *Alertas activas*:

| Alerta | Condición | Severidad |
| --- | --- | --- |
| `MicroservicioCaido` | Un servicio no responde por más de 1 minuto | Crítica |
| `TasaDeErrores5xxAlta` | Más de 5 % de respuestas 5xx durante 2 minutos | Alta |
| `MemoriaHeapAlta` | Heap sobre 90 % durante 5 minutos | Alta |
| `CpuServidorAlta` | CPU de la EC2 sobre 85 % durante 5 minutos | Media |
| `CoberturaBajoUmbral` | Cobertura de servicios bajo 80 % | Media |

En AWS se complementa con **alarmas de CloudWatch** y notificación por correo con **SNS** (ver la sección siguiente).

## Amazon CloudWatch

El job de deploy ejecuta [`deploy/instalar-cloudwatch-agent.sh`](../deploy/instalar-cloudwatch-agent.sh) en la EC2. El agente usa [`deploy/cloudwatch-agent.json`](../deploy/cloudwatch-agent.json) y publica:

- **Métricas** en el namespace `Biblioteca/EC2`: CPU, memoria (`mem_used_percent`), swap y disco.
- **Logs** en los grupos `/biblioteca/contenedores` (todos los contenedores) y `/biblioteca/ec2-user-data`.

Requiere que la EC2 tenga el rol **LabInstanceProfile**.

### Alarmas y notificaciones (CloudWatch + SNS)

Como en el material 3.1.1 del curso, las alarmas notifican por correo a través del tema SNS **`biblioteca-alertas`**, con suscripción de tipo *email*. Avisan tanto cuando entran en alarma como cuando vuelven a la normalidad:

| Alarma | Métrica (`Biblioteca/EC2`) | Condición |
| --- | --- | --- |
| `biblioteca-memoria-alta` | `mem_used_percent` | Sobre 85 % durante 5 minutos |
| `biblioteca-cpu-alta` | `cpu_usage_active` (`cpu-total`) | Sobre 80 % durante 5 minutos |
| `biblioteca-disco-alto` | `disk_used_percent` (`/`) | Sobre 85 % |

Para probar que llega la notificación, se puede forzar el estado de una alarma:

```bash
aws cloudwatch set-alarm-state --alarm-name biblioteca-memoria-alta --state-value ALARM --state-reason "Prueba de notificación"
```

O generar carga real en la EC2, como en el material del curso:

```bash
sudo yum install -y stress-ng
sudo stress-ng --cpu 2 --vm 1 --vm-bytes 85% --timeout 420s
```

## Kubernetes en EKS: Istio y Kiali

El job **6. Deploy en AWS EKS** instala y configura la observabilidad del clúster de forma automática:

1. **Istio** (perfil `demo`, recursos mínimos) con *access logs* en cada sidecar.
2. Addons de Istio: **Prometheus**, **Kiali**, **Grafana** (dashboards del mesh) y **Jaeger** (trazas).
3. El namespace `biblioteca` tiene `istio-injection=enabled`, así que cada pod lleva su sidecar Envoy.
4. Los pods tienen las etiquetas `app` y `version`, que Kiali usa para dibujar el grafo, y anotaciones `prometheus.io/*` para que Prometheus lea `/actuator/prometheus`.
5. Al final genera tráfico real para que Kiali muestre el grafo y publica las URLs de Frontend, Kiali y Grafana en el resumen de la ejecución.

Cada Deployment queda anotado con el commit desplegado (`kubectl rollout history`), y las imágenes en ECR llevan el SHA del commit como tag.

## Cómo apoyan la toma de decisiones

| Si el dashboard muestra… | Decisión técnica |
| --- | --- |
| Un servicio en **CAÍDO** o una caída de la disponibilidad | Revisar los logs de ese contenedor en el panel *Logs*; si coincide con un deploy, volver al commit anterior |
| Aumento de **errores 5xx** después de un deploy | El error vino con el último commit (`biblioteca_ci_info`): revertir o corregir antes del siguiente merge |
| **Latencia** alta en un solo servicio | Revisar sus consultas o su CPU; si es el Gateway, revisar el servicio de destino en Kiali |
| **Heap** cerca del 90 % de forma sostenida | Subir `-Xmx` o el `mem_limit`, o buscar una fuga de memoria |
| **CPU de la EC2** sobre 85 % | Cambiar a una instancia más grande o mover la carga a EKS |
| El **tiempo de despliegue** o el *lead time* crece entre deploys | Revisar qué etapa del pipeline se volvió más lenta (por ejemplo, la compilación en la EC2) |
| La **cobertura** de un módulo baja | Agregar pruebas antes de seguir sumando funcionalidades |

**Ejemplo real:** al poner en marcha el dashboard, el panel de errores 5xx mostró errores en `ms-usuarios` y `api-gateway` cada vez que alguien ingresaba una contraseña incorrecta. El login fallido respondía **500**, porque `AuthService` lanzaba un `RuntimeException` genérico. Se corrigió para usar las excepciones de Spring Security (`BadCredentialsException`, `DisabledException`, `LockedException`) y un manejador específico en `GlobalExceptionHandler`. Ahora responde **401** con el mensaje correcto, y esos casos pasaron del panel de 5xx al de 4xx.
