# Root Terraform Configuration - YouTube Clone EKS Infrastructure
# This configuration uses modular architecture for better maintainability

terraform {
  required_version = ">= 1.7" # mocked providers in tests

  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 6.0"
    }
  }
}

provider "aws" {
  region = var.aws_region
}

# ============================================================================
# VPC Module - Network infrastructure
# ============================================================================
module "vpc" {
  source = "./modules/vpc"

  cluster_name = var.cluster_name
  vpc_cidr     = var.vpc_cidr
}

# ============================================================================
# IAM Module - Roles and policies
# ============================================================================
module "iam" {
  source = "./modules/iam"

  cluster_name = var.cluster_name
}

# ============================================================================
# EKS Module - Kubernetes cluster
# ============================================================================
module "eks" {
  source = "./modules/eks"

  cluster_name        = var.cluster_name
  kubernetes_version  = var.kubernetes_version
  vpc_id              = module.vpc.vpc_id
  subnet_ids          = module.vpc.public_subnet_ids
  cluster_role_arn    = module.iam.cluster_role_arn
  node_group_role_arn = module.iam.node_group_role_arn
  node_instance_types = var.node_instance_types
  desired_capacity    = var.desired_capacity
  min_capacity        = var.min_capacity
  max_capacity        = var.max_capacity

  depends_on = [module.vpc, module.iam]
}

# ============================================================================
# ECR - Container image repository
# ============================================================================
resource "aws_ecr_repository" "app" {
  name                 = var.ecr_repository_name
  image_tag_mutability = "IMMUTABLE" # a commit SHA always points to the same image
  force_delete         = true        # demo project: let `terraform destroy` remove images too

  image_scanning_configuration {
    scan_on_push = true
  }
}
