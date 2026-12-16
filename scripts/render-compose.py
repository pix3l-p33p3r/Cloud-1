#!/usr/bin/env python3
"""Render docker-compose.yml (repo root) from the role template with the default node count.

The subject asks for a docker-compose.yml in the repository; the real one on the server is
rendered by Ansible from the same template, so `scripts/render-compose.py --check` fails when
the file in git has drifted from the template.

The nginx image build contexts are rendered from the same templates Ansible installs on the
server, with a placeholder hostname, so `docker build` has a config to COPY.
"""
import re
import sys
from pathlib import Path

from jinja2 import Environment, StrictUndefined

ROOT = Path(__file__).resolve().parent.parent
TEMPLATE = ROOT / "roles/stack/templates/docker-compose.yml.j2"
TARGET = ROOT / "docker-compose.yml"
LB_TEMPLATE = ROOT / "roles/web/templates/nginx-lb.conf.j2"
LB_TARGET = ROOT / "docker/nginx-lb/conf/default.conf"
NODE_TEMPLATE = ROOT / "roles/web/templates/nginx-node.conf.j2"
NODE_TARGET = ROOT / "docker/nginx-node/conf/default.conf"
DEFAULT_NODES = 2


def regex_replace(value, pattern, replacement):
    return re.sub(pattern, replacement, str(value))


def environment() -> Environment:
    env = Environment(undefined=StrictUndefined, trim_blocks=True, lstrip_blocks=True,
                      keep_trailing_newline=True)
    env.filters["regex_replace"] = regex_replace
    return env


def render_all() -> dict:
    env = environment()
    compose = env.from_string(TEMPLATE.read_text()).render(
        cloud1_web_nodes=DEFAULT_NODES,
        cloud1_pma_path="/phpmyadmin/",
    )
    lb = env.from_string(LB_TEMPLATE.read_text()).render(
        cloud1_web_nodes=DEFAULT_NODES,
        cloud1_public_host="_",
        cloud1_pma_path="/phpmyadmin/",
    )
    node = env.from_string(NODE_TEMPLATE.read_text()).render(
        item=1,
        cloud1_server_ip="",
    )
    return {TARGET: compose, LB_TARGET: lb, NODE_TARGET: node}


if __name__ == "__main__":
    rendered = render_all()
    if "--check" in sys.argv:
        stale = [str(path.relative_to(ROOT)) for path, text in rendered.items()
                 if not path.exists() or path.read_text() != text]
        if stale:
            sys.exit("out of date: " + ", ".join(stale) + ". Run make compose")
        print("docker-compose.yml matches its template")
    else:
        for path, text in rendered.items():
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(text)
            print(f"wrote {path.relative_to(ROOT)} ({DEFAULT_NODES} web nodes)")
