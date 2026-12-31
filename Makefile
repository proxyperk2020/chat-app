.PHONY: dev migrate test lint downgrade

dev:
	docker compose up --build

migrate:
	docker compose exec app alembic upgrade head

downgrade:
	docker compose exec app alembic downgrade -1

test:
	pytest tests/ -v

lint:
	ruff check .
