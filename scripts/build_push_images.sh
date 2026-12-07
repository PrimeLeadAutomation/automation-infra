#!/usr/bin/env bash
# Gera e publica no Docker Hub as três imagens que a EC2 baixa:
#   <usuario>/primelead-backend, primelead-frontend e primelead-database
# Sempre em linux/amd64 (as EC2 são x86; o Mac M1/M2/M3 é arm64).
#
# Pré-requisito: docker login (com o mesmo usuário).
# Uso: DOCKERHUB_USERNAME=meuusuario scripts/build_push_images.sh [tag]
#   tag padrão: data e hora (ex. 2026.12.06-2130); latest é sempre publicada também.
set -euo pipefail
cd "$(dirname "$0")/../.."   # pasta PI, onde ficam os repositórios

: "${DOCKERHUB_USERNAME:?Defina DOCKERHUB_USERNAME (usuário do Docker Hub)}"
TAG="${1:-$(date +%Y.%m.%d-%H%M)}"

docker buildx inspect primelead >/dev/null 2>&1 || docker buildx create --name primelead >/dev/null
docker buildx use primelead

build() {
  local repo=$1 image=$2
  [ -d "$repo" ] || { echo "Pasta $repo não encontrada em $(pwd)"; exit 1; }
  echo "==> $image:$TAG  (repo $repo, branch $(git -C "$repo" branch --show-current), commit $(git -C "$repo" rev-parse --short HEAD))"
  if [ -n "$(git -C "$repo" status --porcelain)" ]; then
    echo "    aviso: $repo tem alterações não commitadas, que entram na imagem"
  fi
  docker buildx build --platform linux/amd64 \
    -t "$DOCKERHUB_USERNAME/$image:$TAG" \
    -t "$DOCKERHUB_USERNAME/$image:latest" \
    --push "$repo"
}

build database_sql  primelead-database
build back-end      primelead-backend
build lib-front-end primelead-frontend

echo
echo "Publicado: tag $TAG e latest."
