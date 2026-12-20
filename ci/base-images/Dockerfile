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

# PostgreSQL 16.16 (Debian trixie, libc): production-like CI database.
# mirror: qurylys-postgres:16.16-trixie https://github.com/docker-library/postgres.git
FROM mirror.gcr.io/library/postgres:16.16-trixie@sha256:3950ad7c3148ca2175ef1b6c36c9efbf78957ae8fbe8b3a5d7c35af50500382f AS postgres16

# PostgreSQL 17.11 (Alpine 3.24): local development stack, builtin locale.
# mirror: qurylys-postgres:17.11-alpine3.24 https://github.com/docker-library/postgres.git
FROM mirror.gcr.io/library/postgres:17.11-alpine3.24@sha256:18cfe3ef5e6815560c98237d6216d1e5119702fb0f3894c8785dd58b8bbe5d73 AS postgres17

# Go 1.27.5: backend build stage.
# mirror: qurylys-golang:1.27.5-alpine3.24 https://github.com/docker-library/golang.git
FROM mirror.gcr.io/library/golang:1.27.5-alpine3.24@sha256:73ccbb50bd7aee45389a12248d61e76f144a841429551fd6208201b535b09868 AS golang

# Alpine 3.24.4: backend runtime.
# mirror: qurylys-alpine:3.24.4 https://github.com/alpinelinux/docker-alpine.git
FROM mirror.gcr.io/library/alpine:3.24.4@sha256:f59abe656b692d901e184be3445e084786602108599d2a51d229c0f5a48c71bf AS alpine

# Node.js 26.13.1 (Alpine 3.24): frontend build and runtime.
# mirror: qurylys-node:26.13.1-alpine3.24 https://github.com/nodejs/docker-node.git
FROM mirror.gcr.io/library/node:26.13.1-alpine3.24@sha256:6bd9ab43c0ec0190ca7b2d193906cb8b7edf6e7f4afa43ddeccd6452710bffb5 AS node
