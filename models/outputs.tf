output "managed_models" {
  description = "Map of LiteLLM models managed by Terraform."
  value = {
    for k, v in litellm_model.managed : k => {
      id         = v.id
      model_name = v.model_name
    }
  }
}
