output "resource_group_name" {
  description = "Azure Resource Group name."
  value       = data.azurerm_resource_group.this.name
}

output "aks_cluster_name" {
  description = "AKS cluster name."
  value       = azurerm_kubernetes_cluster.this.name
}

output "litellm_api_base" {
  description = "Base URL of the LiteLLM LoadBalancer service."
  value       = try("http://${kubernetes_service_v1.litellm.status[0].load_balancer[0].ingress[0].ip}:4000", "pending-loadbalancer-ip")
}

output "litellm_master_key" {
  description = "Master key for LiteLLM API and Terraform provider."
  value       = local.master_key
  sensitive   = true
}

output "kubeconfig_command" {
  description = "Command to configure kubectl for the AKS cluster."
  value       = "az aks get-credentials --resource-group ${data.azurerm_resource_group.this.name} --name ${azurerm_kubernetes_cluster.this.name}"
}
