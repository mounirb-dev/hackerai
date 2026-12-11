# Deploy HackerAI on Litepod

Same stack as `deploy/dokploy`, adapted for Litepod (`docker-compose.yml` is generated from the
Dokploy one by `convert.py`; `env.template` replaces `template.toml`).

What changes vs Dokploy:

- **No host `docker.sock`.** Litepod only accepts named volumes, so `docker-proxy` and
  `trigger-docker-proxy` are replaced by one privileged `docker:27-dind` service called `docker-proxy`.
  Per-user sandboxes and Trigger task runners run inside it, isolated from the Litepod host.
  Never expose port 2375.
- Images are pulled from `ghcr.io/mounirb-dev/hackerai-{app,setup}:latest` (built by the
  `build-images` workflow, arm64). Make both packages public or add registry credentials in Litepod.
- One default network; Trigger runners use the dind host network to resolve compose service names.
- Bundled Ollama removed: set `OLLAMA_BASE_URL` / `OLLAMA_API_KEY` to a remote Ollama.

## Deploy

1. Create the five hostnames in `env.template` (all pointing at the Litepod host).
2. Litepod `deploy_compose`: `compose` = `docker-compose.yml`, `env` = `env.template`,
   `port` = 3000, `host` = the app hostname. Then add the other domains:
   `convex:3210`, `garage:3900`, `centrifugo:8000`, `trigger-webapp:3000`.
3. Wait for `setup` and `sandbox-image` to exit 0, open the app, sign up at `/auth/sign-up`, then set
   `AUTH_ALLOW_SIGNUPS=false` and redeploy.
4. Deploy the Trigger tasks as described in `deploy/dokploy/README.md` (Limitations).
