# Pin the server independently of Home Assistant packaging revisions.
FROM ghcr.io/bradsjm/signalbox:0.4.0 AS upstream
FROM ghcr.io/home-assistant/base-debian:trixie-2026.11.1

# Accept the add-on version supplied by the Home Assistant builder.
ARG BUILD_VERSION
# Accept the architecture supplied by the Home Assistant builder.
ARG BUILD_ARCH
# Let Signalbox drain requests and stop its runners before forced termination.
ENV S6_KILL_GRACETIME=50000
COPY --from=upstream /signalbox /usr/local/bin/signalbox
COPY run.sh /run.sh
RUN command -v bashio && command -v setpriv && command -v curl \
    && test -s /etc/ssl/certs/ca-certificates.crt \
    && test -x /usr/local/bin/signalbox && test -x /run.sh
HEALTHCHECK --interval=10s --timeout=3s --start-period=10s CMD ["signalbox", "healthcheck"]
CMD ["/run.sh"]
