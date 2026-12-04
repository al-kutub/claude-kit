# Isolated test runner: nothing touches the host.
#   docker build -t claude-kit-test -f tests/Dockerfile tests
#   docker run --rm -v "$PWD":/src:ro claude-kit-test            # all tests
#   docker run --rm -v "$PWD":/src:ro claude-kit-test mutate     # also prove tests catch regressions
# Linux stands in for macOS here; CI on macos-latest covers BSD tools and bash 3.2.
FROM debian:stable-slim
RUN apt-get update && apt-get install -y --no-install-recommends bash jq git python3 perl shellcheck ca-certificates \
 && rm -rf /var/lib/apt/lists/* && useradd -m tester
ENV LANG=C.UTF-8
USER tester
WORKDIR /home/tester
ENTRYPOINT ["bash", "-c", "cp -R /src kit && cd kit && git config --global user.email t@example.invalid && git config --global user.name t && if [ \"${1:-}\" = mutate ]; then bash tests/mutate.sh; else bash tests/run.sh; fi", "--"]
