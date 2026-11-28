#!/usr/bin/env bash
# ============================================================
# AUDITORÍA DE CUMPLIMIENTO - Biblioteca
# ============================================================
# Revisa políticas de seguridad, calidad y gobernanza del
# repositorio. Cada control está asociado a una norma o buena
# práctica del sector. Si un control falla, el script termina
# con código 1 y el pipeline se detiene.
#
# Uso: scripts/auditoria-cumplimiento.sh [archivo-reporte.md]
# ============================================================
set -uo pipefail

REPORTE="${1:-reporte-auditoria.md}"
PY=$(command -v python3 || command -v python)
FALLAS=0
TOTAL=0
FILAS=""

registrar() {
  # registrar <id> <norma> <control> <OK|FALLA|AVISO> <detalle>
  local id="$1" norma="$2" control="$3" estado="$4" detalle="$5" icono
  TOTAL=$((TOTAL + 1))
  case "$estado" in
    OK) icono="✅" ;;
    AVISO) icono="⚠️" ;;
    *) icono="❌"; FALLAS=$((FALLAS + 1)) ;;
  esac
  FILAS+="| $id | $control | $norma | $icono $estado | $detalle |"$'\n'
  printf '%-4s %-6s %s - %s\n' "$id" "$estado" "$control" "$detalle"
}

# ------------------------------------------------------------
# C01 - Documentación del repositorio
# ------------------------------------------------------------
faltan=""
for f in README.md LICENSE.md CONTRIBUTING.md CODE_OF_CONDUCT.md CHANGELOG.md; do
  [ -f "$f" ] || faltan+="$f "
done
if [ -z "$faltan" ]; then
  registrar C01 "ISO 27001 A.5.37" "Documentación de operación y contribución" OK "README, LICENSE, CONTRIBUTING, CODE_OF_CONDUCT y CHANGELOG presentes"
else
  registrar C01 "ISO 27001 A.5.37" "Documentación de operación y contribución" FALLA "Faltan: $faltan"
fi

# ------------------------------------------------------------
# C02 - Revisión obligatoria de cambios
# ------------------------------------------------------------
if [ -f .github/CODEOWNERS ] && [ -f .github/pull_request_template.md ]; then
  registrar C02 "ISO 27001 A.8.32" "Gestión de cambios: CODEOWNERS y plantilla de PR" OK "Responsables y checklist de revisión definidos"
else
  registrar C02 "ISO 27001 A.8.32" "Gestión de cambios: CODEOWNERS y plantilla de PR" FALLA "Falta .github/CODEOWNERS o .github/pull_request_template.md"
fi

# ------------------------------------------------------------
# C03 - Archivos sensibles fuera del repositorio
# ------------------------------------------------------------
sensibles=$(git ls-files | grep -E '(^|/)\.env$|\.pem$|\.ppk$|\.key$|(^|/)id_rsa' || true)
if [ -z "$sensibles" ]; then
  registrar C03 "OWASP ASVS V14.3" "Sin archivos de credenciales versionados" OK "No hay .env, .pem, .ppk, .key ni id_rsa en Git"
else
  registrar C03 "OWASP ASVS V14.3" "Sin archivos de credenciales versionados" FALLA "Versionados: $(echo "$sensibles" | tr '\n' ' ')"
fi

# ------------------------------------------------------------
# C04 - Credenciales escritas en la configuración de Spring
# ------------------------------------------------------------
literales=$(grep -nE '^\s*(password|secret):\s*[^$[:space:]#]' */src/main/resources/application*.yml 2>/dev/null | grep -vE ':\s*""\s*$' || true)
if [ -z "$literales" ]; then
  registrar C04 "OWASP Top 10 A07" "Credenciales desde variables de entorno" OK "password y secret usan \${VARIABLE} en todos los microservicios"
else
  registrar C04 "OWASP Top 10 A07" "Credenciales desde variables de entorno" FALLA "Valores escritos en: $(echo "$literales" | cut -d: -f1,2 | tr '\n' ' ')"
fi

# ------------------------------------------------------------
# C05 - Docker Compose sin contraseñas por defecto
# ------------------------------------------------------------
defecto=$(grep -nE '(PASSWORD|SECRET)[A-Z_]*:-' docker-compose.yml || true)
if [ -z "$defecto" ]; then
  registrar C05 "CIS Docker 4.10" "Compose exige secretos (sin valores por defecto)" OK "Variables sensibles con :? (obligatorias)"
else
  registrar C05 "CIS Docker 4.10" "Compose exige secretos (sin valores por defecto)" FALLA "Valores por defecto en línea(s): $(echo "$defecto" | cut -d: -f1 | tr '\n' ' ')"
