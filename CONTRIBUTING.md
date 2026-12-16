# Guía de contribución

Gracias por contribuir al proyecto Biblioteca. El detalle completo de la estrategia (modelos comparados, convenciones, reglas y comandos) está en [docs/estrategia-ramas.md](docs/estrategia-ramas.md).

## Ramas (Git Flow simplificado)

- `main`: versión en producción. Protegida; solo recibe Pull Requests desde `develop` o `hotfix/*`. Cada merge despliega en AWS (EC2 y EKS) tras la aprobación del revisor.
- `develop`: integración de funcionalidades terminadas. Cada push publica las imágenes en Docker Hub.
- `feature/<descripcion>`: una funcionalidad; nace de `develop` y vuelve a `develop` por Pull Request.
- `hotfix/<descripcion>`: corrección urgente; nace de `main`, vuelve a `main` por Pull Request y luego se integra en `develop`.

## Flujo de trabajo

1. Actualiza `develop` y crea tu rama `feature/...`.
2. Realiza un cambio pequeño y comprobable, con pruebas si corresponde.
3. Crea commits siguiendo Conventional Commits.
4. Publica la rama y abre un Pull Request hacia `develop`.
5. Revisa los checks de GitHub Actions y haz merge cuando estén en verde.
6. Para liberar, abre un Pull Request `develop → main`.

Ejemplo:

```bash
git switch develop
git pull origin develop
git switch -c feature/busqueda-por-autor
git add .
git commit -m "feat(catalogo): búsqueda de libros por autor"
git push -u origin feature/busqueda-por-autor
gh pr create --base develop
```

## Mensajes de commit

Usa mensajes breves que expliquen el propósito del cambio. Ejemplos:

```text
docs: agrega documentos Markdown
fix: corrige configuración del gateway
feat: agrega endpoint de búsqueda
ci: actualiza pipeline de despliegue
```

## Pull Requests

El Pull Request debe indicar:

- Qué se modificó.
- Por qué se realizó el cambio.
- Cómo se comprobó.

No se deben incluir credenciales, claves privadas, archivos `.pem`, contraseñas o secretos.

## Revisión

Antes del merge:

- El proyecto debe compilar.
- El workflow de validación debe finalizar correctamente.
- El diff del Pull Request debe corresponder al cambio solicitado.
