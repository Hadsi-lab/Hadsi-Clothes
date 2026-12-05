FROM python:3.13-slim
WORKDIR /srv
COPY pyproject.toml ./
COPY wearwise_api ./wearwise_api
RUN pip install --no-cache-dir . && useradd -r wearwise
USER wearwise
EXPOSE 8080
CMD ["uvicorn", "--factory", "wearwise_api.main:create_app", "--host", "0.0.0.0", "--port", "8080", "--proxy-headers"]
