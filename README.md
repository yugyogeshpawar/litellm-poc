# AKS + LiteLLM Terraform POC

This repository provisions an Azure Kubernetes Service (AKS) cluster running LiteLLM Proxy (backed by PostgreSQL with `store_model_in_db: true`) and manages the LiteLLM model catalog declaratively via Terraform.

* [ ] Structurex

- [`infra/`](infra/) — Stage 1: Provisions the Azure Resource Group, AKS cluster, PostgreSQL deployment + PVC, and LiteLLM Proxy (`LoadBalancer` on port `4000`).
- [`models/`](models/) — Stage 2: Uses the `BerriAI/litellm` Terraform provider to manage `litellm_model` resources against the running LiteLLM Proxy.

## Prerequisites

1. **Azure CLI (`az`)** installed and authenticated (`az login`), or Service Principal env vars (`ARM_CLIENT_ID`, `ARM_CLIENT_SECRET`, `ARM_TENANT_ID`, `ARM_SUBSCRIPTION_ID`).
2. **Subscription ID** set via `ARM_SUBSCRIPTION_ID` or `TF_VAR_subscription_id`.
3. **Terraform >= 1.5.0** and `kubectl` (optional, for inspecting pods).

## Usage

### 1. Provision AKS and LiteLLM (`infra/`)

```bash
cd infra
export ARM_SUBSCRIPTION_ID="<your-subscription-id>"
terraform init
terraform apply
```

### 2. Manage Models (`models/`)

Export the LiteLLM endpoint and master key from Stage 1 outputs, then apply `models/`:

```bash
cd ../models
export TF_VAR_litellm_api_base="$(terraform -chdir=../infra output -raw litellm_api_base)"
export TF_VAR_litellm_api_key="$(terraform -chdir=../infra output -raw litellm_master_key)"
terraform init
terraform apply
```

### 3. Cleanup

Destroy Stage 2 first (optional), then Stage 1:

```bash
cd infra && terraform destroy
```

---

## API Base URL & API Key Setup

### 1. Getting the LiteLLM API Base URL

When `infra/` is applied, Kubernetes provisions an Azure `LoadBalancer` service (`litellm-proxy` in namespace `litellm`) on port `4000`:

- **Via Terraform output**:
  ```bash
  terraform -chdir=infra output -raw litellm_api_base
  ```
- **Via `kubectl`**:
  ```bash
  kubectl get svc litellm-proxy -n litellm -o jsonpath='http://{.status.loadBalancer.ingress[0].ip}:4000{"\n"}'
  ```

### 2. Master Key (`LITELLM_MASTER_KEY`) vs. Virtual API Keys

- **If you don't pass a custom `litellm_master_key`**: `infra/main.tf` automatically generates a random `sk-...` master key and stores it in Kubernetes secret `litellm-secrets` (and Terraform output `litellm_master_key`).
- **If you want to set or rotate your own Master Key**:
  ```bash
  export TF_VAR_litellm_master_key="sk-your-custom-master-key"
  terraform -chdir=infra apply
  ```
  *(Or retrieve it from AKS anytime: `kubectl get secret litellm-secrets -n litellm -o jsonpath='{.data.LITELLM_MASTER_KEY}' | base64 -d`)*
- **Creating a scoped Virtual API Key (recommended for apps/CI instead of sharing the Master Key)**:
  1. **Via UI**: Open `http://<LITELLM_IP>:4000/ui`, log in with `admin` and your Master Key, go to **Virtual Keys → + Create New Key**.
  2. **Via API**:
     ```bash
     curl -sS -X POST "http://<LITELLM_IP>:4000/key/generate" \
       -H "Authorization: Bearer $(terraform -chdir=infra output -raw litellm_master_key)" \
       -H "Content-Type: application/json" \
       -d '{"key_alias": "ci-sync-key", "models": ["all-proxy-models"]}'
     ```

  > **Note:** Terraform's `BerriAI/litellm` provider calls admin endpoints (`/model/new`, `/model/delete`), which require the **Master Key** (or a key with `proxy_admin` role). Regular virtual keys are for calling `/v1/chat/completions`.
  >
