# In-cluster add-ons. Separate state so it can be destroyed before the cluster.
# Order: AWS Load Balancer Controller -> External Secrets Operator -> Argo CD -> Argo CD Application.

terraform {
  required_version = ">= 1.6.0"

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
    helm = {
      source  = "hashicorp/helm"
      version = "~> 3.0"
    }
  }

  backend "s3" {
    bucket         = "bb-tfstate-027457927660"
    key            = "platform/terraform.tfstate"
    region         = "ap-southeast-2"
    dynamodb_table = "bb-terraform-locks"
    encrypt        = true
  }
}

locals {
  region = "ap-southeast-2"
  infra  = data.terraform_remote_state.infra.outputs
}

data "terraform_remote_state" "infra" {
  backend = "s3"
  config = {
    bucket = "bb-tfstate-027457927660"
    key    = "iac/terraform.tfstate"
    region = "ap-southeast-2"
  }
}

provider "aws" {
  region = local.region
}

provider "helm" {
  kubernetes = {
    host                   = local.infra.eks_cluster_endpoint
    cluster_ca_certificate = base64decode(local.infra.eks_cluster_ca)
    # exec, not a static token: a token expires after 15 minutes, which can be mid-apply.
    exec = {
      api_version = "client.authentication.k8s.io/v1beta1"
      command     = "aws"
      args        = ["eks", "get-token", "--cluster-name", local.infra.eks_cluster_name, "--region", local.region]
    }
  }
}

resource "helm_release" "alb_controller" {
  name       = "aws-load-balancer-controller"
  namespace  = "kube-system"
  repository = "https://aws.github.io/eks-charts"
  chart      = "aws-load-balancer-controller"
  version    = "3.8.0" # IaC/policies/alb_controller_policy.json matches this version

  values = [yamlencode({
    clusterName                 = local.infra.eks_cluster_name
    region                      = local.region
    vpcId                       = local.infra.vpc_id
    replicaCount                = 1
    enableServiceMutatorWebhook = false
    serviceAccount = {
      create      = true
      name        = "aws-load-balancer-controller"
      annotations = { "eks.amazonaws.com/role-arn" = local.infra.alb_controller_irsa_role_arn }
    }
    ingressClass               = "alb"
    createIngressClassResource = true
    ingressClassParams = {
      create = true
      spec   = { wafv2AclArn = local.infra.waf_web_acl_arn }
    }
    resources = { requests = { cpu = "50m", memory = "96Mi" }, limits = { memory = "256Mi" } }
  })]
}

resource "helm_release" "external_secrets" {
  name             = "external-secrets"
  namespace        = "external-secrets"
  create_namespace = true
  repository       = "https://charts.external-secrets.io"
  chart            = "external-secrets"
  version          = "2.15.0"

  values = [yamlencode({
    serviceAccount = {
      name        = "external-secrets"
      annotations = { "eks.amazonaws.com/role-arn" = local.infra.eso_irsa_role_arn }
    }
    resources      = { requests = { cpu = "20m", memory = "64Mi" }, limits = { memory = "192Mi" } }
    webhook        = { resources = { requests = { cpu = "10m", memory = "32Mi" }, limits = { memory = "128Mi" } } }
    certController = { resources = { requests = { cpu = "10m", memory = "48Mi" }, limits = { memory = "192Mi" } } }
  })]

  depends_on = [helm_release.alb_controller]
}

# Not exposed outside the cluster (server stays ClusterIP, no Ingress).
resource "helm_release" "argocd" {
  name             = "argocd"
  namespace        = "argocd"
  create_namespace = true
  repository       = "https://argoproj.github.io/argo-helm"
  chart            = "argo-cd"
  version          = "10.20.12"
  timeout          = 600

  values = [yamlencode({
    dex            = { enabled = false }
    notifications  = { enabled = false }
    applicationSet = { replicas = 0 }
    controller     = { resources = { requests = { cpu = "100m", memory = "256Mi" }, limits = { memory = "768Mi" } } }
    repoServer     = { resources = { requests = { cpu = "50m", memory = "96Mi" }, limits = { memory = "384Mi" } } }
    server         = { resources = { requests = { cpu = "20m", memory = "64Mi" }, limits = { memory = "256Mi" } } }
    redis          = { resources = { requests = { cpu = "20m", memory = "32Mi" }, limits = { memory = "128Mi" } } }
  })]

  depends_on = [helm_release.external_secrets]
}

# The Application is installed through a chart because kubernetes_manifest needs the CRD at plan time.
resource "helm_release" "argocd_apps" {
  name       = "argocd-apps"
  namespace  = "argocd"
  repository = "https://argoproj.github.io/argo-helm"
  chart      = "argocd-apps"
  version    = "2.0.10"

  values = [yamlencode({
    applications = {
      petclinic = {
        namespace = "argocd"
        # Deleting the Application also deletes what it created (Ingress -> ALB).
        finalizers = ["resources-finalizer.argocd.argoproj.io"]
        project    = "default"
        source = {
          repoURL        = "https://github.com/Interludeal/BB_Modernized-EKS-Architecture.git"
          targetRevision = "main"
          path           = "App/k8s"
        }
        destination = { server = "https://kubernetes.default.svc", namespace = "app" }
        syncPolicy = {
          automated   = { prune = true, selfHeal = true }
          syncOptions = ["CreateNamespace=true"]
        }
      }
    }
  })]

  depends_on = [helm_release.argocd]
}
