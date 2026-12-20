FROM ghcr.io/home-assistant/base:3.24

RUN apk add --no-cache nginx jq openssl gettext

COPY rootfs /
RUN chmod 0755 /usr/local/bin/empire-ui-proxy

CMD ["/usr/local/bin/empire-ui-proxy"]
