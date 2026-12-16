output "vpc_id" {
  value = aws_vpc.main.id
}

output "public_subnet_ids" {
  value = aws_subnet.public[*].id
}

output "eks_cluster_name" {
  value = aws_eks_cluster.main.name
}

output "eks_cluster_endpoint" {
  value = aws_eks_cluster.main.endpoint
}

output "eks_cluster_oidc_provider_arn" {
  value = aws_iam_openid_connect_provider.eks.arn
}

output "eks_node_role_arn" {
  value = aws_iam_role.eks_node.arn
}

output "alb_controller_irsa_role_arn" {
  value = aws_iam_role.alb_controller.arn
}

output "eso_irsa_role_arn" {
  value = aws_iam_role.eso.arn
}

output "ecr_frontend_repository_url" {
  value = aws_ecr_repository.frontend.repository_url
}

output "ecr_backend_repository_url" {
  value = aws_ecr_repository.backend.repository_url
}

output "postgres_instance_id" {
  value = aws_instance.postgres.id
}

output "postgres_public_ip" {
  value = aws_instance.postgres.public_ip
}

output "postgres_ssm_connect_command" {
  description = "Run after apply to open a shell on the Postgres host (no SSH key needed)"
  value       = "aws ssm start-session --target ${aws_instance.postgres.id} --region ${var.aws_region}"
}

output "github_ecr_push_role_arn" {
  description = "Repo variable AWS_ECR_ROLE_ARN"
  value       = aws_iam_role.github_ecr_push.arn
}

output "waf_web_acl_arn" {
  description = "Passed to the ALB controller as IngressClassParams wafv2AclArn by IaC/platform"
  value       = aws_wafv2_web_acl.alb.arn
}

output "eks_cluster_ca" {
  value = aws_eks_cluster.main.certificate_authority[0].data
}

output "postgres_security_group_id" {
  value = aws_security_group.postgres.id
}
