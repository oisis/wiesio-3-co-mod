# Build context is out/ (run tools/build.sh first):
#   docker build -f server/Dockerfile -t witcher3-coop-relay out
FROM scratch
COPY relay /relay
USER 65534:65534
EXPOSE 40100/udp
ENTRYPOINT ["/relay"]
