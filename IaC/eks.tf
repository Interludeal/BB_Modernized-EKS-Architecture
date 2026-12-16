resource "aws_eks_cluster" "main" {
  name     = var.cluster_name
  role_arn = aws_iam_role.eks_cluster.arn
  version  = var.cluster_version

  # Default is EXTENDED: once standard support ends the control plane bills ~6x. STANDARD
  # instead auto-upgrades the cluster at end of standard support.
  upgrade_policy {
    support_type = "STANDARD"
  }

  # Explicit access entries only: the CI apply role creates the cluster, and the human admin still needs kubectl.
  access_config {
    authentication_mode                         = "API_AND_CONFIG_MAP"
    bootstrap_cluster_creator_admin_permissions = false
  }

  vpc_config {
    subnet_ids              = aws_subnet.public[*].id
    endpoint_public_access  = true
    endpoint_private_access = true
  }

  depends_on = [aws_iam_role_policy_attachment.eks_cluster_policy]

  tags = {
    Name = var.cluster_name
  }
}

resource "aws_eks_node_group" "main" {
  cluster_name    = aws_eks_cluster.main.name
  node_group_name = "${local.name}-ng"
  node_role_arn   = aws_iam_role.eks_node.arn
  subnet_ids      = aws_subnet.public[*].id
  instance_types  = [var.node_instance_type]

  scaling_config {
    desired_size = var.node_desired_size
    min_size     = var.node_min_size
    max_size     = var.node_max_size
  }

  depends_on = [
    aws_iam_role_policy_attachment.eks_node_worker,
    aws_iam_role_policy_attachment.eks_node_cni,
    aws_iam_role_policy_attachment.eks_node_ecr_readonly,
  ]

  tags = {
    Name = "${local.name}-ng"
  }
}

data "aws_iam_role" "tf_apply" {
  name = "${local.name}-github-tf-apply" # created by IaC/bootstrap
}

locals {
  cluster_admins = {
    user = "arn:aws:iam::${data.aws_caller_identity.current.account_id}:user/${var.admin_user_name}"
    ci   = data.aws_iam_role.tf_apply.arn
  }
}

resource "aws_eks_access_entry" "admin" {
  for_each      = local.cluster_admins
  cluster_name  = aws_eks_cluster.main.name
  principal_arn = each.value
}

resource "aws_eks_access_policy_association" "admin" {
  for_each      = local.cluster_admins
  cluster_name  = aws_eks_cluster.main.name
  principal_arn = aws_eks_access_entry.admin[each.key].principal_arn
  policy_arn    = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSClusterAdminPolicy"

  access_scope {
    type = "cluster"
  }
}

# App CI reads the app namespace to confirm that Argo CD rolled out the new image.
resource "aws_eks_access_entry" "deploy_check" {
  cluster_name  = aws_eks_cluster.main.name
  principal_arn = aws_iam_role.github_ecr_push.arn
}

resource "aws_eks_access_policy_association" "deploy_check" {
  cluster_name  = aws_eks_cluster.main.name
  principal_arn = aws_eks_access_entry.deploy_check.principal_arn
  policy_arn    = "arn:aws:eks::aws:cluster-access-policy/AmazonEKSViewPolicy"

  access_scope {
    type       = "namespace"
    namespaces = ["app"]
  }
}
