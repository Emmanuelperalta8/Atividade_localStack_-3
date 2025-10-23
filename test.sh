#!/bin/bash
set -eo pipefail

# Endpoint local
ENDPOINT_URL=http://localhost:4566

echo "--- Aguardando API Gateway ficar pronta... ---"
API_ID=""
until [ -n "$API_ID" ]; do
  # Tenta buscar a API e ignora erros do jq se não houver JSON (2>/dev/null)
API_ID=$(awslocal apigateway get-rest-apis | jq -r '.items[0].id' 2>/dev/null || true)  
  # Verifica se o ID não é nulo ou a string "null"
  if [ -n "$API_ID" ] && [ "$API_ID" != "null" ]; then
    echo "API Gateway encontrada: ${API_ID}"
    break
  fi
  
  echo "Ainda aguardando... (API não encontrada, tentando de novo em 3s)"
  sleep 3
done

# Constrói a URL da API
API_URL="http://localhost:4566/restapis/${API_ID}/dev/_user_request_"


# Arquivo de teste
FILENAME="teste-$(date +%s).txt"
echo "Este é um arquivo de teste para o desafio." > ${FILENAME}

echo "--- 1. Fazendo upload para s3://ingestor-raw ---"
awslocal s3 cp ${FILENAME} s3://ingestor-raw/${FILENAME}

echo "--- 2. Aguardando processamento da Lambda (10s) ---"
echo "(Você pode ver os logs da lambda em outro terminal com: docker compose logs -f localstack)"
sleep 10

echo "--- 3. Verificando se o arquivo foi movido para s3://ingestor-processed ---"
awslocal s3 ls s3://ingestor-processed/

echo "--- 4. Consultando o item no DynamoDB (GET /files/{id}) ---"
echo "Buscando: ${API_URL}/files/${FILENAME}"
# Usamos 'curl -f' para fazer o script falhar se a API retornar 404 ou 500
curl -sf ${API_URL}/files/${FILENAME} | jq .

echo "Verificando status..."
STATUS=$(curl -sf ${API_URL}/files/${FILENAME} | jq -r '.Item.status')
if [ "$STATUS" != "PROCESSED" ]; then
    echo "Erro! Status esperado 'PROCESSED', mas veio '${STATUS}'"
    # (Opcional) Mostra os logs do container para ajudar a debugar
    echo "--- Logs do LocalStack: ---"
    docker compose logs localstack
    echo "--------------------------"
    exit 1
fi

echo "--- 5. Listando itens do DynamoDB (GET /files) ---"
curl -sf ${API_URL}/files | jq .

echo "---"
echo "--- Teste concluído com sucesso! ---"
echo "---"

# Limpa o arquivo local
rm ${FILENAME}