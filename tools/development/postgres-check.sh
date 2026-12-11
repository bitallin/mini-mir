#!/usr/bin/env bash
set -euo pipefail

image=${POSTGRES_IMAGE:-postgres:16.16}
probe_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
container=$(docker run --detach --rm --network none \
    --env POSTGRES_PASSWORD=phase0_probe_only "$image")
trap 'docker stop --time 2 "$container" >/dev/null' EXIT

ready=0
for ((attempt=0; attempt<30; attempt++)); do
    if docker exec "$container" pg_isready -h 127.0.0.1 -U postgres -q; then
        ready=1
        break
    fi
    sleep 1
done
if [[ $ready -ne 1 ]]; then
    docker logs "$container" >&2
    exit 1
fi

docker exec "$container" psql -XAt -U postgres -c 'SHOW server_version;'
docker exec -i "$container" psql -X -v ON_ERROR_STOP=1 -U postgres \
    < "$probe_dir/postgres-smoke.sql"
docker exec "$container" createdb -U postgres phase0_restore
docker exec "$container" pg_dump -U postgres -Fc postgres |
    docker exec -i "$container" pg_restore --exit-on-error -U postgres -d phase0_restore

for database in postgres phase0_restore; do
    result=$(docker exec "$container" psql -XAt -v ON_ERROR_STOP=1 -U postgres -d "$database" \
        -c 'SELECT balance, (SELECT count(*) FROM probe_operation) FROM probe_balance;')
    if [[ $result != '7|1' ]]; then
        printf 'FAIL %s balance|operations = %s\n' "$database" "$result" >&2
        exit 1
    fi
done

printf 'PASS SQL retry, rollback and pg_dump/pg_restore (balance 7, one operation)\n'
