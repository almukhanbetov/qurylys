# Official base images that CI copies to our GHCR. NOT built: this file is the
# list read by .github/workflows/mirror-base-images.yml and the file Dependabot
# watches for new upstream digests. CI, backend/Dockerfile and
# frontend/Dockerfile use only the GHCR copies.
#
# Each FROM is preceded by one line:
#   # mirror: <GHCR package>:<tag> <provenance repository>
# <tag> names the exact version. A published tag is never given other content:
# a new digest needs a new tag. The provenance repository is the only source
# repository allowed in the image's build attestation.
#
# Kept outside .github/: Dependabot may not change files there for the docker
# ecosystem. Update and rollback: docs/deployment.md, section 11.

# PostgreSQL 16.16 (Debian trixie, libc), rebuild of 20.12.2026: production-like CI database.
# mirror: qurylys-postgres:16.16-trixie-20261220 https://github.com/docker-library/postgres.git
FROM mirror.gcr.io/library/postgres:16.16-trixie@sha256:ecbbbb0453093dc78b6b392958709fe7a7c631c1e860f0123ef4938c2c5246ea AS postgres16

# PostgreSQL 17.11 (Alpine 3.24), rebuild of 20.12.2026: local development stack, builtin locale.
# mirror: qurylys-postgres:17.11-alpine3.24-20261220 https://github.com/docker-library/postgres.git
FROM mirror.gcr.io/library/postgres:17.11-alpine3.24@sha256:e5d2edd28b1f8d40a0a6c0c9cdc545b19b56a0d5d88f94bc11a97d970d4700d0 AS postgres17

# Go 1.27.4: backend build stage.
# mirror: qurylys-golang:1.27.4-alpine3.24 https://github.com/docker-library/golang.git
FROM mirror.gcr.io/library/golang:1.27.4-alpine3.24@sha256:70bd7ddea8b6cbe5d6943cde279d6b67feb10cc924fb9100d1d8757c1575b280 AS golang

# Alpine 3.24.4: backend runtime.
# mirror: qurylys-alpine:3.24.4 https://github.com/alpinelinux/docker-alpine.git
FROM mirror.gcr.io/library/alpine:3.24.4@sha256:f59abe656b692d901e184be3445e084786602108599d2a51d229c0f5a48c71bf AS alpine

# Node.js 26.13.1 (Alpine 3.24): frontend build and runtime.
# mirror: qurylys-node:26.13.1-alpine3.24 https://github.com/nodejs/docker-node.git
FROM mirror.gcr.io/library/node:26.13.1-alpine3.24@sha256:6bd9ab43c0ec0190ca7b2d193906cb8b7edf6e7f4afa43ddeccd6452710bffb5 AS node
