"""Launch the two-seat practice party with a private local PostgreSQL database."""
import argparse
import contextlib
import json
import os
from pathlib import Path
import secrets
import socket
import subprocess
import time

ROOT = Path(__file__).resolve().parents[2]
NAME = "mini-legend-nightfall-local-v1"
LABEL = "mini-legend.nightfall"


def docker(*args):
    return subprocess.check_output(["docker", *args], text=True).strip()


@contextlib.contextmanager
def postgres(test, classes=False):
    name = NAME + ("-classes" if classes else "")
    if test:
        name += "-" + secrets.token_hex(5)
    if not docker("ps", "-a", "--filter", f"name=^/{name}$", "-q"):
        password = secrets.token_hex(24)
        flags = ["--rm"] if test else []
        docker("create", *flags, "--name", name, "--label", LABEL + "=1",
               "--publish", "127.0.0.1::5432", "--env", "POSTGRES_PASSWORD=" + password,
               "--env", "POSTGRES_DB=nightfall", os.environ.get("POSTGRES_IMAGE", "postgres:16.16"))
    info = json.loads(docker("inspect", name))[0]
    if (info["Config"]["Labels"] or {}).get(LABEL) != "1" or info["State"]["Running"]:
        raise RuntimeError("The practice database name is already in use")
    password = next(v.split("=", 1)[1] for v in info["Config"]["Env"] if v.startswith("POSTGRES_PASSWORD="))
    ident = info["Id"]
    docker("start", ident)
    try:
        yield ident, password
    finally:
        docker("stop", ident)


def ready_url(ident, password):
    port = int(docker("port", ident, "5432").splitlines()[0].rsplit(":", 1)[1])
    ip = docker("inspect", "--format", "{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}", ident)
    deadline = time.monotonic() + 45
    while time.monotonic() < deadline:
        if subprocess.run(["docker", "exec", ident, "pg_isready", "-h", "127.0.0.1",
                           "-U", "postgres", "-d", "nightfall", "-q"]).returncode == 0:
            for host, dbport in [("127.0.0.1", port), (ip, 5432)]:
                try:
                    with socket.create_connection((host, dbport), timeout=.5):
                        pass
                except OSError:
                    continue
                return f"postgres://postgres:{password}@{host}:{dbport}/nightfall?sslmode=disable"
        time.sleep(.3)
    raise RuntimeError("Local PostgreSQL did not become ready")


def query(ident, sql):
    return docker("exec", ident, "psql", "-XAt", "-U", "postgres", "-d", "nightfall",
                  "-v", "ON_ERROR_STOP=1", "-c", sql)


