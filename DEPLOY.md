# Deploy do PrimeLead em primelead-automation.com (AWS Academy Learner Lab)

```text
navegador ──HTTPS──> Cloudflare (DNS + certificado) ──HTTP──> ALB ──> front (Nginx, ASG 1–2)
                                                                     └─ /api ──> EC2 privada: API + MySQL
```

- O front serve o React e repassa `/api` para a API. Para o navegador, site e API têm a mesma origem, então não há CORS.
- Os segredos da API (Foundry, e-mail, Google, chave do 2FA) ficam no **SSM Parameter Store** em `/primelead/prod/`. Eles não ficam no git nem no template.
- As senhas do MySQL são geradas na própria EC2 no primeiro boot e ficam em `/opt/primelead/db.env`.

## 1. Instalar e preparar (uma vez)

| O quê | Como |
| --- | --- |
| AWS CLI v2 | `brew install awscli` |
| Docker Desktop | já instalado; deixe-o aberto |
| Conta no Docker Hub | https://hub.docker.com → depois `docker login` no terminal |
| Conta no Cloudflare | https://dash.cloudflare.com (plano Free) |
| Domínio | No Cloudflare: **Domain Registration → Register Domains** → `primelead-automation.com` (~US$10/ano). Comprado ali, o DNS já fica no Cloudflare. |

> Se comprar o domínio em outro lugar (Registro.br, Namecheap...), adicione o site no Cloudflare e troque os *nameservers* no registrador pelos dois que o Cloudflare mostrar.

## 2. Credenciais do Learner Lab (a cada sessão)

1. No AWS Academy: **Start Lab** e espere a bolinha ficar verde.
2. Em **AWS Details → AWS CLI → Show**, copie o bloco inteiro para `~/.aws/credentials`.
3. Teste com `aws sts get-caller-identity`.
4. Teste também `aws configure set region us-east-1`.

As credenciais expiram com a sessão (4 h). Se aparecer `ExpiredToken`, copie de novo.

## 3. Publicar as imagens

Da pasta `automation-infra`, com os repositórios nas branches que vão para produção:

```bash
export DOCKERHUB_USERNAME=seu-usuario
scripts/build_push_images.sh
```

O script gera `primelead-database`, `primelead-backend` e `primelead-frontend` em `linux/amd64`. A primeira vez leva alguns minutos.

## 4. Gravar os segredos

```bash
scripts/put_secrets.sh            # lê ../back-end/.env
```

O script envia apenas as chaves `FOUNDRY_*`, `MAIL_*`, `GOOGLE_CLIENT_ID/SECRET`, `SMS_*` e `REQUIRE_2FA`. Na primeira vez, também cria a `PRIMELEAD_ENCRYPTION_KEY`. **Nunca apague nem troque essa chave**, porque ela invalida o 2FA de todo mundo.

## 5. Subir a infra

```bash
DOCKERHUB_USERNAME=seu-usuario ./automation_bash.sh
```

Leva uns 15–20 minutos. No fim aparece uma tabela com `FrontendLoadBalancerDnsName` (algo como `arq-infra-frontend-alb-123.us-east-1.elb.amazonaws.com`).

> **Já existia uma `compute-stack` antiga no lab?** O UserData só roda no primeiro boot, então a EC2 antiga não pega a configuração nova. Apague as stacks `monitoring-stack` e depois `compute-stack` no console do CloudFormation e rode o script de novo. Os dados do MySQL antigo são perdidos.

Espere uns 5 minutos depois do fim, para o MySQL inicializar e a API subir. Depois teste: `curl http://<FrontendLoadBalancerDnsName>/health` deve responder `ok ...`.

## 6. Apontar o domínio (Cloudflare)

1. **DNS → Records → Add record**:
   - Tipo `CNAME`, nome `@`, destino `<FrontendLoadBalancerDnsName>`, **Proxied** (nuvem laranja).
   - Tipo `CNAME`, nome `www`, destino `primelead-automation.com`, **Proxied**.
