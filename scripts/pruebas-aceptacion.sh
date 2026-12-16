#!/usr/bin/env bash
# ============================================================
# PRUEBAS DE ACEPTACIÓN - Biblioteca
# ============================================================
# Recorren el flujo de un usuario real a través del Frontend
# (Nginx) y el API Gateway, con todos los microservicios y
# PostgreSQL levantados. El pipeline no despliega en EC2 ni en
# EKS si alguna falla.
#
# Uso: bash scripts/pruebas-aceptacion.sh [URL_BASE]
#      URL_BASE por defecto: http://localhost
# ============================================================
set -uo pipefail

URL="${1:-http://localhost}"
EMAIL="aceptacion-$(date +%s)@biblioteca.cl"
CLAVE="Aceptacion-$RANDOM-2026"
OK=0
FALLAS=0
RESUMEN="${GITHUB_STEP_SUMMARY:-/dev/null}"

echo "| # | Criterio de aceptación | Resultado |" >> "$RESUMEN"
echo "| --- | --- | --- |" >> "$RESUMEN"

# Registro del resultado de cada criterio
resultado() {
  local n="$1" descripcion="$2" estado="$3" detalle="${4:-}"
  if [ "$estado" = "OK" ]; then
    OK=$((OK + 1))
    echo "[OK]    A$n $descripcion"
    echo "| A$n | $descripcion | ✅ |" >> "$RESUMEN"
  else
    FALLAS=$((FALLAS + 1))
    echo "[FALLA] A$n $descripcion -> $detalle"
    echo "| A$n | $descripcion | ❌ $detalle |" >> "$RESUMEN"
  fi
}

# Código HTTP de una petición (cuerpo en /tmp/aceptacion-cuerpo)
http() {
  curl -s -o /tmp/aceptacion-cuerpo -w '%{http_code}' --max-time 20 "$@"
}

# Espera inicial: el gateway tarda en registrar las rutas en Eureka
echo "Esperando que el sistema responda en $URL ..."
for i in {1..40}; do
  if curl -fsS --max-time 5 "$URL/gateway-health" 2>/dev/null | grep -q '"status":"UP"' \
     && [ "$(http "$URL/api/v1/libros")" != "503" ]; then
    break
  fi
  echo "  intento $i/40"
  sleep 10
done

# A1. El frontend carga
codigo=$(http "$URL/")
[ "$codigo" = "200" ] && resultado 1 "El frontend responde (HTTP 200)" OK \
  || resultado 1 "El frontend responde (HTTP 200)" FALLA "HTTP $codigo"

# A2. El API Gateway está sano
codigo=$(http "$URL/gateway-health")
grep -q '"status":"UP"' /tmp/aceptacion-cuerpo && resultado 2 "API Gateway en estado UP" OK \
  || resultado 2 "API Gateway en estado UP" FALLA "HTTP $codigo"

# A3. El catálogo exige autenticación
codigo=$(http "$URL/api/v1/libros")
{ [ "$codigo" = "401" ] || [ "$codigo" = "403" ]; } && resultado 3 "Catálogo protegido sin token (401/403)" OK \
  || resultado 3 "Catálogo protegido sin token (401/403)" FALLA "HTTP $codigo"

# A4. Un login con credenciales inválidas se rechaza con 401 (no 500)
codigo=$(http -X POST "$URL/api/v1/auth/login" -H 'Content-Type: application/json' \
  -d '{"email":"noexiste@biblioteca.cl","password":"incorrecta"}')
[ "$codigo" = "401" ] && resultado 4 "Login inválido rechazado (401)" OK \
  || resultado 4 "Login inválido rechazado (401)" FALLA "HTTP $codigo"

# A5. Registro de un usuario nuevo
codigo=$(http -X POST "$URL/api/v1/auth/register" -H 'Content-Type: application/json' \
  -d "{\"nombre\":\"Prueba\",\"apellido\":\"Aceptacion\",\"email\":\"$EMAIL\",\"password\":\"$CLAVE\"}")
[ "$codigo" = "201" ] && resultado 5 "Registro de usuario nuevo (201)" OK \
  || resultado 5 "Registro de usuario nuevo (201)" FALLA "HTTP $codigo"

# A6. Login del usuario registrado entrega un JWT
codigo=$(http -X POST "$URL/api/v1/auth/login" -H 'Content-Type: application/json' \
  -d "{\"email\":\"$EMAIL\",\"password\":\"$CLAVE\"}")
TOKEN=$(sed -n 's/.*"token":"\([^"]*\)".*/\1/p' /tmp/aceptacion-cuerpo)
{ [ "$codigo" = "200" ] && [ -n "$TOKEN" ]; } && resultado 6 "Login correcto entrega token JWT" OK \
  || resultado 6 "Login correcto entrega token JWT" FALLA "HTTP $codigo"

# A7. Con el token se lista el catálogo (datos iniciales de PostgreSQL)
codigo=$(http "$URL/api/v1/libros" -H "Authorization: Bearer $TOKEN")
{ [ "$codigo" = "200" ] && grep -q '"isbn"' /tmp/aceptacion-cuerpo; } && resultado 7 "Catálogo de libros con token (200 y datos)" OK \
  || resultado 7 "Catálogo de libros con token (200 y datos)" FALLA "HTTP $codigo"

# A8. Con el token se consultan los recursos físicos
codigo=$(http "$URL/api/v1/recursos" -H "Authorization: Bearer $TOKEN")
[ "$codigo" = "200" ] && resultado 8 "Recursos físicos con token (200)" OK \
  || resultado 8 "Recursos físicos con token (200)" FALLA "HTTP $codigo"

echo ""
echo "Pruebas de aceptación: $OK correctas, $FALLAS con falla."
echo "" >> "$RESUMEN"
echo "**Resultado:** $OK correctas, $FALLAS con falla." >> "$RESUMEN"

[ "$FALLAS" -eq 0 ]
