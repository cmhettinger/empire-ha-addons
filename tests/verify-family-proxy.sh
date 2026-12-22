#!/bin/sh
# Synthetic TLS and identity fixtures; requires the locally built proxy and Lab UI image.
set -eu
umask 077
scratch=$(mktemp -d)
network="empire-ui-family-test-$$"
proxy="$network-proxy"
edge="$network-edge"
app="$network-app"
cleanup() {
    docker rm -f "$proxy" "$edge" "$app" >/dev/null 2>&1 || true
    docker network rm "$network" >/dev/null 2>&1 || true
    rm -rf "$scratch"
}
trap cleanup EXIT
owner=11111111111111111111111111111111
family=22222222222222222222222222222222
unknown=33333333333333333333333333333333
key=$(openssl rand -hex 32)
openssl req -x509 -newkey rsa:2048 -nodes -days 1 -subj /CN=empire-ui \
    -addext subjectAltName=DNS:empire-ui -addext basicConstraints=critical,CA:FALSE \
    -keyout "$scratch/tls.key" -out "$scratch/tls.crt" >/dev/null 2>&1
cert=$(openssl x509 -in "$scratch/tls.crt" -outform DER | openssl base64 -A)
printf '{"owner_user_id":"%s","weather_user_ids":["%s"],"upstream_mode":"app","upstream_ip":"172.30.32.4","app_gateway_token":"%s","app_upstream_cert_b64":"%s"}\n' "$owner" "$family" "$key" "$cert" > "$scratch/options.json"
cat > "$scratch/edge.conf" <<'EOF'
events {}
http {
    access_log off;
    server {
        listen 8444 ssl;
        ssl_certificate /fixture/tls.crt;
        ssl_certificate_key /fixture/tls.key;
        location / { proxy_pass http://172.30.32.5:8000; }
    }
}
EOF
docker network create --internal --subnet 172.30.32.0/24 --gateway 172.30.32.254 "$network" >/dev/null
docker run -d --name "$app" --network "$network" --ip 172.30.32.5 \
    -e EMPIRE_UI_PROXY_KEY="$key" -e EMPIRE_UI_OWNER_ID="$owner" \
    -e EMPIRE_UI_WEATHER_USERS="{\"$family\":\"Example Family\"}" empire-lab/empire-ui:local >/dev/null
docker run -d --name "$edge" --network "$network" --ip 172.30.32.4 \
    -v "$scratch:/fixture:ro" --entrypoint nginx empire-ui-proxy:family-test \
    -c /fixture/edge.conf -g 'daemon off;' >/dev/null
docker run -d --name "$proxy" --network "$network" --ip 172.30.32.3 \
    -v "$scratch/options.json:/data/options.json:ro" --entrypoint /usr/local/bin/empire-ui-proxy \
    empire-ui-proxy:family-test >/dev/null
request() {
    ip="$1"; path="$2"; shift 2
    docker run --rm --network "$network" --ip "$ip" --entrypoint curl empire-ui-proxy:family-test \
        -sS --max-time 5 -w '\n%{http_code}' "http://172.30.32.3:8080$path" "$@"
}
# Wait for the real scripts and TLS app to start without publishing any port.
for attempt in 1 2 3 4 5; do
    result=$(request 172.30.32.2 /api/session -H "X-Remote-User-ID: $owner" 2>/dev/null || true)
    printf '%s' "$result" | grep -q '200$' && break
    sleep 1
done
printf '%s' "$result" | grep -q '"display_name":"Chris"'
printf '%s' "$result" | grep -q '200$'
result=$(request 172.30.32.2 /api/session -H "X-Remote-User-ID: $family" -H "X-Empire-User-ID: $owner")
printf '%s' "$result" | grep -q '"display_name":"Example Family"'
printf '%s' "$result" | grep -q '"allowed_apps":\["weather"\]'
printf '%s' "$result" | grep -q '200$'
for path in /api/weather/briefing /api/weather/radar; do
    request 172.30.32.2 "$path" -H "X-Remote-User-ID: $family" | grep -q '200$'
done
request 172.30.32.2 /api/check -H "X-Remote-User-ID: $family" | grep -q '403$'
request 172.30.32.2 /api/check -H "X-Remote-User-ID: $owner" | grep -q '200$'
request 172.30.32.2 /api/session -H "X-Remote-User-ID: $unknown" | grep -q '403$'
request 172.30.32.2 /api/session -H "X-Empire-User-ID: $owner" | grep -q '403$'
request 172.30.32.6 /api/session -H "X-Remote-User-ID: $family" | grep -q '403$'
request 172.30.32.2 /api/session -H "X-Remote-User-ID: $owner" -H "X-Remote-User-ID: $family" | grep -q '403$'
request 172.30.32.2 /api/weather/briefing -X POST -H "X-Remote-User-ID: $family" | grep -q '405$'
echo "Proxy identity, TLS, Weather-only permissions, and denial tests passed."
