# automation-infra

Essa automação é separada em 4 pilares da infraestrutura, sendo eles:
- Computação (EC2, Security Group, Elastic IP)
- Rede (VPC, subnets, Internet Gateway, NAT Gateway, rotas)
- Armazenamento (S3, Glue Database, Athena WorkGroup, Lambda)
- Mensageria (SNS: tópico e subscrição e-mail)

Sujeito a melhorias.

Arquitetura, stack, decisões técnicas e recursos externos de toda a solução: [doc.md](doc.md).

**Como subir o site em primelead-automation.com: [DEPLOY.md](DEPLOY.md).**

## Backend (instância privada)
A `PrivateInstance` sobe via UserData o backend Spring Boot (Kotlin) e um MySQL 8 com `docker compose`, em `/opt/backend`. O backend vem da imagem pública `izabellefigueiredo1/primelead-backend:latest` do Docker Hub (precisa ser `linux/amd64`). O banco é criado a partir de `database_sql/primelead_automation_script.sql`.

- **Provisionamento:** `./automation_bash.sh` cria as stacks; o script usa o key pair `myssh`. O template atual gera as credenciais do MySQL no primeiro boot.
- **Acesso:** API em `http://<PrivateInstancePrivateIp>:8081/api/v1`, só de dentro da VPC (ex.: n8n na instância pública). O MySQL não é exposto.
- **Logs:** `/var/log/userdata-backend.log` e `cd /opt/backend && docker compose logs -f`.
- **Atualizar:** publique a nova `latest` no Docker Hub, entre por SSH pela instância pública e rode `cd /opt/backend && docker compose pull && docker compose up -d`.

## Escalonamento vertical da EC2 privada

- A stack `monitoring` observa CPU (acima de 80% por 5 minutos) e memória (acima de 85%). CPU abaixo de 25% **e** memória abaixo de 60% por 30 minutos permitem reduzir a capacidade. Alarmes são reavaliados a cada cinco minutos, inclusive após cooldown ou stack ocupada.
- Os tipos permitidos são `t3.medium` e `t3.large`. A Lambda em `monitoring/monitoring_automation.yaml` cria um Change Set e só o executa se confirmar alteração in-place da `PrivateInstance`; substituições e mudanças inesperadas são bloqueadas e notificadas.
- A métrica de memória é publicada pelo CloudWatch Agent instalado via Systems Manager Association; a stack aguarda a associação concluir. O instance profile `LabInstanceProfile` precisa permitir Systems Manager (por exemplo, `AmazonSSMManagedInstanceCore`), `ssm:GetParameter` para a configuração e `cloudwatch:PutMetricData`. O `LabRole` usado pela Lambda precisa confiar em `lambda.amazonaws.com` e permitir `cloudformation:DescribeStacks`, `CreateChangeSet`, `DescribeChangeSet`, `ExecuteChangeSet`, `DeleteChangeSet`, `cloudwatch:DescribeAlarms`, `dynamodb:GetItem`, `PutItem`, `DeleteItem`, `sns:Publish` e gravação de logs.
- Falhas da Lambda, da atualização da stack, de entrega de eventos e ausência das métricas de memória são notificadas pelo tópico SNS.
- **Cada mudança de tipo para e reinicia a EC2**, interrompendo backend e MySQL. Antes de ativar em um ambiente com dados, faça snapshot do volume raiz e confira o Change Set para garantir que a instância não será substituída.
- Em ambientes já provisionados, atualize primeiro `compute-stack` (parâmetro e exports) e depois `monitoring-stack`.

## E-mail do SNS (ETL)
- **Sucesso** — Assunto: `ETL OK — {etapa}`. Corpo: texto fixo de sucesso, etapa, status, objetos S3 do disparo (se houver) e resumo (buckets/env, RequestId, função).
- **Erro** — Assunto: `[URGENTE] Erro na ETL — {etapa}`. Corpo: texto fixo de erro, etapa, código do erro e mensagem.
