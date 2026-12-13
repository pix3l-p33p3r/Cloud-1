#!/usr/bin/env python3
"""Render docker-compose.yml (repo root) from the role template with the default node count.

The subject asks for a docker-compose.yml in the repository; the real one on the server is
rendered by Ansible from the same template, so `scripts/render-compose.py --check` fails when
the file in git has drifted from the template.
"""
import sys
from pathlib import Path

from jinja2 import Environment, StrictUndefined

ROOT = Path(__file__).resolve().parent.parent
TEMPLATE = ROOT / "roles/app/templates/docker-compose.yml.j2"
TARGET = ROOT / "docker-compose.yml"
DEFAULT_NODES = 2


def render() -> str:
    env = Environment(undefined=StrictUndefined, trim_blocks=True, lstrip_blocks=True,
                      keep_trailing_newline=True)
    return env.from_string(TEMPLATE.read_text()).render(cloud1_web_nodes=DEFAULT_NODES)


if __name__ == "__main__":
    text = render()
    if "--check" in sys.argv:
        if not TARGET.exists() or TARGET.read_text() != text:
            sys.exit("docker-compose.yml is out of date: run make compose")
        print("docker-compose.yml matches its template")
    else:
        TARGET.write_text(text)
        print(f"wrote {TARGET.name} ({DEFAULT_NODES} web nodes)")
