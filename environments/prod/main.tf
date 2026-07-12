module "deployment_metadata" {
  source = "../../modules/deployment-metadata"

  environment      = var.environment
  owner            = var.owner
  application_name = var.application_name
  replicas         = var.replicas
  tags             = var.tags
}
