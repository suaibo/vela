FROM python:3.11-slim-bookworm@sha256:ef56ae98435cc40d8a27020b0b32a9941515acd5840f0fba34858bb34dd362d1
ENV PYTHONDONTWRITEBYTECODE=1 PYTHONUNBUFFERED=1
WORKDIR /srv/vela
COPY requirements.txt requirements-linux.lock ./
RUN pip install --disable-pip-version-check --no-cache-dir -r requirements.txt -c requirements-linux.lock && pip check
COPY memory/ memory/
COPY migrations/ migrations/
COPY ops/serve.py ops/serve.py
USER 65532:65532
CMD ["python", "-m", "ops.serve"]
