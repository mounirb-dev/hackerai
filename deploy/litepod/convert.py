import yaml, re, sys, pathlib
root = pathlib.Path("deploy/dokploy")
doc = yaml.safe_load((root/"docker-compose.yml").read_text(encoding="utf-8"))
S = doc["services"]

# Litepod reserves the service name `app`
S["web"] = S.pop("app")
S = {("web" if k=="web" else k): v for k, v in S.items()}
# drop what Litepod cannot/should not run
for k in ["ollama", "ollama-pull", "trigger-docker-proxy"]:
    S.pop(k, None)
doc["volumes"].pop("ollama-models", None)

# docker-proxy -> Docker-in-Docker (no host socket)
S["docker-proxy"] = {
    "image": "docker:27-dind",
    "restart": "unless-stopped",
    "privileged": True,
    "environment": {"DOCKER_TLS_CERTDIR": ""},
    "command": ["dockerd", "--host=tcp://0.0.0.0:2375", "--host=unix:///var/run/docker.sock", "--storage-driver=overlay2"],
    "volumes": ["dind-data:/var/lib/docker"],
    "healthcheck": {"test": ["CMD", "docker", "-H", "tcp://127.0.0.1:2375", "info"], "interval": "5s", "timeout": "5s", "retries": 30, "start_period": "10s"},
}
doc["volumes"]["dind-data"] = None

# no build on host: pull images built by GitHub Actions
for n in ["web", "setup"]:
    S[n].pop("build", None)
    S[n]["image"] = S[n]["image"].replace(":-local}", ":-latest}")
    S[n]["pull_policy"] = "${HACKERAI_PULL_POLICY:-always}"

# single default network; drop dokploy/trigger networks
for s in S.values():
    s.pop("networks", None)
doc.pop("networks", None)

# supervisor talks to dind; runner containers use the dind host network so they
# resolve compose service names (trigger-webapp, trigger-supervisor)
sup = S["trigger-supervisor"]
sup["environment"]["DOCKER_HOST"] = "tcp://docker-proxy:2375"
sup["environment"]["DOCKER_RUNNER_NETWORKS"] = "host"
sup["depends_on"] = {"docker-proxy": {"condition": "service_healthy"}, "trigger-webapp": {"condition": "service_healthy"}}
S["docker-proxy"]  # keep
S["web"]["depends_on"]["docker-proxy"] = {"condition": "service_healthy"}
S["sandbox-image"]["depends_on"]["docker-proxy"] = {"condition": "service_healthy"}

# configs: inline file contents (escape $ for compose)
for name, cfg in doc["configs"].items():
    if "file" in cfg:
        txt = (root/cfg["file"]).read_text(encoding="utf-8").replace("\r\n", "\n")
        txt = txt.replace("$", "$$")
        cfg.pop("file"); cfg["content"] = txt

class D(yaml.SafeDumper):
    def ignore_aliases(self, data): return True
def strrep(d, s):
    if "\n" in s: return d.represent_scalar("tag:yaml.org,2002:str", s, style="|")
    return d.represent_scalar("tag:yaml.org,2002:str", s)
D.add_representer(str, strrep)
out = yaml.dump(doc, Dumper=D, sort_keys=False, width=200, allow_unicode=True)
hdr = """# HackerAI on Litepod (compose written like a Litepod catalog template).
# Generated from deploy/dokploy/docker-compose.yml by deploy/litepod/convert.py.
# Differences vs Dokploy: no host docker.sock (sandboxes + Trigger runners run in a
# privileged docker-in-docker service named `docker-proxy`), single default network,
# images pulled from ghcr.io (built by .github/workflows/build-images.yml), configs inlined.
"""
pathlib.Path("deploy/litepod/docker-compose.yml").write_text(hdr+out, encoding="utf-8")
print(len(out.splitlines()), "lines")
