output "namespace" {
  description = "Name of the base-services namespace"
  value       = kubernetes_namespace.base_services.metadata[0].name
}

# Temporarily commented out - services are disabled
# output "argocd_server_service" {
#   description = "ArgoCD server service name"
#   value       = "${helm_release.argocd.name}-server"
# }
#
# output "grafana_service" {
#   description = "Grafana service name"
#   value       = "${helm_release.prometheus.name}-grafana"
# }
#
# output "jenkins_service" {
#   description = "Jenkins service name"
#   value       = "${helm_release.jenkins.name}"
# }

