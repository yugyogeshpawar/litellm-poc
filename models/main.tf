terraform {
  required_version = ">= 1.5.0"

  required_providers {
    litellm = {
      source  = "BerriAI/litellm"
      version = "= 1.114.2"
    }
  }
}

provider "litellm" {
  api_base = var.litellm_api_base
  api_key  = var.litellm_api_key
}

resource "litellm_model" "managed" {
  for_each = var.models

  model_name          = each.value.model_name
  custom_llm_provider = each.value.custom_llm_provider
  base_model          = coalesce(each.value.base_model, each.value.model_name)
  model_api_base      = each.value.model_api_base
  api_version         = each.value.api_version
  tpm                 = each.value.tpm
  rpm                 = each.value.rpm
}
