# Official base images that CI copies to our GHCR. NOT built: this file is the
# list of base images and the only place their versions and digests are
# written down. Dependabot watches it for new upstream versions and digests;
# base-image-sync.yml (or, by hand, mirror-base-images.yml) copies them to GHCR.
# CI takes the GHCR references from here after registry-preflight has checked
# them; backend/Dockerfile and frontend/Dockerfile pin the same references
# (check-image-sources.sh compares).
#
# Each FROM is preceded by one line:
#   # mirror: <GHCR package>:<GHCR tag> <provenance repository>
# The GHCR tag is the upstream tag, or the upstream tag with a rebuild date
# (<tag>-YYYYMMDD) when the same version got a new digest: a published tag is
# never given other content. Which versions may be updated without the owner:
# ci/base-images/policy. The provenance repository must appear in the image's
# build attestation.
#
# Kept outside .github/: Dependabot may not change files there for the docker
# ecosystem. Update and rollback: docs/deployment.md, section 11.

# PostgreSQL 16 (Debian trixie, libc): production-like CI database.
# mirror: qurylys-postgres:16.16-trixie https://github.com/docker-library/postgres.git
FROM mirror.gcr.io/library/postgres:16.16-trixie@sha256:3950ad7c3148ca2175ef1b6c36c9efbf78957ae8fbe8b3a5d7c35af50500382f AS postgres16

# PostgreSQL 17 (Alpine): local development stack, builtin locale.
# mirror: qurylys-postgres:17.11-alpine3.24 https://github.com/docker-library/postgres.git
FROM mirror.gcr.io/library/postgres:17.11-alpine3.24@sha256:18cfe3ef5e6815560c98237d6216d1e5119702fb0f3894c8785dd58b8bbe5d73 AS postgres17

# Go: backend build stage; CI installs the same version (backend/.go-version).
# mirror: qurylys-golang:1.27.4-alpine3.24 https://github.com/docker-library/golang.git
FROM mirror.gcr.io/library/golang:1.27.4-alpine3.24@sha256:70bd7ddea8b6cbe5d6943cde279d6b67feb10cc924fb9100d1d8757c1575b280 AS golang

# Alpine: backend runtime.
# mirror: qurylys-alpine:3.24.4 https://github.com/alpinelinux/docker-alpine.git
FROM mirror.gcr.io/library/alpine:3.25.1@sha256:deacde40308b959536d03736c06b3d40e090189155a25fe244ec5c606cf9dc2e AS alpine

# Node.js: frontend build and runtime; CI installs the same version (frontend/.nvmrc).
# mirror: qurylys-node:26.13.1-alpine3.24 https://github.com/nodejs/docker-node.git
FROM mirror.gcr.io/library/node:26.13.1-alpine3.24@sha256:6bd9ab43c0ec0190ca7b2d193906cb8b7edf6e7f4afa43ddeccd6452710bffb5 AS node

# BuildKit: the image builder of images-build and publish.
# mirror: qurylys-buildkit:v0.35.2 https://github.com/moby/buildkit.git
FROM mirror.gcr.io/moby/buildkit:v0.35.2@sha256:806a47f64ca083ba5729962932a9a5221cce2caf09948e20e671161835091f0c AS buildkit
