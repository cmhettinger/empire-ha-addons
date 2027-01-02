#!/bin/sh
# Synthetic end-to-end test: actual HA proxy + actual Hub edge + scoped writer.
# Never runs against the real HA appliance, Hub-1 database or preview data.
set -eu
umask 077
lab=$(cd "${1:-../empire-lab}" && pwd)
hub=$(cd "${2:-../empire-hub-1}" && pwd)
APP_IMAGE=${APP_IMAGE:-empire-lab/empire-ui:projects-local}
PROXY_IMAGE=${PROXY_IMAGE:-empire-ui-proxy:projects-test}
scratch=$(mktemp -d)
network="empire-projects-test-$$"
proxy="$network-proxy"
edge="$network-edge"
app="$network-app"
db="$network-db"
cleanup() {
    docker rm -fv "$proxy" "$edge" "$app" "$db" >/dev/null 2>&1 || true
    docker network rm "$network" >/dev/null 2>&1 || true
    rm -rf "$scratch"
}
trap cleanup EXIT
owner=11111111111111111111111111111111
family=22222222222222222222222222222222
unknown=33333333333333333333333333333333
key=$(openssl rand -hex 32)
token=$(openssl rand -hex 32)
mkdir "$scratch/sql"
cp "$lab"/db/flyway/sql/V2026.12.24.01[45][0-9]__projects_*.sql "$scratch/sql/"
cp "$lab"/db/flyway/sql/V2026.12.26.0154__projects_completion_policy.sql "$scratch/sql/"
cp "$lab"/db/flyway/sql/V2027.01.01.0156__projects_pinned_tasks.sql "$scratch/sql/"
cp "$lab"/db/flyway/sql/V2027.01.02.0157__projects_personal_chores.sql "$scratch/sql/"
cp "$lab"/db/flyway/sql/V2027.01.02.0158__projects_chore_labels.sql "$scratch/sql/"
openssl req -x509 -newkey rsa:2048 -nodes -days 1 -subj /CN=empire-ui \
    -addext subjectAltName=DNS:empire-ui -addext basicConstraints=critical,CA:FALSE \
    -keyout "$scratch/tls.key" -out "$scratch/tls.crt" >/dev/null 2>&1
openssl req -x509 -newkey rsa:2048 -nodes -days 1 -subj /CN=hub-1.local \
    -addext subjectAltName=DNS:hub-1.local -addext basicConstraints=critical,CA:FALSE \
    -keyout "$scratch/lan.key" -out "$scratch/lan.crt" >/dev/null 2>&1
cert=$(openssl x509 -in "$scratch/tls.crt" -outform DER | openssl base64 -A)
printf '{"owner_user_id":"%s","weather_user_ids":["%s"],"upstream_mode":"app","upstream_ip":"172.30.32.4","app_gateway_token":"%s","app_upstream_cert_b64":"%s"}\n' "$owner" "$family" "$key" "$cert" > "$scratch/options.json"
docker network create --internal --subnet 172.30.32.0/24 --gateway 172.30.32.254 "$network" >/dev/null
docker run -d --name "$db" --network "$network" --network-alias projectsdb --ip 172.30.32.7 -e POSTGRES_DB=empirelab -e POSTGRES_USER=qa -e POSTGRES_PASSWORD=qa-only postgres:18.7-trixie >/dev/null
for n in $(seq 1 30); do docker exec "$db" pg_isready -U qa -d empirelab >/dev/null 2>&1 && break; sleep 1; done
# Apply the production SQL via Flyway against a disposable database.
# The app writer has only the intended schema grants.
docker run --rm --network "$network" -v "$scratch/sql:/flyway/sql:ro" flyway/flyway:13.12.2 \
  -url=jdbc:postgresql://projectsdb:5432/empirelab -user=qa -password=qa-only -locations=filesystem:/flyway/sql -cleanDisabled=true migrate >/dev/null
