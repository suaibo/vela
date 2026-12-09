"""Entrypoint and authenticated readiness probe for the personal Compose stack."""
import os
from pathlib import Path
import sys
from urllib.request import Request, urlopen


def secret(name):
    return (Path("/run/secrets") / name).read_text(encoding="utf8").rstrip("\r\n")


def main():
    token = secret("memory_token")
    if sys.argv[1:] == ["--check"]:
        request = Request("http://127.0.0.1:8000/v1/ready", headers={"Authorization": "Bearer " + token})
        with urlopen(request, timeout=8):
            return
    import uvicorn
    from memory.migrate import migrate

    os.environ.update(PGPASSWORD=secret("database_password"), VELA_MEMORY_TOKEN=token)
    migrate()
    uvicorn.run("memory.api:app", host="0.0.0.0", port=8000, access_log=False, timeout_graceful_shutdown=600)


if __name__ == "__main__":
    main()
