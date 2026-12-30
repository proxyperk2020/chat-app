.PHONY: dev migrate test lint
dev: docker-compose up --build
migrate: docker-compose exec app alembic upgrade head
test: pytest tests/ -v
lint: ruff check .