docker exec -i "$db" psql -v ON_ERROR_STOP=1 -U qa -d empirelab <<'SQL' >/dev/null
CREATE ROLE empire_ui_projects LOGIN PASSWORD 'fixture-writer-password' NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION NOBYPASSRLS;
CREATE SCHEMA unrelated;
CREATE TABLE unrelated.secret_fixture(value text);
SQL
docker exec -i "$db" psql -v ON_ERROR_STOP=1 -U qa -d empirelab < "$lab/db/seed/empire_ui_projects_writer.sql" >/dev/null
docker exec "$db" pg_dump -U qa -d empirelab -n projects --no-owner --no-privileges -Fc > "$scratch/projects.dump"
docker exec "$db" createdb -U qa empirelab_restore
docker exec -i "$db" pg_restore -U qa -d empirelab_restore --exit-on-error --no-owner --no-privileges < "$scratch/projects.dump"
test "$(docker exec "$db" psql -U qa -d empirelab_restore -Atc 'select count(*) from projects.project')" = 0
test "$(docker exec "$db" psql -U qa -d empirelab -Atc "select has_table_privilege('empire_ui_projects','unrelated.secret_fixture','SELECT')")" = f
test "$(docker exec "$db" psql -U qa -d empirelab -Atc "select has_table_privilege('empire_ui_projects','projects.activity_event','DELETE')")" = f
docker run -d --name "$app" --network "$network" --network-alias app --ip 172.30.32.5 \
  -e EMPIRE_UI_PROXY_KEY="$key" -e EMPIRE_UI_OWNER_ID="$owner" \
  -e EMPIRE_UI_WEATHER_USERS="{\"$family\":\"Example Family\"}" \
  -e EMPIRE_UI_PROJECTS_DSN=postgresql://empire_ui_projects:fixture-writer-password@projectsdb:5432/empirelab \
  -e EMPIRE_UI_PROJECTS_AGENT_TOKEN="$token" \
  -e EMPIRE_UI_LAN_ORIGIN=https://hub-1.local:8445 -e EMPIRE_UI_LAN_HA_ORIGIN=https://ha.example.invalid \
  "$APP_IMAGE" >/dev/null
docker run -d --name "$edge" --network "$network" --ip 172.30.32.4 \
    -v "$hub/services/empire-ui-edge/nginx.conf:/etc/nginx/empire-ui.conf:ro" \
    -v "$hub/services/empire-ui-edge/lan.conf:/etc/nginx/empire-ui-lan/lan.conf:ro" \
    -v "$scratch/lan.crt:/run/empire-ui/lan.crt:ro" -v "$scratch/lan.key:/run/empire-ui/lan.key:ro" \
    -v "$scratch/tls.crt:/run/empire-ui/tls.crt:ro" -v "$scratch/tls.key:/run/empire-ui/tls.key:ro" \
    --entrypoint nginx nginx:1.28-alpine@sha256:a8b39bd9cf0f83869a2162827a0caf6137ddf759d50a171451b335cecc87d236 \
    -c /etc/nginx/empire-ui.conf -g 'daemon off;' >/dev/null
docker run -d --name "$proxy" --network "$network" --ip 172.30.32.3 \
    -v "$scratch/options.json:/data/options.json:ro" --entrypoint /usr/local/bin/empire-ui-proxy \
    "$PROXY_IMAGE" >/dev/null
request() {
    ip="$1"; path="$2"; shift 2
    docker run --rm --network "$network" --ip "$ip" --entrypoint curl "$PROXY_IMAGE" \
      -sS --max-time 8 -w '\n%{http_code}' "http://172.30.32.3:8080$path" "$@"
}
for n in $(seq 1 10); do
 result=$(request 172.30.32.2 /api/session -H "X-Remote-User-ID: $owner" 2>/dev/null || true)
 printf '%s' "$result" | grep -q '200$' && break
 sleep 1
