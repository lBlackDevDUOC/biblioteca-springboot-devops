# ============================================================
# DOCKERFILE MULTI-STAGE PARA LOS SERVICIOS JAVA
# ============================================================
# Un mismo Dockerfile construye Eureka, los microservicios y
# el API Gateway. Docker Compose indica qué módulo construir
# mediante el argumento MODULE.
# ============================================================

# ------------------------------------------------------------
# ETAPA 1: DEPENDENCIAS
# ------------------------------------------------------------
FROM maven:3.10.2-eclipse-temurin-27 AS dependencies

WORKDIR /workspace

# MODULE se recibe desde docker-compose.yml.
ARG MODULE

# Copiamos primero los POM para aprovechar la caché de Docker.
COPY pom.xml ./pom.xml
COPY common/pom.xml ./common/pom.xml
COPY eureka/pom.xml ./eureka/pom.xml
COPY ms-usuarios/pom.xml ./ms-usuarios/pom.xml
COPY ms-catalogo/pom.xml ./ms-catalogo/pom.xml
COPY ms-recursos/pom.xml ./ms-recursos/pom.xml
COPY api-gateway/pom.xml ./api-gateway/pom.xml

# Descarga anticipadamente las dependencias del módulo y de sus
# dependencias internas. Si solo cambia código Java, esta capa
# normalmente puede reutilizarse.
RUN mvn -B -pl "${MODULE}" -am dependency:go-offline

# ------------------------------------------------------------
# ETAPA 2: BUILD
# ------------------------------------------------------------
FROM dependencies AS build

ARG MODULE

# Ahora sí copiamos el código fuente completo.
COPY common ./common
COPY eureka ./eureka
COPY ms-usuarios ./ms-usuarios
COPY ms-catalogo ./ms-catalogo
COPY ms-recursos ./ms-recursos
COPY api-gateway ./api-gateway

# Compila solo el módulo solicitado y lo que necesita.
RUN mvn -B -pl "${MODULE}" -am clean package -DskipTests \
    && cp "${MODULE}"/target/*.jar /tmp/app.jar

# ------------------------------------------------------------
# ETAPA DE PRUEBAS (solo con --target pruebas)
# ------------------------------------------------------------
# Pruebas unitarias JUnit y umbral de cobertura JaCoCo de todos
# los módulos, dentro del contenedor y con el perfil "test" (H2).
# El pipeline la construye antes de publicar las imágenes: si una
# prueba falla, el build falla y no se publica nada.
# La imagen final (runtime) no depende de esta etapa.
FROM build AS pruebas

RUN mvn -B verify

# ------------------------------------------------------------
# ETAPA 3: RUNTIME
# ------------------------------------------------------------
FROM eclipse-temurin:21-jre-jammy AS runtime

# curl se usa en los healthchecks de Docker Compose.
RUN apt-get update \
    && apt-get install -y --no-install-recommends curl \
    && rm -rf /var/lib/apt/lists/*

WORKDIR /app

# Usuario sin privilegios para ejecutar la aplicación
RUN useradd --system --uid 1001 --no-create-home --shell /usr/sbin/nologin biblioteca

# Solo copiamos el JAR final. Maven y el código fuente no llegan
# a la imagen que se ejecuta en producción.
COPY --from=build /tmp/app.jar /app/app.jar

# Ajustes pequeños para un laboratorio con recursos limitados.
ENV JAVA_TOOL_OPTIONS="-Xms64m -Xmx192m"

# Contenedor sin root
USER biblioteca

ENTRYPOINT ["java", "-jar", "/app/app.jar"]
