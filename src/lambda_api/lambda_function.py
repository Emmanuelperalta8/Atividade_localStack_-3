import boto3
import os
import json
from decimal import Decimal

# Configuração
ENDPOINT_URL = os.environ.get("LOCALSTACK_ENDPOINT_URL", "http://localstack:4566")
dynamodb = boto3.resource("dynamodb", endpoint_url=ENDPOINT_URL)
table = dynamodb.Table("files")

# Helper para converter Decimal do DynamoDB para JSON
class DecimalEncoder(json.JSONEncoder):
    def default(self, obj):
        if isinstance(obj, Decimal):
            return float(obj)
        return super(DecimalEncoder, self).default(obj)

def build_response(status_code, body):
    return {
        "statusCode": status_code,
        "headers": {
            "Content-Type": "application/json",
            "Access-Control-Allow-Origin": "*" # CORS
        },
        "body": json.dumps(body, cls=DecimalEncoder)
    }

def lambda_handler(event, context):
    print("Evento API Gateway:", json.dumps(event))
    
    http_method = event.get("httpMethod")
    path = event.get("path")
    
    try:
        # Rota: GET /files/{id} [cite: 32]
        if http_method == "GET" and "pathParameters" in event and event["pathParameters"] and "id" in event["pathParameters"]:
            file_id = event["pathParameters"]["id"]
            pk = f"file#{file_id}" # [cite: 16]
            
            print(f"Buscando item por PK: {pk}")
            response = table.get_item(Key={"pk": pk})
            
            if "Item" not in response:
                return build_response(404, {"error": "Item not found"})
                
            return build_response(200, response["Item"])

        # Rota: GET /files [cite: 30]
        elif http_method == "GET" and path == "/files":
            print("Listando itens...")
            params = event.get("queryStringParameters") or {}
            
            scan_kwargs = {
                "Limit": 100 # [cite: 30]
            }
            
            # Nota: Esta implementação de filtro é pós-scan (lê tudo e filtra na Lambda).
            # Para produção, o ideal seria usar um GSI (Índice Secundário Global)
            # com 'status' ou 'processedAt' como chave e usar 'Query' em vez de 'Scan'.
            # Mas para o LocalStack, 'Scan' é suficiente.
            
            response = table.scan(**scan_kwargs)
            items = response.get("Items", [])
            
            # --- INÍCIO DA CORREÇÃO (Implementando filtros) ---
            
            filtered_items = []
            
            # Pega os parâmetros de filtro da URL
            status_filter = params.get("status")    # [cite: 30]
            from_date = params.get("from")          # 
            to_date = params.get("to")              # 

            for item in items:
                # 1. Filtro por 'status'
                if status_filter and item.get("status") != status_filter:
                    continue # Pula este item se o status não bater

                item_processed_at = item.get("processedAt")

                # 2. Filtro por 'from' (data inicial)
                # Pula se 'from' foi passado e (o item não tem data OU a data do item é anterior)
                if from_date and (not item_processed_at or item_processed_at < from_date):
                    continue 

                # 3. Filtro por 'to' (data final)
                # Pula se 'to' foi passado e (o item não tem data OU a data do item é posterior)
                if to_date and (not item_processed_at or item_processed_at > to_date):
                    continue

                # Se passou por todos os filtros, adiciona à lista
                filtered_items.append(item)
            
            # --- FIM DA CORREÇÃO ---
            
            return build_response(200, filtered_items)
            
        else:
            return build_response(404, {"error": "Not Found"})
            
    except Exception as e:
        print(f"Erro na API Lambda: {str(e)}")
        return build_response(500, {"error": "Internal Server Error"})