done
printf '%s' "$result" | grep -q '"projects"'
request 172.30.32.2 /api/projects -H "X-Remote-User-ID: $owner" | grep -q '200$'
request 172.30.32.2 /api/projects -H "X-Remote-User-ID: $family" | grep -q '403$'
request 172.30.32.2 /api/projects -H "X-Remote-User-ID: $unknown" | grep -q '403$'
request 172.30.32.6 /api/projects -H "X-Remote-User-ID: $owner" | grep -q '403$'
request 172.30.32.2 /api/projects -H "X-Remote-User-ID: $owner" -H 'Content-Type: application/json' -d '{"key":"QA","name":"Denied"}' | grep -q '403$'
request 172.30.32.2 /api/projects -H "X-Remote-User-ID: $owner" -H 'Content-Type: application/json' -H 'X-Empire-Projects-Write: 1' -H 'Sec-Fetch-Site: cross-site' -d '{"key":"QA","name":"Denied"}' | grep -q '403$'
request 172.30.32.2 /api/projects -H "X-Remote-User-ID: $family" -H 'Content-Type: application/json' -H 'X-Empire-Projects-Write: 1' -d '{"key":"QA","name":"Denied"}' | grep -q '403$'
request 172.30.32.2 /api/projects/agent/projects/list -H "X-Remote-User-ID: $owner" -H "Authorization: Bearer $token" | grep -q '404$'
# Reports are read-only, owner-only, and explicitly allowlisted.
request 172.30.32.2 /api/projects/reports/ideas -H "X-Remote-User-ID: $owner" | grep -q '200$'
request 172.30.32.2 /api/projects/reports/ideas -H "X-Remote-User-ID: $family" | grep -q '403$'
request 172.30.32.2 /api/projects/reports/ideas -H "X-Remote-User-ID: $unknown" | grep -q '403$'
request 172.30.32.6 /api/projects/reports/ideas -H "X-Remote-User-ID: $owner" | grep -q '403$'
request 172.30.32.2 /api/projects/reports/ideas -X POST -H "X-Remote-User-ID: $owner" | grep -q '405$'
request 172.30.32.2 /api/projects/reports/other -H "X-Remote-User-ID: $owner" | grep -q '404$'
request 172.30.32.2 '/api/projects/reports/ideas?project=all' -H "X-Remote-User-ID: $owner" | grep -q '400$'
request 172.30.32.2 /api/weather/briefing -X POST -H "X-Remote-User-ID: $owner" | grep -q '405$'
request 172.30.32.2 /api/weather/briefing -H "X-Remote-User-ID: $family" | grep -q '200$'
# Writes across both layers, then verify persisted task text and assignment.
result=$(request 172.30.32.2 /api/projects -H "X-Remote-User-ID: $owner" -H 'Content-Type: application/json' -H 'X-Empire-Projects-Write: 1' -d '{"key":"QA","name":"Fixture"}')
printf '%s' "$result" | grep -q '201$'
pid=$(printf '%s' "$result" | head -n 1 | python3 -c 'import json,sys; print(json.load(sys.stdin)["project_id"])')
request 172.30.32.2 "/api/projects/$pid/agents/alice" -X POST -H "X-Remote-User-ID: $owner" -H 'X-Empire-Projects-Write: 1' | grep -q '200$'
payload=$(python3 -c 'import json; print(json.dumps({"kind":"task","title":"Fixture task","description":"X"*3000}))')
result=$(request 172.30.32.2 "/api/projects/$pid/items" -H "X-Remote-User-ID: $owner" -H 'Content-Type: application/json' -H 'X-Empire-Projects-Write: 1' -d "$payload")
printf '%s' "$result" | grep -q '201$'
iid=$(printf '%s' "$result" | head -n 1 | python3 -c 'import json,sys; d=json.load(sys.stdin); assert len(d["description"])==3000; print(d["item_id"])')
snap=$(request 172.30.32.2 "/api/projects/$pid" -H "X-Remote-User-ID: $owner")
aid=$(printf '%s' "$snap" | head -n 1 | python3 -c 'import json,sys; print(next(a["actor_id"] for a in json.load(sys.stdin)["actors"] if a["kind"]=="agent"))')
request 172.30.32.2 "/api/projects/$pid/items/$iid" -X PATCH -H "X-Remote-User-ID: $owner" -H 'Content-Type: application/json' -H 'X-Empire-Projects-Write: 1' -d "{\"revision\":1,\"changes\":{\"assignee_id\":\"$aid\",\"status\":\"ready\"}}" | grep -q '200$'
# The real LAN TLS listener forwards the exact read route to session auth.
lan_request() {
    path="$1"; shift
    docker run --rm --network "$network" --entrypoint curl \
      -v "$scratch/lan.crt:/tmp/lan.crt:ro" "$PROXY_IMAGE" \
      -sS --max-time 8 --cacert /tmp/lan.crt --resolve hub-1.local:8445:172.30.32.4 \
      -o /dev/null -w '%{http_code}' "https://hub-1.local:8445$path" "$@"
}
test "$(lan_request /api/projects/reports/ideas)" = 401
test "$(lan_request /api/projects/reports/ideas -H "X-Empire-Proxy-Key: $key" -H "X-Empire-User-ID: $owner")" = 401
test "$(lan_request /api/projects/reports/ideas -X POST)" = 404
test "$(lan_request /api/projects/reports/other)" = 404
# Capture ideas in two projects through the real ingress proxy.
request 172.30.32.2 "/api/projects/$pid/items" -H "X-Remote-User-ID: $owner" -H 'Content-Type: application/json' -H 'X-Empire-Projects-Write: 1' -d '{"kind":"idea","title":"First idea"}' | grep -q '201$'
result=$(request 172.30.32.2 /api/projects -H "X-Remote-User-ID: $owner" -H 'Content-Type: application/json' -H 'X-Empire-Projects-Write: 1' -d '{"key":"QA2","name":"Second fixture"}')
printf '%s' "$result" | grep -q '201$'
pid2=$(printf '%s' "$result" | head -n 1 | python3 -c 'import json,sys; print(json.load(sys.stdin)["project_id"])')
request 172.30.32.2 "/api/projects/$pid2/labels" -H "X-Remote-User-ID: $owner" -H 'Content-Type: application/json' -H 'X-Empire-Projects-Write: 1' -d '{"name":"Ideas","color":"dark_blue"}' | grep -q '201$'
request 172.30.32.2 "/api/projects/$pid2/items" -H "X-Remote-User-ID: $owner" -H 'Content-Type: application/json' -H 'X-Empire-Projects-Write: 1' -d '{"kind":"idea","title":"Second idea","labels":["Ideas"]}' | grep -q '201$'
result=$(request 172.30.32.2 /api/projects/reports/ideas -H "X-Remote-User-ID: $owner")
printf '%s' "$result" | grep -q '200$'
printf '%s' "$result" | head -n 1 | python3 -c 'import json,sys; rows=json.load(sys.stdin); assert [x["item_key"] for x in rows]==["QA-2","QA2-1"]; assert rows[1]["labels"][0]["color"]=="dark_blue"'
# Pinned: owner-only read, explicit PUT writes, cross-project list, terminal
# cleanup, independent default view, and no private agent routes at either edge.
request 172.30.32.2 /api/projects/pinned -H "X-Remote-User-ID: $owner" | grep -q '200$'
request 172.30.32.2 /api/projects/pinned -H "X-Remote-User-ID: $family" | grep -q '403$'
request 172.30.32.2 /api/projects/pinned -H "X-Remote-User-ID: $owner" -X POST | grep -q '405$'
request 172.30.32.2 /api/projects/agent/pinned -H "X-Remote-User-ID: $owner" -H "Authorization: Bearer $token" | grep -q '404$'
pinpath="/api/projects/$pid/items/$iid/pin"
request 172.30.32.2 "$pinpath" -H "X-Remote-User-ID: $owner" | grep -q '405$'
request 172.30.32.2 "$pinpath" -X PUT -H "X-Remote-User-ID: $owner" -H 'Content-Type: application/json' -d '{"pinned":true}' | grep -q '403$'
request 172.30.32.2 "$pinpath" -X PUT -H "X-Remote-User-ID: $family" -H 'Content-Type: application/json' -H 'X-Empire-Projects-Write: 1' -d '{"pinned":true}' | grep -q '403$'
request 172.30.32.2 "$pinpath" -X PUT -H "X-Remote-User-ID: $owner" -H 'Content-Type: application/json' -H 'X-Empire-Projects-Write: 1' -d '{"pinned":true}' | grep -q '200$'
result=$(request 172.30.32.2 "/api/projects/$pid2/items" -H "X-Remote-User-ID: $owner" -H 'Content-Type: application/json' -H 'X-Empire-Projects-Write: 1' -d '{"kind":"task","title":"Another project task"}')
printf '%s' "$result" | grep -q '201$'
iid2=$(printf '%s' "$result" | head -n 1 | python3 -c 'import json,sys; print(json.load(sys.stdin)["item_id"])')
request 172.30.32.2 "/api/projects/$pid2/items/$iid2/pin" -X PUT -H "X-Remote-User-ID: $owner" -H 'Content-Type: application/json' -H 'X-Empire-Projects-Write: 1' -d '{"pinned":true}' | grep -q '200$'
result=$(request 172.30.32.2 /api/projects/pinned -H "X-Remote-User-ID: $owner")
printf '%s' "$result" | grep -q '200$'
printf '%s' "$result" | head -n 1 | python3 -c 'import json,sys; assert [r["item_key"] for r in json.load(sys.stdin)]==["QA-1","QA2-2"]'
request 172.30.32.2 "/api/projects/$pid2/items/$iid2" -X PATCH -H "X-Remote-User-ID: $owner" -H 'Content-Type: application/json' -H 'X-Empire-Projects-Write: 1' -d '{"revision":1,"changes":{"status":"cancelled"}}' | grep -q '200$'
result=$(request 172.30.32.2 /api/projects/pinned -H "X-Remote-User-ID: $owner")
printf '%s' "$result" | head -n 1 | python3 -c 'import json,sys; assert [r["item_key"] for r in json.load(sys.stdin)]==["QA-1"]'
request 172.30.32.2 /api/projects/preferences/pinned-default -X PUT -H "X-Remote-User-ID: $owner" -H 'Content-Type: application/json' -H 'X-Empire-Projects-Write: 1' -d '{"enabled":true}' | grep -q '200$'
result=$(request 172.30.32.2 /api/projects -H "X-Remote-User-ID: $owner")
printf '%s' "$result" | head -n 1 | python3 -c 'import json,sys; assert all(r["pinned_default"] for r in json.load(sys.stdin))'
test "$(lan_request /api/projects/pinned)" = 401
test "$(lan_request /api/projects/pinned -X POST)" = 404
test "$(lan_request "$pinpath" -X PUT -H 'Content-Type: application/json' -d '{"pinned":false}')" = 403
test "$(lan_request "$pinpath" -X PUT -H 'Content-Type: application/json' -H 'Origin: https://hub-1.local:8445' -H 'X-Empire-Projects-Write: 1' -d '{"pinned":false}')" = 401
test "$(lan_request /api/projects/preferences/pinned-default -X PUT -H 'Content-Type: application/json' -H 'Origin: https://hub-1.local:8445' -H 'X-Empire-Projects-Write: 1' -d '{"enabled":false}')" = 401
test "$(lan_request /api/projects/agent/pinned)" = 404
# Personal Chores: only owner human routes, exact verbs, isolated persistence.
ca=10000000-0000-4000-8000-000000000001
cb=10000000-0000-4000-8000-000000000002
request 172.30.32.2 /api/projects/chores -H "X-Remote-User-ID: $owner" | grep -q '200$'
request 172.30.32.2 /api/projects/chores -H "X-Remote-User-ID: $family" | grep -q '403$'
request 172.30.32.2 /api/projects/chores -H "X-Remote-User-ID: $owner" -X DELETE | grep -q '405$'
request 172.30.32.2 /api/projects/chores/other -H "X-Remote-User-ID: $owner" | grep -q '404$'
request 172.30.32.2 /api/projects/agent/chores -H "X-Remote-User-ID: $owner" -H "Authorization: Bearer $token" | grep -q '404$'
request 172.30.32.2 /api/projects/chores -H "X-Remote-User-ID: $owner" -H 'Content-Type: application/json' -d "{\"chore_id\":\"$ca\",\"text\":\"Laundry\"}" | grep -q '403$'
chore_write() {
    path="$1"; method="$2"; shift 2
    request 172.30.32.2 "$path" -X "$method" -H "X-Remote-User-ID: $owner" -H 'Content-Type: application/json' -H 'X-Empire-Projects-Write: 1' "$@"
}
chore_write /api/projects/chores POST -d "{\"chore_id\":\"$ca\",\"text\":\"Laundry\"}" | grep -q '201$'
chore_write /api/projects/chores POST -d "{\"chore_id\":\"$cb\",\"text\":\"Groceries\"}" | grep -q '201$'
chore_write /api/projects/chores/order PUT -d "{\"ids\":[\"$cb\",\"$ca\"],\"expected\":[\"$ca\",\"$cb\"]}" | grep -q '200$'
chore_write "/api/projects/chores/$ca" PATCH -d '{"text":"Fold laundry","expected_text":"Laundry"}' | grep -q '200$'
result=$(request 172.30.32.2 /api/projects/chores -H "X-Remote-User-ID: $owner")
printf '%s' "$result" | head -n 1 | python3 -c 'import json,sys; assert [r["text"] for r in json.load(sys.stdin)]==["Groceries","Fold laundry"]'
cl=11111111-2222-4333-8444-555555555555
request 172.30.32.2 /api/projects/chores/labels -H "X-Remote-User-ID: $owner" | grep -q '200$'
request 172.30.32.2 /api/projects/chores/labels -H "X-Remote-User-ID: $family" | grep -q '403$'
chore_write /api/projects/chores/labels POST -d "{\"label_id\":\"$cl\",\"name\":\"Errands\",\"color\":\"blue\"}" | grep -q '201$'
chore_write "/api/projects/chores/$ca" PATCH -d "{\"text\":\"Fold laundry\",\"expected_text\":\"Fold laundry\",\"label_id\":\"$cl\",\"expected_label_id\":null}" | grep -q "$cl"
chore_write "/api/projects/chores/labels/$cl" PATCH -d '{"name":"Housework","color":"purple","revision":1}' | grep -q '200$'
chore_write "/api/projects/chores/labels/$cl" DELETE | grep -q '200$'
request 172.30.32.2 /api/projects/chores -H "X-Remote-User-ID: $owner" | grep -q 'Fold laundry'
test "$(lan_request /api/projects/chores/labels)" = 401
chore_write "/api/projects/chores/$cb" DELETE | grep -q '200$'
chore_write "/api/projects/chores/$ca" DELETE | grep -q '200$'
test "$(docker exec "$db" psql -U qa -d empirelab -Atc 'select count(*) from projects.chore')" = 0
test "$(lan_request /api/projects/chores)" = 401
test "$(lan_request /api/projects/chores -X DELETE)" = 404
test "$(lan_request "/api/projects/chores/$ca" -X DELETE -H 'Origin: https://hub-1.local:8445' -H 'X-Empire-Projects-Write: 1')" = 401
test "$(lan_request /api/projects/agent/chores)" = 404

# The agent token is only usable from the private application network.
docker run --rm --network "$network" --entrypoint curl "$PROXY_IMAGE" -sS -H "Authorization: Bearer $token" "http://app:8000/api/projects/agent/queue/$pid" | python3 -c 'import json,sys; assert len(json.load(sys.stdin))==1'
echo "PASS: real proxy and edge, owner writes, family/unknown/direct and CSRF denials, private agent queue, Flyway, scoped role, backup restore, cross-project Pinned, personal Chores"
