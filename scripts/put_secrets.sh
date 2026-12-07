#!/usr/bin/env bash
# Grava os segredos da API no SSM Parameter Store (SecureString), em /primelead/prod/.
# A EC2 privada lê esse caminho no boot e no /opt/primelead/deploy.sh.
# Nada disso vai para o git nem para o template do CloudFormation.
#
# Uso: scripts/put_secrets.sh [arquivo.env]
#   padrão: ../back-end/.env (o mesmo que você usa no desenvolvimento)
#
# Só as chaves abaixo são enviadas. Senhas do MySQL e SPRING_DATASOURCE_* locais
# ficam de fora: em produção elas são geradas na própria EC2.
set -euo pipefail
cd "$(dirname "$0")"

FILE="${1:-../../back-end/.env}"
PREFIX="${SECRETS_PATH:-/primelead/prod/}"
ALLOWED='^(FOUNDRY_[A-Z_]+|MAIL_[A-Z_]+|GOOGLE_CLIENT_ID|GOOGLE_CLIENT_SECRET|SMS_[A-Z_]+|REQUIRE_2FA|PRIMELEAD_ENCRYPTION_KEY)$'

[ -f "$FILE" ] || { echo "Arquivo $FILE não encontrado"; exit 1; }

put() {
  aws ssm put-parameter --name "$PREFIX$1" --value "$2" --type SecureString --overwrite >/dev/null
  echo "  ok  $1"
}

sent=0
while IFS= read -r line || [ -n "$line" ]; do
  [[ "$line" =~ ^[[:space:]]*# || "$line" != *=* ]] && continue
  key="${line%%=*}"; key="${key//[[:space:]]/}"
  value="${line#*=}"
  value="${value%\"}"; value="${value#\"}"; value="${value%\'}"; value="${value#\'}"
  [[ "$key" =~ $ALLOWED ]] || continue
  [ -n "$value" ] || continue
  put "$key" "$value"
  sent=$((sent + 1))
done < "$FILE"

# Chave que cifra os segredos do 2FA: criada uma vez e nunca trocada
# (trocar invalida o autenticador de todos os usuários).
if ! aws ssm get-parameter --name "${PREFIX}PRIMELEAD_ENCRYPTION_KEY" >/dev/null 2>&1; then
  put PRIMELEAD_ENCRYPTION_KEY "$(openssl rand -base64 32)"
  sent=$((sent + 1))
fi

echo "$sent parâmetro(s) gravado(s) em $PREFIX"
echo "Se a EC2 já está no ar, aplique com: sudo /opt/primelead/deploy.sh"
