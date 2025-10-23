#!/bin/bash
set -euo pipefail

# Define o endpoint do LocalStack
export LOCALSTACK_ENDPOINT_URL=http://localstack:4566
export AWS_DEFAULT_REGION=us-east-1

echo "--- Aguardando LocalStack ficar pronto... ---"
# Aguarda a porta 4566 estar acessível
while ! curl -s ${LOCALSTACK_ENDPOINT_URL}/_localstack/health | grep '"s3": "running"'; do
  sleep 2
done

echo "--- Criando Recursos (S3, DynamoDB) ---"

# Criar buckets S3
awslocal s3api create-bucket --bucket ingestor-raw
awslocal s3api create-bucket --bucket ingestor-processed

# Criar tabela DynamoDB
awslocal dynamodb create-table \
  --table-name files \
  --attribute-definitions AttributeName=pk,AttributeType=S \
  --key-schema AttributeName=pk,KeyType=HASH \
  --provisioned-throughput ReadCapacityUnits=5,WriteCapacityUnits=5

echo "--- Criando Role IAM para Lambdas ---"
ROLE_ARN=$(awslocal iam create-role \
  --role-name lambda-executor \
  --assume-role-policy-document '{"Version": "2012-10-17","Statement": [{ "Effect": "Allow", "Principal": {"Service": "lambda.amazonaws.com"}, "Action": "sts:AssumeRole"}]}' \
  --query 'Role.Arn' --output text)

# Anexa políticas
awslocal iam attach-role-policy --role-name lambda-executor --policy-arn arn:aws:iam::aws:policy/AmazonS3FullAccess
awslocal iam attach-role-policy --role-name lambda-executor --policy-arn arn:aws:iam::aws:policy/AmazonDynamoDBFullAccess

echo "--- Empacotando e Criando Lambda 'lambda_ingest' ---"
cd /var/task/src/lambda_ingest
zip /tmp/lambda_ingest.zip lambda_function.py

# Cria a Lambda de ingestão
LAMBDA_INGEST_ARN=$(awslocal lambda create-function \
  --function-name lambda-ingest \
  --runtime python3.9 \
  --role ${ROLE_ARN} \
  --handler lambda_function.lambda_handler \
  --zip-file fileb:///tmp/lambda_ingest.zip \
  --environment "Variables={LOCALSTACK_ENDPOINT_URL=http://localstack:4566}" \
  --query 'FunctionArn' --output text)

# Adiciona permissão para o S3 invocar a Lambda
awslocal lambda add-permission \
  --function-name lambda-ingest \
  --statement-id s3-invoke \
  --action "lambda:InvokeFunction" \
  --principal s3.amazonaws.com \
  --source-arn arn:aws:s3:::ingestor-raw

# Configura o Trigger S3
awslocal s3api put-bucket-notification-configuration \
  --bucket ingestor-raw \
  --notification-configuration '{
      "LambdaFunctionConfigurations": [
          {
              "LambdaFunctionArn": "'${LAMBDA_INGEST_ARN}'",
              "Events": ["s3:ObjectCreated:*"]
          }
      ]
  }'

echo "--- Empacotando e Criando Lambda 'lambda_api' ---"
cd /var/task/src/lambda_api
zip /tmp/lambda_api.zip lambda_function.py

# Cria a Lambda da API
LAMBDA_API_ARN=$(awslocal lambda create-function \
  --function-name lambda-api \
  --runtime python3.9 \
  --role ${ROLE_ARN} \
  --handler lambda_function.lambda_handler \
  --zip-file fileb:///tmp/lambda_api.zip \
  --environment "Variables={LOCALSTACK_ENDPOINT_URL=http://localstack:4566}" \
  --query 'FunctionArn' --output text)

echo "--- Configurando API Gateway ---"
API_ID=$(awslocal apigateway create-rest-api \
  --name "File Ingestor API" \
  --query 'id' --output text)

ROOT_RESOURCE_ID=$(awslocal apigateway get-resources \
  --rest-api-id ${API_ID} \
  --query 'items[?path==`/`].id' --output text)

# Cria o recurso /files
FILES_RESOURCE_ID=$(awslocal apigateway create-resource \
  --rest-api-id ${API_ID} \
  --parent-id ${ROOT_RESOURCE_ID} \
  --path-part "files" \
  --query 'id' --output text)

# Adiciona o método GET em /files
awslocal apigateway put-method \
  --rest-api-id ${API_ID} \
  --resource-id ${FILES_RESOURCE_ID} \
  --http-method GET \
  --authorization-type "NONE"

awslocal apigateway put-integration \
  --rest-api-id ${API_ID} \
  --resource-id ${FILES_RESOURCE_ID} \
  --http-method GET \
  --type AWS_PROXY \
  --integration-http-method POST \
  --uri arn:aws:apigateway:${AWS_DEFAULT_REGION}:lambda:path/2015-03-31/functions/${LAMBDA_API_ARN}/invocations

# Cria o recurso /files/{id}
FILE_ID_RESOURCE_ID=$(awslocal apigateway create-resource \
  --rest-api-id ${API_ID} \
  --parent-id ${FILES_RESOURCE_ID} \
  --path-part "{id}" \
  --query 'id' --output text)

awslocal apigateway put-method \
  --rest-api-id ${API_ID} \
  --resource-id ${FILE_ID_RESOURCE_ID} \
  --http-method GET \
  --authorization-type "NONE"

awslocal apigateway put-integration \
  --rest-api-id ${API_ID} \
  --resource-id ${FILE_ID_RESOURCE_ID} \
  --http-method GET \
  --type AWS_PROXY \
  --integration-http-method POST \
  --uri arn:aws:apigateway:${AWS_DEFAULT_REGION}:lambda:path/2015-03-31/functions/${LAMBDA_API_ARN}/invocations

# Faz o deploy da API
awslocal apigateway create-deployment \
  --rest-api-id ${API_