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
strict = os.environ.get("STRICT_GITHUB") == "1"
copilot = os.environ.get("AGENT") == "copilot"
own_api = f"/repos/{os.environ.get('OWN_REPO')}/"


def allowed(host):
    return any(
        host == rule
        or (rule.startswith("*.") and host.endswith(rule[1:]))
        or (copilot and host.endswith("." + rule))
        for rule in rules
    )


def refuse(flow, why):
    print(f"DENY {flow.request.pretty_host} {why}", flush=True)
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
    host, path = flow.request.pretty_host, flow.request.path
    if not allowed(host):
        return refuse(flow, "host not in allowlist")
    if copilot:
        return None
    if host == "codeload.github.com" or (host == "github.com" and "/archive/" in path):
        return refuse(flow, "source archive of a repository outside the session")
    if host == "api.github.com" and path.startswith("/repos/") and not path.startswith(own_api):
        return refuse(flow, "API for a repository outside the session")
    if strict and host == "github.com" and re.search(r"/releases/(latest/)?download/", path):
        return refuse(flow, "release asset (strict mode)")
    print(f"ALLOW {host}", flush=True)
