variable "litellm_api_base" {
  description = "Base URL of your running LiteLLM server (set via TF_VAR_litellm_api_base)."
  type        = string
  nullable    = false
}

variable "litellm_api_key" {
  description = "LiteLLM master/management key (set via TF_VAR_litellm_api_key)."
  type        = string
  sensitive   = true
  nullable    = false
}

variable "models" {
  description = "LiteLLM models managed by Terraform, keyed by a stable ID."
  type = map(object({
    model_name          = string
    custom_llm_provider = string
    base_model          = optional(string)
    model_api_base      = optional(string)
    api_version         = optional(string)
    tpm                 = optional(number)
    rpm                 = optional(number)
  }))
  default = {}
}
