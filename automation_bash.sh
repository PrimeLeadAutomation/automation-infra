#!/usr/bin/env bash
# Cria ou atualiza todas as stacks. Pode rodar de novo: só aplica o que mudou.
# Ordem: network → message → compute → monitoring → storage.
#
# Variáveis (exporte antes ou passe na frente do comando):
#   DOCKERHUB_USERNAME  obrigatório — dono das imagens primelead-*
#   IMAGE_TAG           padrão: latest
#   DOMAIN_NAME         padrão: primelead-automation.com (vazio = usa o DNS do ALB)
#   CERTIFICATE_ARN     opcional — certificado do ACM; vazio = HTTPS pelo Cloudflare
#   KEY_NAME            padrão: vockey (key pair que já vem no Learner Lab)
#
# Exemplo: DOCKERHUB_USERNAME=meuusuario ./automation_bash.sh
set -euo pipefail
cd "$(dirname "$0")"

: "${DOCKERHUB_USERNAME:?Defina DOCKERHUB_USERNAME (usuário do Docker Hub)}"
IMAGE_TAG="${IMAGE_TAG:-latest}"
DOMAIN_NAME="${DOMAIN_NAME-primelead-automation.com}"
CERTIFICATE_ARN="${CERTIFICATE_ARN:-}"
KEY_NAME="${KEY_NAME:-vockey}"

deploy() {
  local stack=$1 template=$2; shift 2
  echo "==> $stack"
  aws cloudformation deploy \
    --stack-name "$stack" \
    --template-file "$template" \
    --no-fail-on-empty-changeset \
    "$@"
}

deploy network-stack net/network_automation.yaml
deploy message-stack message_automation/message_automation.yaml
deploy compute-stack computing/compute_automation.yaml \
  --parameter-overrides \
    KeyName="$KEY_NAME" \
    DockerHubUser="$DOCKERHUB_USERNAME" \
    ImageTag="$IMAGE_TAG" \
    DomainName="$DOMAIN_NAME" \
    CertificateArn="$CERTIFICATE_ARN"
deploy monitoring-stack monitoring/monitoring_automation.yaml
deploy storage-stack storage/pipeline_automation.yaml

echo
aws cloudformation describe-stacks --stack-name compute-stack \
  --query "Stacks[0].Outputs[?OutputKey=='FrontendLoadBalancerDnsName' || OutputKey=='SiteUrl' || OutputKey=='GrafanaPublicIp'].[OutputKey,OutputValue]" \
  --output table
