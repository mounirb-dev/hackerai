# HackerAI on Litepod

`litepod-compose.yml` (repo root) is the working stack: app, data services and Trigger.dev with the
worker running `trigger dev` (no supervisor, registry or Docker socket needed; not meant by Trigger for
production use). `full-stack.experimental.yml` does not deploy.

## Sandbox and Trigger

1. On the host run `sandbox-docker-host.sh` as root and build the sandbox image as `hk-docker`.
2. Deploy, then read `TRIGGER_PROJECT_ID` / `TRIGGER_SECRET_KEY` from the `trigger-credentials` volume,
   set them as variables in Litepod and redeploy.
3. Trigger variables: `TRIGGER_{POSTGRES,CLICKHOUSE}_PASSWORD`, `TRIGGER_OBJECT_STORE_SECRET`,
   `TRIGGER_{SESSION,MAGIC_LINK,PROVIDER,COORDINATOR,MANAGED_WORKER}_SECRET`,
   `TRIGGER_ENCRYPTION_KEY` (32 chars), `TRIGGER_CLI_TOKEN` (`tr_pat_` + hex).

## Deploy

1. Litepod `deploy_compose` with `litepod-compose.yml` and the variables of `env.template`
   (`host` = app domain, `port` = 3000).
2. Add domains: `cvx.*` -> 3210, `s3-*` -> 3900, `ws-*` -> 8000, then **redeploy** (routes of new
   domains return 502 until the next deploy).
3. Create your account at `/auth/sign-up`, then set `AUTH_ALLOW_SIGNUPS=false` and redeploy.

## Litepod / podman-compose pitfalls found

1. `restart: 'no'` is rewritten to `restart: no`, which YAML reads as `False`. Podman refuses to create
   the container and podman-compose waits for it until the 30 minute timeout. Omit `restart` for one-shots.
2. `${VAR:-default}` is not interpolated in the git/compose mode: the literal text reaches the container.
3. Top-level `configs:` are not mounted. Write files from an init container into named volumes.
4. Host `docker.sock` and `privileged` are refused.
5. Service name `app` is reserved.
6. A new release is refused while the public service declares volumes and an old runtime exists.
7. Deleting an application can leave containers and hung `podman-compose` processes on the server.
