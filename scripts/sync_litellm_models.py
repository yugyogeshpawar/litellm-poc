#!/usr/bin/env python3
"""Sync unmanaged models from LiteLLM (/model/info) into models/terraform.tfvars and Terraform state."""

from __future__ import annotations

import json
import os
import re
import subprocess
import sys
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
MODELS_DIR = ROOT / "models"
TFVARS_PATH = MODELS_DIR / "terraform.tfvars"


def fetch_litellm_models(api_base: str, api_key: str) -> list[dict]:
    req = urllib.request.Request(
        f"{api_base.rstrip('/')}/model/info",
        headers={"Authorization": f"Bearer {api_key}"},
    )
    with urllib.request.urlopen(req, timeout=30) as resp:
        payload = json.loads(resp.read().decode("utf-8"))
    return payload.get("data", [])


def parse_existing_model_names(tfvars_text: str) -> tuple[set[str], set[str]]:
    keys = set(re.findall(r"^\s{2}([A-Za-z0-9_]+)\s*=\s*\{", tfvars_text, flags=re.MULTILINE))
    names = set(re.findall(r'^\s*model_name\s*=\s*"([^"]+)"', tfvars_text, flags=re.MULTILINE))
    return keys, names


def make_safe_key(name: str, existing_keys: set[str]) -> str:
    base = re.sub(r"[^a-z0-9]+", "_", name.lower()).strip("_") or "model"
    if base[0].isdigit():
        base = f"m_{base}"
    candidate = base
    idx = 2
    while candidate in existing_keys:
        candidate = f"{base}_{idx}"
        idx += 1
    existing_keys.add(candidate)
    return candidate


def format_hcl_block(key: str, item: dict) -> str:
    params = item.get("litellm_params", {})
    info = item.get("model_info", {})

    model_name = item["model_name"]
    provider = params.get("custom_llm_provider") or (
        params["model"].split("/", 1)[0] if "/" in params.get("model", "") else "openai"
    )
    base_model = info.get("base_model") or model_name

    lines = [
        f"  {key} = {{",
        f'    model_name          = "{model_name}"',
        f'    custom_llm_provider = "{provider}"',
        f'    base_model          = "{base_model}"',
    ]
    if params.get("api_base"):
        lines.append(f'    model_api_base      = "{params["api_base"]}"')
    if params.get("api_version"):
        lines.append(f'    api_version         = "{params["api_version"]}"')
    if params.get("tpm") is not None:
        lines.append(f'    tpm                 = {int(params["tpm"])}')
    if params.get("rpm") is not None:
        lines.append(f'    rpm                 = {int(params["rpm"])}')
    lines.append("  }")
    return "\n".join(lines)


def append_blocks_to_tfvars(tfvars_text: str, blocks: list[str]) -> str:
    idx = tfvars_text.rfind("}")
    if idx == -1:
        raise ValueError("Could not find closing '}' of models map in models/terraform.tfvars")
    prefix = tfvars_text[:idx].rstrip()
    joined = "\n\n".join(blocks)
    return f"{prefix}\n\n{joined}\n}}\n"


def run_terraform_import(key: str, model_id: str) -> None:
    addr = f'litellm_model.managed["{key}"]'
    subprocess.run(
        ["terraform", f"-chdir={MODELS_DIR}", "import", addr, model_id],
        check=True,
    )


def main() -> int:
    api_base = os.environ.get("TF_VAR_litellm_api_base") or os.environ.get("LITELLM_API_BASE")
    api_key = os.environ.get("TF_VAR_litellm_api_key") or os.environ.get("LITELLM_API_KEY")
    if not api_base or not api_key:
        print("Missing LITELLM_API_BASE / LITELLM_API_KEY (or TF_VAR_litellm_api_*)", file=sys.stderr)
        return 1

    os.environ["TF_VAR_litellm_api_base"] = api_base
    os.environ["TF_VAR_litellm_api_key"] = api_key

    tfvars_text = TFVARS_PATH.read_text(encoding="utf-8")
    existing_keys, existing_names = parse_existing_model_names(tfvars_text)
    live_models = fetch_litellm_models(api_base, api_key)

    new_items: list[tuple[str, str, str]] = []
    for item in live_models:
        model_name = item.get("model_name")
        model_id = item.get("model_info", {}).get("id")
        if not model_name or not model_id or model_name in existing_names:
            continue
        key = make_safe_key(model_name, existing_keys)
        new_items.append((key, model_id, format_hcl_block(key, item)))
        existing_names.add(model_name)

    if not new_items:
        print("No new unmanaged models found in LiteLLM.")
        return 0

    updated_tfvars = append_blocks_to_tfvars(tfvars_text, [b for _, _, b in new_items])
    TFVARS_PATH.write_text(updated_tfvars, encoding="utf-8")
    print(f"Added {len(new_items)} model(s) to {TFVARS_PATH}: {[k for k, _, _ in new_items]}")

    if os.environ.get("SKIP_TERRAFORM_IMPORT", "").lower() != "true":
        for key, model_id, _ in new_items:
            run_terraform_import(key, model_id)
        subprocess.run(["terraform", f"-chdir={MODELS_DIR}", "apply", "-auto-approve"], check=True)

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
