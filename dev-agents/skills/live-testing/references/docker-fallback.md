# Docker Fallback

How to run a scenario the local environment cannot run: build an image with the environment it needs, run the scenario inside, and collect the same evidence as from a local run.

## When to Use It

The local run always comes first. Switch to Docker when the environment, not the product, stops the scenario:

- a toolchain or runtime version, system library, or external tool is missing or conflicts with the installed one
- the scenario needs a service (database, broker, cache) that is not running locally
- the symptom is reported on another Linux distribution, libc, or CPU architecture, or appears only in CI
- the scenario needs a clean machine: first install, no caches, no user config
- the symptom does not reproduce locally and the reported environment differs from yours

Never install packages, runtimes, or services on the host to unblock a scenario; that is what the image is for.

Docker does not help when the scenario needs macOS or Windows, a GUI session, special hardware, a hosted platform (Roblox), or real credentials. Record it as `Blocked` with that reason and do not build an image.

## 1. Check Docker

`docker info` must exit 0. When Docker is missing or its daemon does not run, do not install or start it: record the scenario as `Blocked`, naming both the local blocker and the Docker one.

## 2. Choose the Environment

First match wins:

1. The image, compose file, or `.devcontainer/` the project ships, when it provides what the scenario needs. Run compose under your own project name (`docker compose -p da-<slug> ...`), and check the file first for host mounts and fixed ports.
2. The environment from the bug report or the CI job: same distribution, versions, and architecture.
3. The official image of the toolchain version the project pins (the profile's `toolchain.md` says where), plus the system packages the build needs.

Use official images or ones the project already names, with an explicit version tag, never `latest`.

## 3. Write the Image

Files go to `.local/testing/docker/<slug>/` under the main repository root; the project's own Dockerfile and `.dockerignore` stay untouched:

```
Dockerfile                 # base image, system packages, build, install
Dockerfile.dockerignore    # BuildKit reads it instead of the project's .dockerignore
scenario/run.sh            # the scenario; its exit status is the result
```

```dockerfile
FROM <official-image>:<version>
RUN <install system packages>
WORKDIR /src
COPY . .
RUN <the profile's build command>
COPY --from=scenario . /scenario/
CMD ["sh", "/scenario/run.sh"]
```

- The checkout is copied in, never bind-mounted, so nothing in the container can change source files.
- `Dockerfile.dockerignore` excludes `.git` (unless the build reads it), `.local`, `**/.env*`, other credential files, and host build output and dependencies (`**/target`, `**/node_modules`, `**/.venv`), which are built for the wrong platform.
- No secret goes into the image, a build argument, or the scenario. Use test values.
- Build and install the artifact the way a user gets it. Running only the unit tests in the container is not a live test.

## 4. Build and Run

`<run>` is a unique id for this session, for example `da-20260115-143000`. It labels everything you create.

```bash
D=<main root>/.local/testing/docker/<slug>
docker build --progress=plain --label dev-agents.run=<run> -t dev-agents-live/<slug>:<run> \
  -f "$D/Dockerfile" --build-context scenario="$D/scenario" . > "$D/build.log" 2>&1; echo "build=$?"
docker run --init --name <run>-app --label dev-agents.run=<run> --memory 4g \
  dev-agents-live/<slug>:<run> > "$D/run.log" 2>&1; echo "run=$?"
docker inspect -f '{{.State.ExitCode}} oom={{.State.OOMKilled}}' <run>-app
```

- **Long builds**: `run_in_background` with an explicit `timeout`.
- **Servers**: `docker run -d -p 127.0.0.1::<port> ...`, then `docker port` for the address and `docker logs` for the output. Wait until the server answers; do not sleep a fixed time.
- **Services**: create a labelled network (`docker network create --label dev-agents.run=<run> <run>-net`) and start each service and the artifact on it with `--network`; they reach each other by container name.
- **Interactive programs**: `docker run -it ...` inside a `rex-terminal` terminal.
- **Another architecture**: `--platform linux/amd64` on both build and run. This is emulation when the host differs: confirm a crash there by other evidence, and take no timings.
- **Isolation**: no `--privileged`, no `--network host`, no Docker socket, no host home directory or credentials mounted. A scenario that needs one of these is `Blocked`.

## 5. Read the Result

- **The environment failed**: the image does not build because of a missing package, `docker run` exits 125 (Docker error), or 126/127 comes from a missing tool. Fix the Dockerfile and retry. After three failed fixes stop and record `Blocked` with the last error.
- **The product failed**: the project does not build or install in an environment it claims to support, or the scenario misses its pass criterion. This is a finding. 137 with `oom=true` means the memory limit: raise it once before calling it a leak.
- **The scenario passed**: the result holds for this environment only. When the symptom was reported on macOS or Windows, a clean run in a Linux container does not refute it.

Before reporting a failure, rerun it in a fresh container.

Performance numbers from a container are not comparable with local sessions; never record them as a benchmark baseline.

## 6. Report

In the handoff or journal, write one `Environment:` line per scenario: `docker`, the base image with its digest (the `FROM` line of `build.log` prints it), the architecture, and the local blocker that made Docker necessary. An issue filed from such a run contains the Dockerfile, the scenario, and the build and run commands, so that anyone can repeat it.

In `coverage-status.md` a scenario verified this way counts as tested; write `docker: <image>` in Result.

## 7. Clean Up

Always, also after a failure. Remove only what carries your label:

```bash
docker ps -aq --filter label=dev-agents.run=<run> | xargs -r docker rm -fv
docker network ls -q --filter label=dev-agents.run=<run> | xargs -r docker network rm
docker images -q --filter label=dev-agents.run=<run> | sort -u | xargs -r docker rmi -f
```

An image that `docker run` or `docker pull` fetched directly (a service, a comparison environment) carries no label. Before its first use check `docker image inspect <image>`; if it was not there, remove it by name at the end (`docker rmi <image>`), otherwise leave it.

For compose: `docker compose -p da-<slug> down -v --rmi local`. Never run `docker system prune` or any other prune: images, volumes, and build cache of other projects are not yours.

Keep the Dockerfile and the scenario. When the environment will be needed again, link them from a playbook.