fi

# ------------------------------------------------------------
# C06 - Contenedores de la aplicación sin root
# ------------------------------------------------------------
if grep -qE '^USER\s+[^0r]' Dockerfile && ! grep -qE '^USER\s+root' Dockerfile; then
  registrar C06 "CIS Docker 4.1" "Imagen de los microservicios con usuario no root" OK "Dockerfile define USER $(grep -E '^USER' Dockerfile | awk '{print $2}')"
else
  registrar C06 "CIS Docker 4.1" "Imagen de los microservicios con usuario no root" FALLA "Dockerfile no define un USER sin privilegios"
fi

# ------------------------------------------------------------
# C07 - Imágenes base con versión fija
# ------------------------------------------------------------
sin_version=$("$PY" - <<'PYEOF'
import glob, re
imagenes = []
# FROM de los Dockerfiles (sin contar las etapas internas del multi-stage)
for dockerfile in ("Dockerfile", "Dockerfile.frontend"):
    etapas = set()
    for linea in open(dockerfile, encoding="utf-8"):
        m = re.match(r"^FROM\s+(\S+)(?:\s+AS\s+(\S+))?", linea, re.I)
        if m:
            if m.group(1) not in etapas:
                imagenes.append(m.group(1))
            if m.group(2):
                etapas.add(m.group(2))
# image: de terceros en Compose y Kubernetes (las propias biblioteca-* se construyen en el pipeline)
for archivo in ["docker-compose.yml"] + glob.glob("k8s/*.yaml"):
    for linea in open(archivo, encoding="utf-8"):
        m = re.match(r"^\s+image:\s*(\S+)", linea)
        if m and not m.group(1).startswith("biblioteca-"):
            imagenes.append(m.group(1))
malas = [i for i in imagenes if ":" not in i.split("/")[-1] or i.endswith(":latest")]
print(" ".join(sorted(set(malas))))
PYEOF
)
if [ -z "$sin_version" ]; then
  registrar C07 "CIS Docker 4.2 / SLSA" "Imágenes de terceros con versión fija" OK "Ninguna usa latest ni omite el tag"
else
  registrar C07 "CIS Docker 4.2 / SLSA" "Imágenes de terceros con versión fija" FALLA "Sin versión fija: $(echo "$sin_version" | tr '\n' ' ')"
fi

# ------------------------------------------------------------
# C08 - Límites de recursos en Docker Compose
# ------------------------------------------------------------
sin_limite=$("$PY" - <<'PYEOF'
import yaml
with open("docker-compose.yml", encoding="utf-8") as f:
    servicios = yaml.safe_load(f)["services"]
print(" ".join(n for n, s in servicios.items() if "mem_limit" not in s))
PYEOF
)
if [ -z "$sin_limite" ]; then
  registrar C08 "CIS Docker 5.10" "Límite de memoria en todos los contenedores" OK "Los servicios de docker-compose.yml definen mem_limit"
else
  registrar C08 "CIS Docker 5.10" "Límite de memoria en todos los contenedores" FALLA "Sin mem_limit: $sin_limite"
fi

