import boto3
import os
import json
import hashlib
import urllib.parse
from datetime import datetime

# Configuração (usando o endpoint do LocalStack)
ENDPOINT_URL = os.environ.get("LOCALSTACK_ENDPOINT_URL", "http://localstack:4566")

s3 = boto3.client("s3", endpoint_url=ENDPOINT_URL)
dynamodb = boto3.client("dynamodb", endpoint_url=ENDPOINT_URL)

TABLE_NAME = "files"
PROCESSED_BUCKET = "ingestor-processed" # [cite: 12]

def calculate_sha256(bucket, key):
    """Calcula o SHA256 do objeto S3 fazendo stream."""
    s3_object = s3.get_object(Bucket=bucket, Key=key)
    body = s3_object["Body"]
    hash_sha256 = hashlib.sha256()
    
    try:
        for chunk in body.iter_chunks(chunk_size=4096):
            hash_sha256.update(chunk)
    finally:
        body.close()
        
    return hash_sha256.hexdigest()

def lambda_handler(event, context):
    print("Evento S3 recebido:", json.dumps(event))
    
    try:
        # 1. Obter dados do evento S3
        record = event["Records"][0]
        bucket = record["s3"]["bucket"]["name"]
        key = urllib.parse.unquote_plus(record["s3"]["object"]["key"])
        
        print(f"Processando: s3://{bucket}/{key}")
        
        # 2. Ler metadados e calcular checksum [cite: 23]
        metadata = s3.head_object(Bucket=bucket, Key=key)
        file_size = metadata.get("ContentLength")
        etag = metadata.get("ETag", "").strip('"')
        content_type = metadata.get("ContentType", "application/octet-stream")
        
        # Calcular checksum [cite: 19]
        checksum_sha256 = calculate_sha256(bucket, key)
        print(f"Metadados: Size={file_size}, ETag={etag}, Checksum={checksum_sha256}")

        # 3. Criar item no DynamoDB com status RAW [cite: 24, 25]
        pk = f"file#{key}" # [cite: 16]
        item = {
            "pk": {"S": pk},
            "bucket": {"S": bucket},
            "key": {"S": key},
            "size": {"N": str(file_size)},
            "etag": {"S": etag},
            "contentType": {"S": content_type}, # [cite: 18]
            "checksum": {"S": checksum_sha256}, # [cite: 19]
            "status": {"S": "RAW"}, # [cite: 17, 25]
        }
        dynamodb.put_item(TableName=TABLE_NAME, Item=item)
        print(f"Item gravado no DynamoDB com status RAW: {pk}")

        # 4. Mover arquivo para o bucket 'processed' [cite: 26]
        copy_source = {"Bucket": bucket, "Key": key}
        dest_key = key # Pode adicionar prefixo se quiser, ex: f"processed/{key}"
        
        s3.copy_object(
            CopySource=copy_source,
            Bucket=PROCESSED_BUCKET,
            Key=dest_key
        )
        s3.delete_object(Bucket=bucket, Key=key)
        print(f"Arquivo movido para s3://{PROCESSED_BUCKET}/{dest_key}")

        # 5. Atualizar item no DynamoDB com status PROCESSED [cite: 27]
        processed_at = datetime.utcnow().isoformat()
        
        dynamodb.update_item(
            TableName=TABLE_NAME,
            Key={"pk": {"S": pk}},
            UpdateExpression="SET #st = :s, #pa = :pa, #pb = :pb, #pk = :pk",
            ExpressionAttributeNames={
                "#st": "status",
                "#pa": "processedAt",
                "#pb": "bucket", # Atualiza o bucket para o de processados
                "#pk": "key"     # Atualiza a key se ela mudou (ex: prefixo)
            },
            ExpressionAttributeValues={
                ":s": {"S": "PROCESSED"}, # [cite: 17]
                ":pa": {"S": processed_at}, # [cite: 18]
                ":pb": {"S": PROCESSED_BUCKET},
                ":pk": {"S": dest_key}
            }
        )
        print(f"Item atualizado no DynamoDB com status PROCESSED: {pk}")
        
        return {"statusCode": 200, "body": json.dumps("Processado com sucesso!")}

    except Exception as e:
        print(f"Erro ao processar s3://{bucket}/{key}. Erro: {str(e)}")
        # (Opcional) Atualizar Dynamo com status ERROR
        raise e