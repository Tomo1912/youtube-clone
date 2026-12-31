#!/usr/bin/env bash
# Creates the AWS infrastructure, builds and pushes the image, and deploys it to EKS.
set -euo pipefail
cd "$(dirname "$0")"

AWS_REGION=${AWS_REGION:-us-east-1}
CLUSTER_NAME=${CLUSTER_NAME:-youtube-clone-cluster}
export TF_VAR_aws_region="$AWS_REGION" TF_VAR_cluster_name="$CLUSTER_NAME"

for tool in terraform kubectl aws docker git; do
  command -v "$tool" > /dev/null || { echo "Missing tool: $tool" >&2; exit 1; }
done
docker info > /dev/null 2>&1 || { echo "Docker is not running" >&2; exit 1; }

# Uncommitted changes get their own tag, so a SHA tag always matches the commit
TAG=$(git rev-parse HEAD)
[ -z "$(git status --porcelain)" ] || TAG="$TAG-dirty-$(date +%s)"

echo "==> Planning infrastructure"
terraform -chdir=terraform init
terraform -chdir=terraform plan -out=tfplan

echo "This creates paid AWS resources (about \$0.20 per hour)."
read -r -p "Continue? (yes/no): " confirm
[ "$confirm" = "yes" ] || { echo "Cancelled."; exit 1; }

echo "==> Creating infrastructure (about 15 minutes)"
terraform -chdir=terraform apply tfplan
REPO_URL=$(terraform -chdir=terraform output -raw ecr_repository_url)
IMAGE="$REPO_URL:$TAG"

echo "==> Building and pushing $IMAGE"
aws ecr get-login-password --region "$AWS_REGION" \
  | docker login --username AWS --password-stdin "${REPO_URL%%/*}"
if aws ecr describe-images --region "$AWS_REGION" --repository-name "${REPO_URL#*/}" \
  --image-ids "imageTag=$TAG" > /dev/null 2>&1; then
  echo "Image already in ECR"
else
  # The nodes are x86, so the platform is set for builds on Apple Silicon
  docker build --platform linux/amd64 -t "$IMAGE" .
  docker push "$IMAGE"
fi

echo "==> Deploying"
aws eks update-kubeconfig --region "$AWS_REGION" --name "$CLUSTER_NAME"
kubectl wait --for=condition=Ready nodes --all --timeout=300s
sed "s|IMAGE_PLACEHOLDER|$IMAGE|" kubernetes/deployment.yaml | kubectl apply -f -
kubectl rollout status deployment/youtube-clone --timeout=300s
kubectl get pods,svc,hpa

echo "Application URL (DNS can take a few minutes):"
echo "http://$(kubectl get svc youtube-clone-service -o jsonpath='{.status.loadBalancer.ingress[0].hostname}')"
echo "Run ./destroy-eks.sh when you are done, to stop the costs."
