variable "subscription_id" {
  description = "Azure Subscription ID. Can also be provided via ARM_SUBSCRIPTION_ID."
  type        = string
  default     = null
}

variable "location" {
  description = "Azure region for the resource group and AKS cluster."
  type        = string
  default     = "eastus"
}

variable "resource_group_name" {
  description = "Name of the existing Azure Resource Group."
  type        = string
  default     = "sanbox-litellm"
}

variable "aks_cluster_name" {
  description = "Name of the AKS cluster."
  type        = string
  default     = "aks-litellm-poc"
}

variable "aks_node_count" {
  description = "Initial node count for the default AKS node pool."
  type        = number
  default     = 1
}

variable "aks_vm_size" {
  description = "VM size for the default AKS node pool (Standard_D2als_v7 is a low-cost 2 vCPU / 4 GB RAM SKU available in eastus)."
  type        = string
  default     = "Standard_D2als_v7"
}

variable "litellm_namespace" {
  description = "Kubernetes namespace for LiteLLM and its Postgres database."
  type        = string
  default     = "litellm"
}

variable "litellm_image" {
  description = "Container image for LiteLLM Proxy."
  type        = string
  default     = "ghcr.io/berriai/litellm:main-latest"
}

variable "litellm_master_key" {
  description = "Master key for LiteLLM admin API. If null, a random key is generated."
  type        = string
  default     = null
  sensitive   = true
}

variable "litellm_salt_key" {
  description = "Salt key used by LiteLLM to encrypt credentials in DB. If null, a random key is generated."
  type        = string
  default     = null
  sensitive   = true
}

variable "postgres_password" {
  description = "Password for the in-cluster Postgres database. If null, a random password is generated."
  type        = string
  default     = null
  sensitive   = true
}

variable "tags" {
  description = "Tags applied to Azure resources."
  type        = map(string)
  default = {
    project    = "litellm-aks-poc"
    managed_by = "terraform"
  }
}
