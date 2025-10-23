.PHONY: up down logs

# Sobe os containers em background
up:
	@echo "Subindo LocalStack (docker-compose up)..."
	@docker-compose up -d
	@echo "LocalStack pronto!"

# Derruba os containers e remove volumes
down:
	@echo "Derrubando LocalStack (docker-compose down)..."
	@docker-compose down -v
	@echo "Ambiente limpo."

# Mostra os logs do LocalStack
logs:
	@docker-compose logs -f localstack