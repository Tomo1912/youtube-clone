#!/usr/bin/env bash
# Deploys IMAGE to the current Kubernetes cluster and checks two things:
#   1. A rolling update does not drop a single request.
#   2. The HorizontalPodAutoscaler adds pods under load.
# Meant for a temporary kind cluster, not for a shared one.
set -euo pipefail
cd "$(dirname "$0")/.."

: "${IMAGE:?Set IMAGE to the image to deploy}"
METRICS_SERVER_VERSION=v0.9.2
SUMMARY=${GITHUB_STEP_SUMMARY:-/dev/null}

ready_pods() {
  local n
  n=$(kubectl get deployment youtube-clone -o jsonpath='{.status.readyReplicas}')
  echo "${n:-0}"
}

# start_load NAME DURATION WORKERS DELAY_MS
start_load() {
  kubectl apply -f - <<YAML
apiVersion: batch/v1
kind: Job
metadata:
  name: $1
spec:
  backoffLimit: 0
  template:
    spec:
      restartPolicy: Never
      containers:
      - name: load
        image: $IMAGE
        command: ["node", "/scripts/load.js"]
        env:
        - {name: TARGET, value: "http://youtube-clone-service/api/videos"}
        - {name: DURATION, value: "$2"}
        - {name: WORKERS, value: "$3"}
        - {name: DELAY_MS, value: "$4"}
        volumeMounts:
        - {name: scripts, mountPath: /scripts}
      volumes:
      - name: scripts
        configMap: {name: load-script}
YAML
  kubectl wait --for=condition=Ready pod -l "job-name=$1" --timeout=60s
}

echo "==> Installing Metrics Server"
kubectl apply -f "https://github.com/kubernetes-sigs/metrics-server/releases/download/$METRICS_SERVER_VERSION/components.yaml"
# kind nodes use self-signed kubelet certificates
kubectl patch deployment metrics-server -n kube-system --type=json \
  -p '[{"op":"add","path":"/spec/template/spec/containers/0/args/-","value":"--kubelet-insecure-tls"}]'
kubectl rollout status deployment/metrics-server -n kube-system --timeout=180s

echo "==> Deploying $IMAGE"
sed "s|IMAGE_PLACEHOLDER|$IMAGE|" kubernetes/deployment.yaml | kubectl apply -f -
kubectl rollout status deployment/youtube-clone --timeout=180s
kubectl create configmap load-script --from-file=scripts/load.js

echo "==> Test 1: rolling update without failed requests"
start_load rollout-probe 90 4 20
kubectl rollout restart deployment/youtube-clone
kubectl rollout status deployment/youtube-clone --timeout=80s
if [ "$(kubectl get job rollout-probe -o jsonpath='{.status.active}')" != "1" ]; then
  echo "The probe ended before the rollout did, so the test proves nothing" >&2
  kubectl logs job/rollout-probe
  exit 1
fi
until [ -n "$(kubectl get job rollout-probe -o jsonpath='{.status.conditions[*].type}')" ]; do sleep 2; done
rollout_result=$(kubectl logs job/rollout-probe)
echo "$rollout_result"
kubectl wait --for=condition=Complete job/rollout-probe --timeout=5s

echo "==> Test 2: autoscaling under load"
before=$(ready_pods)
start_load autoscale-load 300 40 0
started=$SECONDS
until [ "$(ready_pods)" -ge $((before + 2)) ]; do
  if [ $((SECONDS - started)) -gt 240 ]; then
    echo "The autoscaler did not add pods in time" >&2
    kubectl describe hpa youtube-clone-hpa
    exit 1
  fi
  kubectl get hpa youtube-clone-hpa --no-headers
  sleep 10
done
after=$(ready_pods)
took=$((SECONDS - started))
kubectl get hpa youtube-clone-hpa
kubectl get pods -o wide -l app=youtube-clone
kubectl delete job autoscale-load --wait=false

{
  echo "### Deployment tests"
  echo "| Test | Result |"
  echo "|---|---|"
  echo "| Rolling update under traffic | \`$rollout_result\` |"
  echo "| Autoscaling under load | $before to $after ready pods in $took s |"
} | tee -a "$SUMMARY"
