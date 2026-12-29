# Importing Manually Created LiteLLM Models into Terraform (`models/`)

Use this guide when a model was created manually in the LiteLLM UI (or via API) and you want to bring it under Terraform management in `models/`.

> **Note:** If you are creating a **brand-new** model from Terraform, you do **not** need to import anything—just add it to `models/terraform.tfvars` and run `terraform -chdir=models apply`.

---

## 0. Getting Your LiteLLM API Base URL & API Key (Master Key)

### API Base URL (`LITELLM_API_BASE`)

Get the public `LoadBalancer` URL provisioned by `infra/`:

```bash
# Via Terraform output
terraform -chdir=infra output -raw litellm_api_base

# Or directly from Kubernetes
kubectl get svc litellm-proxy -n litellm -o jsonpath='http://{.status.loadBalancer.ingress[0].ip}:4000{"\n"}'
```

### Master Key (`LITELLM_MASTER_KEY`)

`infra/` auto-generates a `sk-...` Master Key and stores it in Kubernetes secret `litellm-secrets` (unless you set `TF_VAR_litellm_master_key` yourself):

```bash
# Retrieve from Terraform output
terraform -chdir=infra output -raw litellm_master_key

# Or retrieve directly from Kubernetes secret
kubectl get secret litellm-secrets -n litellm -o jsonpath='{.data.LITELLM_MASTER_KEY}' | base64 -d && echo ""
```

To set or rotate a custom Master Key via Terraform:

```bash
export TF_VAR_litellm_master_key="sk-your-custom-master-key"
terraform -chdir=infra apply
```

### Generating Virtual / Admin Keys (UI or API)

- **Via Admin UI**: Open `http://<LITELLM_IP>:4000/ui`, sign in with username `admin` and your Master Key, then go to **Virtual Keys → + Create New Key**. 
- **Via API**:
  ```bash
  curl -sS -X POST "http://<LITELLM_IP>:4000/key/generate" \
    -H "Authorization: Bearer $LITELLM_MASTER_KEY" \
    -H "Content-Type: application/json" \
    -d '{"key_alias": "team-key", "models": ["all-proxy-models"]}'
  ```

> **Note:** Terraform's `BerriAI/litellm` provider calls admin endpoints (`/model/new`, `/model/delete`), which require the **Master Key** (or a key with `proxy_admin` permissions). Regular virtual keys are for inference calls.

---

## 1. Export LiteLLM Connection Details

From the repository root:

```bash
export TF_VAR_litellm_api_base="$(terraform -chdir=infra output -raw litellm_api_base)"
export TF_VAR_litellm_api_key="$(terraform -chdir=infra output -raw litellm_master_key)"
```

## 2. Find the Model's ID in LiteLLM

Query `/model/info` and grab `model_info.id` for the model you want to import:

```bash
curl -sS -H "Authorization: Bearer $TF_VAR_litellm_api_key" \
  "$TF_VAR_litellm_api_base/model/info" | python3 -m json.tool
```

## 3. Add the Model to `models/terraform.tfvars`

Add an entry under `models = { ... }` matching the model's `model_name`, `custom_llm_provider`, and `base_model` (plus optional `model_api_base`, `api_version`, `tpm`, `rpm`):

```hcl
  my_model = {
    model_name          = "<model_name>"
    custom_llm_provider = "<provider>"
    base_model          = "<base_model>"
  }
```

## 4. Import into Terraform State

### Option A: Using `terraform import` (CLI)

```bash
terraform -chdir=models import 'litellm_model.managed["my_model"]' "<MODEL_INFO_ID>"
terraform -chdir=models apply
```

### Option B: Using an `import.tf` block

Create `models/import.tf`:

```hcl
import {
  to = litellm_model.managed["my_model"]
  id = "<MODEL_INFO_ID>"
}
```

Then run:

```bash
terraform -chdir=models plan
terraform -chdir=models apply
```

After `apply` succeeds, delete `models/import.tf` so future runs don't reference it.

## 5. Automating UI-to-Terraform Sync (GitHub Actions)

To sync UI-created models automatically:

1. Schedule or trigger a GitHub Actions workflow that calls `GET $LITELLM_API_BASE/model/info`.
2. Diff the returned `model_info.id` values against `models/terraform.tfstate` (or `models/terraform.tfvars`).
3. For any unmanaged model, append its definition to `models/terraform.tfvars`, run `terraform -chdir=models import`, commit the updated `terraform.tfvars`, and run `terraform -chdir=models apply`.
