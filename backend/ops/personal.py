"""Start or stop one owner's local memory service. Only Docker Compose and Python are required."""
import argparse
from contextlib import contextmanager
import json
import os
from pathlib import Path
import re
from secrets import token_urlsafe
import subprocess
import sys
from tempfile import NamedTemporaryFile
from urllib.request import ProxyHandler, Request, build_opener


BACKEND = Path(__file__).resolve().parents[1]
if not __package__:
    sys.path.insert(0, str(BACKEND))
from ops.archive import check_database_name, check_memory_schema
from ops.models import verify_models


def default_state():
    if os.name == "nt":
        return Path(os.environ["LOCALAPPDATA"]) / "Vela"
    return Path(os.environ.get("XDG_STATE_HOME") or Path.home() / ".local/state") / "vela"


@contextmanager
def exclusive_operation(directory):
    directory.mkdir(mode=0o700, parents=True, exist_ok=True)
    with (directory / "service.lock").open("a+b") as lock:
        try:
            if os.name == "nt":
                import msvcrt
                lock.seek(0)
                msvcrt.locking(lock.fileno(), msvcrt.LK_NBLCK, 1)
            else:
                import fcntl
                fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except OSError:
            raise SystemExit("Another start or stop is in progress for this profile.") from None
        yield


def write_private(path, data):
    # NamedTemporaryFile creates a private file before it receives any credentials.
    output = NamedTemporaryFile(mode="w", encoding="utf8", dir=path.parent, delete=False)
    temporary = Path(output.name)
    try:
        with output:
            json.dump(data, output)
            output.flush()
            os.fsync(output.fileno())
        temporary.replace(path)
    finally:
        temporary.unlink(missing_ok=True)


def configuration(directory, project, port):
    path = directory / "service.json"
    new_volume = False
    if path.exists():
        config = json.loads(path.read_text(encoding="utf8"))
        if port is not None and config["port"] != port:
            raise SystemExit("This profile already has an API port. Check its client.json.")
    else:
        password, token = os.environ.get("POSTGRES_PASSWORD"), os.environ.get("VELA_MEMORY_TOKEN")
        volumes = subprocess.check_output(["docker", "volume", "ls", "--format", "{{.Name}}"], text=True).splitlines()
        new_volume = project + "-data" not in volumes
        if not new_volume and not (password and token):
            raise SystemExit("A data volume already exists. Supply its original POSTGRES_PASSWORD and VELA_MEMORY_TOKEN.")
        config = {"port": port or 56441, "password": password or token_urlsafe(32), "token": token or token_urlsafe(32)}
    if (not isinstance(config.get("port"), int) or not 1 <= config["port"] <= 65535 or
            not isinstance(config.get("password"), str) or not config["password"] or
            any(c in config["password"] for c in "\r\n\0") or
            not isinstance(config.get("token"), str) or not re.fullmatch(r"[!-~]+", config["token"])):
        raise SystemExit("Invalid API port, database password or bearer token in the personal configuration.")
    # Record new credentials before Docker can initialize a database with them.
    if new_volume:
        write_private(path, config)
    return config


def write_client(directory, config):
    client = {"VELA_MEMORY_URL": f"http://127.0.0.1:{config['port']}", "VELA_MEMORY_TOKEN": config["token"]}
    write_private(directory / "client.json", client)


def rotate_token(directory, cmd, project, port):
    profile = directory / "service.json"
    if not profile.is_file():
        raise SystemExit("Restore the existing owner profile before rotating its API token.")
    config = configuration(directory, project, port)
    running = subprocess.check_output([*cmd, "ps", "--services", "--status", "running"], text=True).splitlines()
    # A stopped API container still has the old Compose secret. Remove it
    # before publishing the replacement, including when rotating offline.
    subprocess.run([*cmd, "stop", "api"], check=True)
    subprocess.run([*cmd, "rm", "--force", "api"], check=True)
    config["token"] = token_urlsafe(32)
    write_private(profile, config)
    write_client(directory, config)
    print(f"API token replaced. Use the new client settings in {directory / 'client.json'}.", flush=True)
    return "api" in running


def validate_database(name):
    if not isinstance(name, str):
        raise ValueError("Invalid database name in profile")
    check_database_name(name)
    if name in {"template0", "template1"} or name.startswith("vela_restore_stage_"):
        raise ValueError("Select a published Vela database")


