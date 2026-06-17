FROM ghcr.io/home-assistant/base:latest

ARG BUILD_ARCH
ARG BUILD_VERSION

LABEL \
  io.hass.name="Empire Portal" \
  io.hass.description="Reverse proxy for the Empire Portal running on hub-1." \
  io.hass.type="addon" \
  io.hass.version="${BUILD_VERSION}" \
  io.hass.arch="${BUILD_ARCH}"

RUN apk add --no-cache nginx gettext

COPY rootfs /

RUN chmod a+x /usr/local/bin/run.sh

CMD ["/usr/local/bin/run.sh"]