def main():
    cli = argparse.ArgumentParser()
    cli.add_argument("directory", type=Path)
    cli.add_argument("--godot", default="godot")
    cli.add_argument("--go", default="go")
    cli.add_argument("--manual", action="store_true")
    cli.add_argument("--classes", action="store_true")
    cli.add_argument("--check", action="store_true")
    cli.add_argument("--frames", type=Path)
    args = cli.parse_args()
    out = args.directory.resolve()
    with postgres(args.check, args.classes) as (ident, password):
        url = ready_url(ident, password)
        mode = "--career-duo" if args.manual else "--career"
        cmd = [str(out / "nightfall"), mode, args.godot, "--path", str(out / "project")]
        if args.classes:
            cmd.insert(1, "--classes")
        if not args.check:
            subprocess.run([*cmd, "--", "nightfall", "--quality=low"], check=True,
                           env={**os.environ, "NIGHTFALL_PG": url})
            return
        subprocess.run([args.go, "test", "-race", "-count=1", "./cmd/nightfall"],
                       cwd=ROOT / "apps/server", check=True, env={**os.environ, "NIGHTFALL_TEST_PG": url})
        flags = ["--headless", "--max-fps", "60"]
        options = ["--", "nightfall", "--quality=low", "--check-trial"]
        if args.frames:
            args.frames.mkdir(parents=True, exist_ok=True)
            flags = ["--resolution", "960x540", "--audio-driver", "Dummy"]
            options.append("--trial-frames=" + str(args.frames.resolve()))
        if args.classes:
            for phase in ("guard", "frost", "resume", "forge", "wallet", "kit", "worn"):
                if phase != "guard":
                    docker("restart", ident)
                    url = ready_url(ident, password)
                subprocess.run([str(ROOT / "tools/development/godot-check.sh"), *cmd, *flags,
                                *options, "--class-test=" + phase], check=True,
                               env={**os.environ, "NIGHTFALL_PG": url})
                party = json.loads(query(ident, "SELECT state FROM nightfall_party WHERE id=1"))
                expected = ["warrior" if phase == "guard" else "mage", "taoist"]
                if [p["Class"] for p in party["Players"]] != expected:
                    raise RuntimeError("class selection was not saved")
                if phase == "frost":
                    reward = party["Ground"]
                    seat = party["Owner"]
                    if not reward or reward["Kind"] != "crown" or not party.get("Spot") or seat not in (1, 2):
                        raise RuntimeError("boss drop or location missing")
                    if sum(reward.get(key, 0) > 0 for key in ("Edge", "Guard", "Spirit")) < 2:
                        raise RuntimeError("crown missing epic or legendary affixes")
                if phase == "resume":
                    bag = party["Players"][seat - 1]["Bag"]
                    claims = query(ident, "SELECT drop_id,seat,attack FROM nightfall_claim").splitlines()
                    if (party["Ground"] or bag["Items"][1:] != [reward] or len(claims) != 2
                            or f"{reward['ID']}|{seat}|40" not in claims):
                        raise RuntimeError("crown identity or claim ledger changed")
                if phase == "forge":
                    upgraded = party["Players"]
                    inventory = upgraded[0]["Bag"]
                    if (len(inventory["Items"]) != 2 or inventory.get("Gold", 0) != 0
                            or inventory.get("Orders") != 3 or inventory["Items"][1].get("Rank") != 2
                            or upgraded[1]["Bag"].get("Gold") != 60
                            or query(ident, "SELECT count(*) FROM nightfall_claim") != "3"):
                        raise RuntimeError("forge or claim ledger mismatch")
                if phase == "wallet" and party["Players"] != upgraded:
                    raise RuntimeError("forge state changed across database restart")
                if phase == "kit":
                    equipped = party["Players"]
                    for index, player in enumerate(equipped):
                        bag = player["Bag"]
                        parts = bag["Relics"]
                        if (set(parts) != {"helm", "armor", "amulet", "ring"}
                                or not all(item["Worn"] for item in parts.values())
                                or parts["helm"]["Rank"] != index or bag.get("Gold", 0) != 30 * index
                                or bag["Items"] != upgraded[index]["Bag"]["Items"]):
                            raise RuntimeError("loadout or weapon state changed unexpectedly")
                if phase == "worn" and party["Players"] != equipped:
                    raise RuntimeError("relic state changed across restart")
            print("PASS classes, rolled boss drop, forge, relic set and six database restarts")
            return
        reward = None
        for phase in ("drop", "claim", "restore"):
            if phase != "drop":
                docker("restart", ident)
                url = ready_url(ident, password)
            subprocess.run([str(ROOT / "tools/development/godot-check.sh"), *cmd, *flags,
                            *options, "--career-test=" + phase], check=True,
                           env={**os.environ, "NIGHTFALL_PG": url})

            state = json.loads(query(ident, "SELECT state FROM nightfall_party WHERE id=1"))
            if phase == "drop":
                reward = state["Ground"]
                if not reward or state["Owner"] != 1:
                    raise RuntimeError("missing ground reward")
                continue
            bag = state["Players"][0]["Bag"]
            if (bag["Items"][1:] != [reward] or query(ident, "SELECT drop_id FROM nightfall_claim") != reward["ID"]
                    or bag["Equipped"] != ("starter" if phase == "claim" else reward["ID"])):
                raise RuntimeError("reward identity, quantity or loadout changed across restart")
        print("PASS two PostgreSQL restarts, one unchanged drop, one claim, both loadouts")


if __name__ == "__main__":
    main()