2. **SSL/TLS → Overview**: modo **Flexible**. O ALB recebe em HTTP; o Cloudflare entrega HTTPS ao navegador.
3. **SSL/TLS → Edge Certificates**: ligue **Always Use HTTPS**.

Em poucos minutos o site abre em https://primelead-automation.com.

### Opcional: HTTPS também entre Cloudflare e AWS

1. No ACM (us-east-1), em **Request certificate**, peça `primelead-automation.com` e `*.primelead-automation.com` com validação por DNS.
2. Crie no Cloudflare os CNAMEs de validação que o ACM mostrar, com a nuvem **cinza**.
3. Quando o certificado estiver *Issued*, rode `CERTIFICATE_ARN=arn:aws:acm:... DOCKERHUB_USERNAME=seu-usuario ./automation_bash.sh`.
4. Troque o modo SSL do Cloudflare para **Full (strict)**.

Se o certificado for para o ALB e o Cloudflare ficar em Flexible, o site entra em loop de redirecionamento.

## 7. Login com Google (opcional)

1. Em https://console.cloud.google.com/apis/credentials, crie um *ID do cliente OAuth* do tipo **Aplicativo da Web**.
2. Preencha **Origem JavaScript** com `https://primelead-automation.com`.
3. Preencha **URI de redirecionamento** com `https://primelead-automation.com/api/v1/auth/google/callback`.
4. Coloque `GOOGLE_CLIENT_ID` e `GOOGLE_CLIENT_SECRET` no `back-end/.env`.
5. Rode `scripts/put_secrets.sh` e aplique na EC2 (passo 8).

## 8. Atualizar uma versão

```bash
scripts/build_push_images.sh                        # imagens novas (latest)
```

- **API/banco:** entre na EC2 privada pelo console (EC2 → `arq-infra-ec2-private` → Connect → Session Manager) e rode `sudo /opt/primelead/deploy.sh`. O script relê os segredos e atualiza os containers.
- **Front:** troque as instâncias do ASG com o comando abaixo.

```bash
aws autoscaling start-instance-refresh --auto-scaling-group-name \
  "$(aws cloudformation describe-stacks --stack-name compute-stack \
     --query "Stacks[0].Outputs[?OutputKey=='FrontendAutoScalingGroupName'].OutputValue" --output text)"
```

O banco só roda os scripts SQL na **primeira** criação do volume. Uma migração nova (V8...) num banco que já existe precisa ser aplicada à mão.

## Limitações do Learner Lab

- Quando a sessão acaba, **as EC2 param e o site sai do ar**. Ao dar *Start Lab* de novo, elas voltam e os containers sobem sozinhos (`restart: unless-stopped`). O endereço do ALB não muda, então o DNS continua valendo.
- NAT Gateway e ALB **continuam cobrando** (~US$1,30/dia) mesmo com o lab parado. Acompanhe o saldo no painel do Academy. Para o projeto acabar sem gastar crédito, apague as stacks na ordem inversa.
- O Learner Lab não deixa registrar domínio no Route 53, por isso o domínio fica no Cloudflare.

## Problemas comuns

| Sintoma | Onde olhar |
| --- | --- |
| Site dá 502/503 | Target Group sem instância *healthy*: veja o log `/var/log/frontend-userdata.log` na instância do front |
| Tela abre, mas login dá erro | API ainda subindo ou caída: na EC2 privada, `cd /opt/primelead && sudo docker compose logs -f backend` |
| `Schema-validation` no log da API | Imagem do banco e da API de versões diferentes; publique as duas juntas e recrie o volume |
| Imagem não baixa | Repositório no Docker Hub privado; deixe-o público ou rode `docker login` na EC2 |
| Primeiro boot da EC2 privada | `/var/log/primelead-userdata.log` |
