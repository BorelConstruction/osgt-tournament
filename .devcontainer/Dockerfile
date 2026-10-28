# Linux development environment for this repository: GHC 9.10.3 and
# cabal-install 3.16.1.0 on Debian 12. A shared devcontainer that also runs
# this repository should start from the same base image and cabal version.
FROM haskell:9.10.3-bookworm

# The base image ships cabal-install 3.14.1.1, whose `cabal path` does not
# print compiler-store-path. Submission validation reads that field, so
# replace cabal with the release used for development. The checksums come
# from the release's SHA256SUMS file on downloads.haskell.org.
RUN set -eux; \
    version=3.16.1.0; \
    case "$(dpkg --print-architecture)" in \
      amd64) platform=x86_64-linux-deb12; \
             sha256=209987f6abdd1119f6b2674a0d1012857a783464774708cb4f3fd9e156ea7bea ;; \
      arm64) platform=aarch64-linux-deb12; \
             sha256=41d8fc43de1c652c00d85799d0273f8b6600bc71603126bc651ca4e3917a1b84 ;; \
      *) echo "no cabal-install build for this architecture" >&2; exit 1 ;; \
    esac; \
    curl -fsSL -o /tmp/cabal.tar.xz \
      "https://downloads.haskell.org/~cabal/cabal-install-${version}/cabal-install-${version}-${platform}.tar.xz"; \
    echo "${sha256}  /tmp/cabal.tar.xz" | sha256sum --check --strict; \
    tar -xJf /tmp/cabal.tar.xz -C /usr/local/bin cabal; \
    rm /tmp/cabal.tar.xz; \
    cabal --version

# Work as an ordinary user so that files created in the mounted repository
# belong to the developer rather than root. The devcontainer tooling changes
# this UID to match the host user when the two differ.
RUN useradd --create-home --uid 1000 --shell /bin/bash dev
USER dev

# Keep all cabal state (package index and compiled dependencies) in one
# directory. devcontainer.json backs it with a named volume, so it survives
# container rebuilds.
ENV CABAL_DIR=/home/dev/.cabal
RUN mkdir -p "$CABAL_DIR"
