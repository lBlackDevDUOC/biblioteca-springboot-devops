#!/usr/bin/env bash
# ============================================================
# MÉTRICAS DEL PIPELINE CI/CD EN FORMATO PROMETHEUS
# ============================================================
# Uso: scripts/metricas-ci.sh <carpeta-con-reportes>
#
# La carpeta debe contener los reportes del job de pruebas:
#   <modulo>/target/site/jacoco/jacoco.csv
#   <modulo>/target/surefire-reports/TEST-*.xml
#
# Variables opcionales (las entrega el pipeline):
#   DEPLOY_DURACION   segundos que tomó el deploy
#   LEAD_TIME         segundos desde el commit hasta el deploy
#   COMMIT, RUN_ID, RAMA
#
# El resultado se envía al Pushgateway:
#   scripts/metricas-ci.sh . | curl --data-binary @- \
#     http://127.0.0.1:9091/metrics/job/ci_biblioteca
# ============================================================
set -euo pipefail

REPORTES="${1:-.}"

echo "# HELP biblioteca_ci_cobertura_lineas_ratio Cobertura de líneas JaCoCo por módulo (0 a 1)"
echo "# TYPE biblioteca_ci_cobertura_lineas_ratio gauge"
for csv in "$REPORTES"/*/target/site/jacoco/jacoco.csv; do
  [ -f "$csv" ] || continue
  modulo=$(basename "$(dirname "$(dirname "$(dirname "$(dirname "$csv")")")")")
  # Columnas: LINE_MISSED (8) y LINE_COVERED (9)
  awk -F, -v m="$modulo" 'NR > 1 { perdidas += $8; cubiertas += $9 }
    END { if (perdidas + cubiertas > 0) printf "biblioteca_ci_cobertura_lineas_ratio{modulo=\"%s\"} %.4f\n", m, cubiertas / (perdidas + cubiertas) }' "$csv"
done

# Cobertura de la capa de servicios (la que exige la política de calidad: 80 %)
echo "# HELP biblioteca_ci_cobertura_servicios_ratio Cobertura de líneas de los paquetes service (0 a 1)"
echo "# TYPE biblioteca_ci_cobertura_servicios_ratio gauge"
for csv in "$REPORTES"/*/target/site/jacoco/jacoco.csv; do
  [ -f "$csv" ] || continue
  modulo=$(basename "$(dirname "$(dirname "$(dirname "$(dirname "$csv")")")")")
  awk -F, -v m="$modulo" 'NR > 1 && $2 ~ /\.service$/ { perdidas += $8; cubiertas += $9 }
    END { if (perdidas + cubiertas > 0) printf "biblioteca_ci_cobertura_servicios_ratio{modulo=\"%s\"} %.4f\n", m, cubiertas / (perdidas + cubiertas) }' "$csv"
done

# Total de pruebas y fallidas (atributos tests, failures y errors de Surefire)
total=0
fallidas=0
for xml in "$REPORTES"/*/target/surefire-reports/TEST-*.xml; do
  [ -f "$xml" ] || continue
  cabecera=$(grep -o '<testsuite [^>]*>' "$xml" | head -1)
  t=$(echo "$cabecera" | sed -n 's/.* tests="\([0-9]*\)".*/\1/p')
  f=$(echo "$cabecera" | sed -n 's/.* failures="\([0-9]*\)".*/\1/p')
  e=$(echo "$cabecera" | sed -n 's/.* errors="\([0-9]*\)".*/\1/p')
  total=$((total + ${t:-0}))
  fallidas=$((fallidas + ${f:-0} + ${e:-0}))
done

echo "# HELP biblioteca_ci_pruebas_total Pruebas unitarias ejecutadas"
echo "# TYPE biblioteca_ci_pruebas_total gauge"
echo "biblioteca_ci_pruebas_total $total"
echo "# HELP biblioteca_ci_pruebas_fallidas Pruebas fallidas o con error"
echo "# TYPE biblioteca_ci_pruebas_fallidas gauge"
echo "biblioteca_ci_pruebas_fallidas $fallidas"

if [ -n "${DEPLOY_DURACION:-}" ]; then
  echo "# HELP biblioteca_ci_deploy_duracion_segundos Duración del job de deploy"
  echo "# TYPE biblioteca_ci_deploy_duracion_segundos gauge"
  echo "biblioteca_ci_deploy_duracion_segundos $DEPLOY_DURACION"
fi

if [ -n "${LEAD_TIME:-}" ]; then
  echo "# HELP biblioteca_ci_lead_time_segundos Tiempo desde el commit hasta el deploy (DORA)"
  echo "# TYPE biblioteca_ci_lead_time_segundos gauge"
  echo "biblioteca_ci_lead_time_segundos $LEAD_TIME"
fi

echo "# HELP biblioteca_ci_deploy_timestamp_segundos Fecha del último deploy (epoch)"
echo "# TYPE biblioteca_ci_deploy_timestamp_segundos gauge"
echo "biblioteca_ci_deploy_timestamp_segundos $(date +%s)"

echo "# HELP biblioteca_ci_info Commit y ejecución del último deploy"
echo "# TYPE biblioteca_ci_info gauge"
echo "biblioteca_ci_info{commit=\"${COMMIT:-local}\",run=\"${RUN_ID:-local}\",rama=\"${RAMA:-local}\"} 1"
