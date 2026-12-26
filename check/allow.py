"""mitmproxy addon: imitate the outbound rules of a coding agent's cloud session.

AGENT=claude allows only listed hosts, re-signs TLS (mitmproxy does that by itself),
and refuses GitHub archives and API calls for repositories outside the session, as
https://code.claude.com/docs/en/cloud-environments describes (2026-12-25).
STRICT_GITHUB=1 also refuses release downloads, which one user reported.
AGENT=copilot allows listed hosts and their subdomains and leaves TLS alone, as
https://docs.github.com/en/copilot/how-tos/copilot-on-github/customize-copilot/customize-the-firewall
describes. Python because mitmproxy addons have no other language.
"""
import os
import re

from mitmproxy import http

rules = [
    line.strip()
    for path in os.environ["ALLOW_FILES"].split(",")
    for line in open(path)
    if line.strip() and not line.startswith("#")
] + os.environ.get("EXTRA_DOMAINS", "").split()
rules = [rule.lower() for rule in rules]
strict = os.environ.get("STRICT_GITHUB") == "1"
copilot = os.environ.get("AGENT") == "copilot"
own_api = f"/repos/{os.environ.get('OWN_REPO')}".lower()


def allowed(host):
    host = host.lower()
    return any(
        host == rule
        or (rule.startswith("*.") and host.endswith(rule[1:]))
        or (copilot and host.endswith("." + rule))
        for rule in rules
    )


def refuse(flow, why, host=None):
    print(f"DENY {(host or flow.request.host).lower()} {why}", flush=True)
    flow.response = http.Response.make(403, f"blocked: {why}".encode())


def http_connect(flow):
    host = flow.request.host
    if not allowed(host):
        refuse(flow, "host not in allowlist")
    elif copilot:
        print(f"ALLOW {host}", flush=True)


def tls_clienthello(data):
    data.ignore_connection = copilot


def request(flow):
    # The host that is contacted and the one in the Host header, which a server may go by.
    host, path = flow.request.host.lower(), flow.request.path
    hosts = (host, flow.request.pretty_host.lower())
    api = path.lower().split("?")[0]
    for name in hosts:
        if not allowed(name):
            return refuse(flow, "host not in allowlist", name)
    if copilot:
        return None
    if "codeload.github.com" in hosts or ("github.com" in hosts and "/archive/" in path):
        return refuse(flow, "source archive of a repository outside the session")
    own = api == own_api or api.startswith(own_api + "/")
    if "api.github.com" in hosts:
        if api.startswith("/repos/") and not own or api.startswith("/repositories"):
            return refuse(flow, "API for a repository outside the session")
        if api == "/graphql" or api.startswith("/graphql/"):
            return refuse(flow, "GraphQL")
    if strict and "github.com" in hosts and re.search(r"/releases/(latest/)?download/", path):
        return refuse(flow, "release asset (strict mode)")
    print(f"ALLOW {host}", flush=True)