def preflight_database(cmd, env, container, database, missing_selection):
    # A restored database must already contain Vela data. Do not let the
    # API's normal first-install migrations silently initialize an empty one.
    subprocess.run([*cmd, "up", "--detach", "--no-recreate", "--wait", "--wait-timeout", "90", "db"],
                   env=env, check=True)
    if missing_selection:
        other = subprocess.check_output([*cmd, "exec", "-T", "db", "psql", "-XAtw", "-U", "postgres",
            "-d", "postgres", "-c", "SELECT EXISTS (SELECT FROM pg_database WHERE NOT datistemplate "
            "AND datname <> 'postgres' AND datallowconn)"], env=env, text=True).strip()
        if other == "t":
            raise RuntimeError("Recovered credentials with multiple databases: specify --database explicitly.")
    try:
        check_memory_schema(container, database)
    except subprocess.CalledProcessError as error:
        raise RuntimeError(f"Vela database check failed for {database}.") from error


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=("start", "stop", "status", "rotate-token"))
    parser.add_argument("--project", default="vela-personal")
    parser.add_argument("--state-root", type=Path, default=default_state())
    parser.add_argument("--models", type=Path, default=os.environ.get("VELA_MODELS") or None,
                        help="Release model directory (default: models under the state root)")
    parser.add_argument("--port", type=int, help="API port on first start (default 56441)")
    parser.add_argument("--database", help="Start on an existing Vela database and remember the selection")
    args = parser.parse_args()
    if not re.fullmatch("[a-z0-9][a-z0-9_-]{0,47}", args.project):
        parser.error("Invalid local Compose project name.")
    if args.port is not None and not 1 <= args.port <= 65535:
        parser.error("Port must be in the range 1–65535.")
    if args.database is not None:
        if args.action != "start":
            parser.error("--database applies to start")
        try:
            validate_database(args.database)
        except ValueError as error:
            parser.error(str(error))

    directory = args.state_root / args.project
    cmd = ["docker", "compose", "-p", args.project, "-f", str(BACKEND / "compose.yaml")]
    if args.action == "status":
        subprocess.run([*cmd, "ps", "--all"], check=True)
        return
    with exclusive_operation(directory):
        if args.action == "stop":
            subprocess.run([*cmd, "stop"], check=True)
            return
        if args.action == "rotate-token" and not rotate_token(directory, cmd, args.project, args.port):
            return
        models = args.models or args.state_root / "models"
        legacy = BACKEND.parent / ".bench-env"
        if args.models is None and not models.exists() and (legacy / "qwen.gguf").is_file():
            models = legacy
        models = models.resolve()
        try:
            verify_models(models)
        except (OSError, ValueError) as error:
            raise SystemExit(f"{error}. Prepare the release files with: python backend/ops/models.py \"{models}\"") from None
        users = subprocess.check_output(["docker", "ps", "--filter", f"volume={args.project}-data",
                                        "--format", '{{.Label "com.docker.compose.project"}}:{{.Label "com.docker.compose.service"}}'],
                                       text=True).splitlines()
        if any(owner != f"{args.project}:db" for owner in users):
            raise SystemExit("Another container is using this data volume. Stop the previous service before switching.")
        config = configuration(directory, args.project, args.port)
        profile = directory / "service.json"
        recovering = not profile.exists()
        previous = config.get("database", "postgres")
        database = args.database or previous
        validate_database(database)
        switching = database != previous or (recovering and args.database is not None)
        env = dict(os.environ, POSTGRES_PASSWORD=config["password"], VELA_MEMORY_TOKEN=config["token"],
                   VELA_PORT=str(config["port"]), VELA_MODELS=str(models), VELA_ACTIVE_DATABASE=database)
        before = subprocess.check_output([*cmd, "ps", "--services", "--status", "running"], env=env, text=True)
        running = set(before.splitlines())
        selected = False
        try:
            if switching or recovering or database != "postgres":
                preflight_database(cmd, env, args.project + "-db", database, recovering and args.database is None)
            if switching:
                if "api" in running:
                    subprocess.run([*cmd, "stop", "api"], env=env, check=True)
                config["database"] = database
                if not recovering:
                    write_private(profile, config)
                selected = True
            subprocess.run([*cmd, "up", "--detach", "--build", "--wait", "--wait-timeout", "210"], env=env, check=True)
            request = Request(f"http://127.0.0.1:{config['port']}/v1/ready",
                              headers={"Authorization": "Bearer " + config["token"]})
            with build_opener(ProxyHandler({})).open(request, timeout=12) as result:
                if json.load(result) != {"database": True, "extraction": True, "embedding": True}:
                    raise RuntimeError("Host readiness check failed.")
        except (OSError, ValueError, RuntimeError, subprocess.CalledProcessError, KeyboardInterrupt):
            # Preserve any services that were running before this start request.
            started = {"api", "db", "model"} - running
            if selected:
                # Leave a failed cutover offline. A target that briefly served
                # writes must never silently fall back to an older snapshot.
                started.add("api")
            if started:
                subprocess.run([*cmd, "stop", *sorted(started)], env=env, check=False)
            raise
        if recovering:
            write_private(profile, config)
        write_client(directory, config)
        print(f"Memory API ready on 127.0.0.1:{config['port']} using database {database}. Flutter settings: {directory / 'client.json'}")


if __name__ == "__main__":
    main()
