# 🧩 Desafio: "File Ingestor" Local com LocalStack

## 🧠 Objetivo

Construir um **pipeline de ingestão de ficheiros totalmente local**, simulando a nuvem AWS com o **LocalStack**.

### 🔄 Fluxo do Sistema
1. Um ficheiro é enviado para um bucket S3 (`ingestor-raw`).
2. Uma **Função Lambda** é disparada, extrai metadados (checksum, tamanho) e grava um item no **DynamoDB** com o estado `RAW`.
3. A Lambda move o ficheiro para o bucket `ingestor-processed`.
4. A Lambda atualiza o item no DynamoDB para o estado `PROCESSED` e adiciona a data de processamento.
5. Uma **API** (API Gateway + Lambda) permite consultar os registos no DynamoDB através dos endpoints:
   - `GET /files`
   - `GET /files/{id}`

---

## ⚙️ Stack de Tecnologia

| Componente | Descrição |
|-------------|------------|
| **Simulador de Cloud** | LocalStack |
| **Serviços AWS simulados** | S3, Lambda, DynamoDB, API Gateway, IAM |
| **Linguagem da Lambda** | Python 3.9 |
| **Infraestrutura** | Docker Compose |
| **Scripts** | Bash (Shell) |

---

## 📁 Estrutura do Projeto

```
.
├── docker-compose.yml         # Define o serviço do LocalStack
├── README.md                  # Este ficheiro
├── test.sh                    # Script de teste para validar o pipeline
│
├── scripts/
│   └── init-aws.sh            # Script de inicialização (cria buckets, tabelas, lambdas)
│
└── src/
    ├── lambda_api/
    │   └── lambda_function.py  # Código da Lambda para a API (GET /files)
    │
    └── lambda_ingest/
        └── lambda_function.py  # Código da Lambda de ingestão (Trigger S3)
```

---

## 🧩 1. Pré-requisitos

Antes de começar, certifique-se de que **instalou e está a executar** os seguintes programas no seu computador:

1. **Docker Desktop**  
   Essencial para executar o LocalStack.  
   🔗 [Transferir o Docker Desktop](https://www.docker.com/products/docker-desktop/)

2. **Python (versão 3.9+)**  
   Necessário para instalar as ferramentas de linha de comando da AWS.  
   🔗 [Transferir o Python](https://www.python.org/downloads/windows/)  
   ⚠️ **IMPORTANTE (Windows):** Durante a instalação, marque a opção **"Add Python to PATH"**.

3. **Git Bash (Windows)**  
   Fornece um terminal compatível com Linux, necessário para executar os scripts `.sh`.  
   🔗 [Transferir o Git for Windows](https://git-scm.com/downloads)

> 💡 **Todos os comandos abaixo devem ser executados no terminal Git Bash.**

---

## 🧱 2. Instalação das Dependências (Apenas na 1ª vez)

### A. Instalar `awscli-local`
Permite enviar comandos AWS diretamente para o LocalStack.

```bash
pip install awscli-local
```

Se ocorrer o erro `pip: command not found`, reinicie o terminal após instalar o Python com “Add to PATH” ativado.

---

### B. Instalar `jq`
Ferramenta para formatar e ler JSON no terminal.

**Para Windows (via Winget):**
```bash
winget install jqlang.jq
```

**Alternativa (via Chocolatey):**
```bash
choco install jq
```

---

## 🛠️ 3. Configuração do Projeto (Apenas na 1ª vez)

### A. Corrigir Quebras de Linha (CRLF → LF)
O Linux (dentro do Docker) não consegue ler scripts salvos com o formato CRLF.

1. Abra `scripts/init-aws.sh` no VS Code.  
2. No canto inferior direito, clique em **"CRLF"**.  
3. Escolha **"LF"**.  
4. Guarde o ficheiro (**Ctrl + S**).

---

### B. Permitir Execução do Script de Teste
Dê permissão de execução ao ficheiro `test.sh`:

```bash
chmod +x test.sh
```

---

## 🚀 4. Como Executar o Projeto

Siga **esta sequência exata** sempre que quiser subir e testar o ambiente:

### 🧩 Passo 1: Subir o Ambiente Docker
Inicia o container do LocalStack em segundo plano:

```bash
docker compose up -d
```

> ⚠️ Se aparecer o erro `"dockerDesktopLinuxEngine not found"`, inicie o Docker Desktop e tente novamente.

---

### 🧩 Passo 2: Corrigir Permissões no Container
Corrige a permissão do script `init-aws.sh` dentro do container:

```bash
MSYS_NO_PATHCONV=1 docker compose exec localstack chmod +x /docker-entrypoint-initaws.d/init-aws.sh
```

---

### 🧩 Passo 3: Reiniciar o Container
Agora que o script é executável, reinicie o LocalStack:

```bash
docker compose restart localstack
```

---

### 🧩 Passo 4: Monitorizar os Logs
Abra um **segundo terminal** e veja os logs para confirmar a criação dos recursos:

```bash
docker compose logs -f localstack
```

Espere até ver as mensagens:
```
--- Criando Recursos (S3, DynamoDB) ---
--- Criando Role IAM para Lambdas ---
--- Empacotando e Criando Lambda 'lambda_ingest' ---
--- Empacotando e Criando Lambda 'lambda_api' ---
--- Configurando API Gateway ---
--- Provisionamento Concluído! ---
```

---

### 🧩 Passo 5: Executar o Teste
Apenas depois de ver `--- Provisionamento Concluído! ---`, execute:

```bash
./test.sh
```

🔍 O script fará automaticamente:

1. Envio de um ficheiro para o bucket `ingestor-raw`.
2. Espera pela execução da Lambda.
3. Verificação do ficheiro no bucket `ingestor-processed`.
4. Consulta da API (`GET /files/{id}`).
5. Exibição do resultado JSON com o estado `PROCESSED`.

Mensagem final esperada:
```
--- Teste concluído com sucesso! ---
```

---

## 🧹 5. Como Parar e Limpar o Ambiente

Para parar o LocalStack e apagar todos os volumes e dados criados:

```bash
docker compose down -v
```

---