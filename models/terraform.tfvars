models = {
  gpt4o_mini = {
    model_name          = "gpt-4o-mini"
    custom_llm_provider = "openai"
    base_model          = "gpt-4o-mini"
    tpm                 = 100000
    rpm                 = 500
  }

  gpt4o = {
    model_name          = "gpt-4o"
    custom_llm_provider = "openai"
    base_model          = "gpt-4o"
    tpm                 = 100000
    rpm                 = 500
  }
}
