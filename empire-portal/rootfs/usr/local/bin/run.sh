#!/usr/bin/with-contenv bashio
set -euo pipefail

export PORTAL_UPSTREAM="http://hub-1.local:8088"
export PORTAL_BASE_PATH="/empire/"

bashio::log.info "Starting Empire Portal reverse proxy"
bashio::log.info "Proxying Home Assistant Ingress traffic to ${PORTAL_UPSTREAM}${PORTAL_BASE_PATH}"

envsubst '${PORTAL_UPSTREAM} ${PORTAL_BASE_PATH}' \
  < /etc/nginx/http.d/empire.conf.template \
  > /etc/nginx/http.d/empire.conf

exec nginx -g "daemon off;"
