#!/usr/bin/env bash
# ============================================================
# DEMOSTRACIÓN: EL PIPELINE SE DETIENE ANTE FALLAS CRÍTICAS
# ============================================================
# Crea una rama desde develop con una falla intencional y abre un
# Pull Request a main. El pipeline debe quedar en rojo y la
# branch protection debe bloquear el merge.
#
# Uso: bash scripts/demo-falla.sh <tipo>
#   secreto       Contraseña escrita en application.yml
#                 -> la detiene "0. Auditoría de cumplimiento" (control C04)
#   dependencia   Dependencia con vulnerabilidad crítica (Log4Shell)
#                 -> la detiene "1. Snyk - Dependencias"
#   prueba        Prueba unitaria que falla
#                 -> la detiene "2. Pruebas JUnit + JaCoCo"
#
# Después de revisar el resultado, cerrar el PR y borrar la rama:
#   gh pr close <numero> --delete-branch
# ============================================================
set -euo pipefail

TIPO="${1:?Uso: bash scripts/demo-falla.sh secreto|dependencia|prueba}"
RAMA="demo/falla-$TIPO"

git fetch -q origin
git switch -c "$RAMA" origin/develop

case "$TIPO" in
  secreto)
    # Contraseña de base de datos escrita directamente en la configuración
    sed -i 's/    password: \${DB_PASSWORD}       # Credencial de PostgreSQL desde variable de entorno/    password: alone15/' \
      ms-catalogo/src/main/resources/application.yml
    TITULO="demo: credencial escrita en application.yml (debe fallar la auditoría)"
    ;;
  dependencia)
    # log4j-core 2.14.1 tiene CVE-2021-44228 (Log4Shell), severidad crítica
    sed -i '0,/<dependencies>/s//<dependencies>\n        <dependency>\n            <groupId>org.apache.logging.log4j<\/groupId>\n            <artifactId>log4j-core<\/artifactId>\n            <version>2.14.1<\/version>\n        <\/dependency>/' \
      ms-catalogo/pom.xml
    TITULO="demo: dependencia con vulnerabilidad crítica Log4Shell (debe fallar Snyk)"
    ;;
  prueba)
    # El servicio devuelve 2 usuarios, pero la prueba ahora espera 3
    sed -i 's/assertEquals(2, usuarioService.findAll().size());/assertEquals(3, usuarioService.findAll().size());/' \
      ms-usuarios/src/test/java/cl/triskeledu/usuarios/service/UsuarioServiceTest.java
    TITULO="demo: prueba unitaria que falla (deben fallar las pruebas)"
    ;;
  *)
    echo "Tipo no válido: $TIPO (usar secreto, dependencia o prueba)"
    exit 1
    ;;
esac

git add -A
git commit -m "$TITULO"
git push -u origin "$RAMA"
gh pr create --base main --head "$RAMA" --title "$TITULO" \
  --body "Pull Request de demostración (IE6): el pipeline debe detenerse y la protección de main debe impedir el merge. No hacer merge."

echo
echo "PR creado. Revisa el pipeline en: gh pr checks --watch"
