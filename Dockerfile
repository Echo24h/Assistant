# The assistant's image: Python + the app, nothing else. No secret and no
# personal data inside: .env is given at run time, the data is a mounted
# folder (/data). Used by compose.yaml.
FROM python:3.12-slim

# No .pyc files, logs printed at once (docker compose logs).
ENV PYTHONDONTWRITEBYTECODE=1 \
    PYTHONUNBUFFERED=1 \
    ASSISTANT_DATA_DIR=/data

WORKDIR /app
# Dependencies first, read from pyproject.toml (one list, no copy of it):
# this layer is reused as long as pyproject.toml is unchanged.
COPY pyproject.toml ./
RUN python -c "import tomllib; print('\n'.join(tomllib.load(open('pyproject.toml', 'rb'))['project']['dependencies']))" > /tmp/requirements.txt \
 && pip install --no-cache-dir -r /tmp/requirements.txt
# Then the code (changes often: only this part is rebuilt).
COPY assistant ./assistant
RUN pip install --no-cache-dir --no-deps .

# Not root: the container runs as the host user (compose.yaml, user:).
ENTRYPOINT ["python", "-m", "assistant"]
CMD ["web"]
