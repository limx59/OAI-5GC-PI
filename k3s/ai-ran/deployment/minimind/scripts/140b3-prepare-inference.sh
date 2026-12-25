#!/usr/bin/env bash

set -euo pipefail
umask 077

cd "$(git rev-parse --show-toplevel)"

test "$(git branch --show-current)" = k3s

base="$PWD/k3s/ai-ran/deployment/minimind"
state="$PWD/k3s/ai-ran/scripts/local/minimind-deployment"
target="$base/base/inference"

git check-ignore -q "$state/prepare.log"

test -d "$target"

for name in deployment.yaml service.yaml; do
    test ! -e "$target/$name"
    test ! -L "$target/$name"
done

run=$(mktemp -d "$state/inference140b3_XXXXXXXX")

echo "Run directory: $run"

trap 'rc=$?; echo "$rc" > "$run/exit.code"; echo "Worker exit: $rc | $run"' EXIT

set -o noclobber

{
    printf '\n========== Kubernetes Baseline ==========\n'

    test "$(kubectl config current-context)" = default

    test "$(kubectl --context default \
        -n minimind get minimind full1280 \
        -o jsonpath='{.status.reason}')" = ModelJobComplete

    test "$(kubectl --context default \
        -n minimind get pvc minimind-model-pvc \
        -o jsonpath='{.status.phase}')" = Bound

    test "$(kubectl --context default \
        get node p16v-wsl \
        -o jsonpath='{.metadata.labels.GPU-Node}')" = true

    test "$(kubectl --context default \
        get node p16v-wsl \
        -o jsonpath='{.status.allocatable.nvidia\.com/gpu}')" = 1

    kubectl --context default get runtimeclass nvidia

    test -z "$(kubectl --context default \
        -n minimind get deployment minimind-inference \
        --ignore-not-found -o name)"

    test -z "$(kubectl --context default \
        -n minimind get service minimind-inference \
        --ignore-not-found -o name)"

    printf '\n========== Prepare Inference Deployment ==========\n'

    cat > "$target/deployment.yaml" <<'YAML'
apiVersion: apps/v1
kind: Deployment
metadata:
  name: minimind-inference
  namespace: minimind
  labels:
    app.kubernetes.io/name: minimind
    app.kubernetes.io/component: inference
spec:
  replicas: 1
  revisionHistoryLimit: 3
  strategy:
    type: Recreate
  selector:
    matchLabels:
      app.kubernetes.io/name: minimind
      app.kubernetes.io/component: inference
  template:
    metadata:
      labels:
        app.kubernetes.io/name: minimind
        app.kubernetes.io/component: inference
    spec:
      automountServiceAccountToken: false
      enableServiceLinks: false
      runtimeClassName: nvidia
      terminationGracePeriodSeconds: 60
      nodeSelector:
        kubernetes.io/hostname: p16v-wsl
        kubernetes.io/arch: amd64
        GPU-Node: "true"
      securityContext:
        runAsNonRoot: true
        runAsUser: 2000
        runAsGroup: 0
        seccompProfile:
          type: RuntimeDefault
      containers:
        - name: inference
          image: docker.io/limx59/oai-ai-minimind-public:inference-gpu-nvidia-cu132-weightless-v1@sha256:9980c6827ddce39e8963c3471b4519478849a2426d4aaa073ae1b211defdb28b
          imagePullPolicy: IfNotPresent
          ports:
            - name: http
              containerPort: 8000
              protocol: TCP
          env:
            - name: MODEL_MANIFEST_SHA256
              value: "91de0a21c57d15a342c1b9c9127737fb7ec555ea8c832f9ae6fd519f1c82cff5"
            - name: MODEL_WEIGHT_SHA256
              value: "919751082a953870732928c1614d5313dd79c26c65febe9c4b15b6f69b3c37f2"
            - name: VLLM_API_KEY
              valueFrom:
                secretKeyRef:
                  name: minimind-inference-auth
                  key: VLLM_API_KEY
            - name: CUDA_VISIBLE_DEVICES
              value: "0"
            - name: VLLM_HOST_IP
              value: "127.0.0.1"
          securityContext:
            privileged: false
            allowPrivilegeEscalation: false
            capabilities:
              drop:
                - ALL
          resources:
            requests:
              cpu: "2"
              memory: 4Gi
              nvidia.com/gpu: "1"
            limits:
              cpu: "8"
              memory: 12Gi
              nvidia.com/gpu: "1"
          startupProbe:
            httpGet:
              path: /health
              port: http
            periodSeconds: 10
            timeoutSeconds: 5
            failureThreshold: 180
          readinessProbe:
            httpGet:
              path: /health
              port: http
            periodSeconds: 10
            timeoutSeconds: 5
            failureThreshold: 3
          livenessProbe:
            httpGet:
              path: /health
              port: http
            periodSeconds: 30
            timeoutSeconds: 5
            failureThreshold: 5
          volumeMounts:
            - name: model-storage
              mountPath: /model
              readOnly: true
            - name: shared-memory
              mountPath: /dev/shm
            - name: runtime-cache
              mountPath: /tmp
      volumes:
        - name: model-storage
          persistentVolumeClaim:
            claimName: minimind-model-pvc
            readOnly: true
        - name: shared-memory
          emptyDir:
            medium: Memory
            sizeLimit: 1Gi
        - name: runtime-cache
          emptyDir:
            sizeLimit: 8Gi
YAML

    printf '\n========== Prepare Inference Service ==========\n'

    cat > "$target/service.yaml" <<'YAML'
apiVersion: v1
kind: Service
metadata:
  name: minimind-inference
  namespace: minimind
  labels:
    app.kubernetes.io/name: minimind
    app.kubernetes.io/component: inference
spec:
  type: ClusterIP
  selector:
    app.kubernetes.io/name: minimind
    app.kubernetes.io/component: inference
  ports:
    - name: http
      port: 8000
      targetPort: http
      protocol: TCP
YAML

    printf '\n========== Client Dry Run ==========\n'

    kubectl --context default create \
        --dry-run=client \
        -f "$target/deployment.yaml" \
        -f "$target/service.yaml" \
        -o name

    printf '\n========== Server Dry Run ==========\n'

    kubectl --context default create \
        --dry-run=server \
        -f "$target/deployment.yaml" \
        -f "$target/service.yaml" \
        -o name

    printf '\n========== Save Template Checksums ==========\n'

    sha256sum \
        "$target/deployment.yaml" \
        "$target/service.yaml" |
        tee "$run/source.SHA256SUMS"

    sha256sum --strict -c "$run/source.SHA256SUMS"

    printf '\n========== Verify No Live Resources Created ==========\n'

    test -z "$(kubectl --context default \
        -n minimind get deployment minimind-inference \
        --ignore-not-found -o name)"

    test -z "$(kubectl --context default \
        -n minimind get service minimind-inference \
        --ignore-not-found -o name)"

    printf '\n========== Final Status ==========\n'

    echo "STEP 140b.3 INFERENCE TEMPLATE PREPARATION PASS"
    echo "Deployment template created: YES"
    echo "Service template created: YES"
    echo "Client dry run: PASS"
    echo "Server dry run: PASS"
    echo "Kubernetes resources created: NO"
    echo "API credentials created: NO"
    echo "Images pulled: NO"
    echo "GPU requested: NO"
    echo "Model files modified: NO"
    echo "Host users created: NO"
    echo "T14p resources modified: NO"
    echo "Git commit performed: NO"
    echo "Git push performed: NO"

} 2>&1 | tee "$run/prepare.log"

(
    cd "$run"
    sha256sum prepare.log source.SHA256SUMS > SHA256SUMS
    sha256sum --strict -c SHA256SUMS
)