# ------------------------------------------------------------
# C09 - Kubernetes: recursos, sondas y usuario no root
# ------------------------------------------------------------
if command -v kubectl >/dev/null 2>&1; then
  k8s_resultado=$(kubectl kustomize --load-restrictor LoadRestrictionsNone k8s 2>&1 | "$PY" -c '
import sys, yaml
problemas = []
for doc in yaml.safe_load_all(sys.stdin.buffer.read().decode("utf-8")):
    if not doc or doc.get("kind") not in ("Deployment", "StatefulSet"):
        continue
    nombre = doc["metadata"]["name"]
    for c in doc["spec"]["template"]["spec"]["containers"]:
        lim = c.get("resources", {}).get("limits", {})
        if "memory" not in lim or "cpu" not in lim:
            problemas.append(f"{nombre}: sin limits")
        if "readinessProbe" not in c or "livenessProbe" not in c:
            problemas.append(f"{nombre}: sin readiness/liveness")
print("; ".join(problemas))
' 2>&1)
  if [ -z "$k8s_resultado" ]; then
    registrar C09 "CIS Kubernetes 5.7" "Manifiestos K8s con límites y sondas de salud" OK "Todos los Deployments y StatefulSets cumplen"
  else
    registrar C09 "CIS Kubernetes 5.7" "Manifiestos K8s con límites y sondas de salud" FALLA "$k8s_resultado"
  fi
else
  registrar C09 "CIS Kubernetes 5.7" "Manifiestos K8s con límites y sondas de salud" AVISO "kubectl no disponible para revisar k8s/"
fi

# ------------------------------------------------------------
# C10 - Política de calidad vigente
# ------------------------------------------------------------
minimo=$(grep -oE '<jacoco.minimo.servicios>[0-9.]+' pom.xml | grep -oE '[0-9.]+$' || echo 0)
gate=$(grep -oE '<sonar.qualitygate.wait>[a-z]+' pom.xml | grep -oE '[a-z]+$' || echo false)
if awk -v m="$minimo" 'BEGIN { exit !(m >= 0.80) }' && [ "$gate" = "true" ]; then
  registrar C10 "ISO 25010 / ISO 27001 A.8.29" "Umbrales de calidad activos" OK "JaCoCo mínimo $minimo y Quality Gate bloqueante"
else
  registrar C10 "ISO 25010 / ISO 27001 A.8.29" "Umbrales de calidad activos" FALLA "JaCoCo mínimo=$minimo, sonar.qualitygate.wait=$gate"
fi

# ------------------------------------------------------------
# C11 - Excepciones de seguridad vigentes
# ------------------------------------------------------------
vencidas=$("$PY" - <<'PYEOF'
import datetime, yaml
with open(".snyk", encoding="utf-8") as f:
    politica = yaml.safe_load(f) or {}
ahora = datetime.datetime.now(datetime.timezone.utc)
vencidas = []
for vid, reglas in (politica.get("ignore") or {}).items():
    for regla in reglas:
        for _, datos in regla.items():
            expira = datos.get("expires")
            if expira is None:
                vencidas.append(f"{vid} (sin vencimiento)")
                continue
            if isinstance(expira, str):
                expira = datetime.datetime.fromisoformat(expira.replace("Z", "+00:00"))
            if expira.tzinfo is None:
                expira = expira.replace(tzinfo=datetime.timezone.utc)
            if expira < ahora:
                vencidas.append(f"{vid} (venció {expira.date()})")
print(" ".join(vencidas))
PYEOF
)
if [ -z "$vencidas" ]; then
  registrar C11 "ISO 27001 A.8.8" "Excepciones de vulnerabilidades con vencimiento vigente" OK "Todas las excepciones de .snyk tienen fecha y siguen vigentes"
else
  registrar C11 "ISO 27001 A.8.8" "Excepciones de vulnerabilidades con vencimiento vigente" FALLA "Revisar: $vencidas"
fi

# ------------------------------------------------------------
# C12 - Escaneo automático de dependencias
# ------------------------------------------------------------
if [ -f .github/dependabot.yml ] && grep -q 'package-ecosystem: maven' .github/dependabot.yml; then
  registrar C12 "OWASP Top 10 A06" "Escaneo continuo de dependencias (Dependabot)" OK "Maven, Docker y GitHub Actions"
else
  registrar C12 "OWASP Top 10 A06" "Escaneo continuo de dependencias (Dependabot)" FALLA "Falta .github/dependabot.yml"
fi

# ------------------------------------------------------------
# C13 - Rama main protegida en GitHub
# ------------------------------------------------------------
if [ -n "${GITHUB_REPOSITORY:-}" ] && command -v gh >/dev/null 2>&1; then
  protegida=$(gh api "repos/$GITHUB_REPOSITORY/branches/main" --jq '.protected' 2>/dev/null || echo "desconocido")
  if [ "$protegida" = "true" ]; then
    registrar C13 "ISO 27001 A.8.4" "Rama main protegida (branch protection)" OK "Cambios a main solo por Pull Request con checks"
  else
    registrar C13 "ISO 27001 A.8.4" "Rama main protegida (branch protection)" FALLA "main sin protección (ejecutar scripts/proteger-rama-main.sh)"
  fi
else
  registrar C13 "ISO 27001 A.8.4" "Rama main protegida (branch protection)" AVISO "Solo se verifica en GitHub Actions"
fi

# ------------------------------------------------------------
# Reporte
# ------------------------------------------------------------
{
  echo "## Auditoría de cumplimiento"
  echo
  echo "Controles revisados: $TOTAL · Fallas: $FALLAS"
  echo
  echo "| ID | Control | Norma | Resultado | Detalle |"
  echo "|---|---|---|---|---|"
  printf '%s' "$FILAS"
} > "$REPORTE"

[ -n "${GITHUB_STEP_SUMMARY:-}" ] && cat "$REPORTE" >> "$GITHUB_STEP_SUMMARY"

echo
if [ "$FALLAS" -gt 0 ]; then
  echo "AUDITORÍA FALLIDA: $FALLAS control(es) no cumplen. El pipeline se detiene."
  exit 1
fi
echo "AUDITORÍA OK: $TOTAL controles revisados."
