# Install Prometheus Stack in Kubernetes

**Technologies used:** Prometheus, Kubernetes, Helm, AWS EKS, eksctl, Grafana, Linux

**Project Description:**

- Setup EKS cluster using eksctl
- Deploy Prometheus, Alert Manager and Grafana in cluster as part of the Prometheus Operator using Helm chart

---

## Prerequisites

Before starting, make sure the following tools are installed and configured locally:

- **AWS CLI** — configured with valid credentials (`aws configure`)
- **eksctl** — CLI for creating and managing EKS clusters
- **kubectl** — Kubernetes command-line client
- **Helm** — package manager for Kubernetes

## Setup EKS Cluster Using eksctl

Create the cluster with default settings:

```sh
eksctl create cluster
```

Running the command without any flags provisions a cluster with sensible defaults:

- **Region**: taken from the default AWS profile
- **Credentials**: default AWS credentials chain
- **Node group**: 2 worker nodes (`m5.large` by default)
- **Networking**: a dedicated VPC with public and private subnets

Under the hood, `eksctl` creates two CloudFormation stacks — one for the cluster control plane and one for the node group. Provisioning takes ~15–20 minutes. When it finishes, `eksctl` automatically updates the local `kubeconfig`, so `kubectl` is immediately pointed at the new cluster:

```sh
kubectl get nodes
```

![Creating the EKS cluster with eksctl](./images/create-cluster.png)

## Deploy Microservices Application

Deploy the [Online Boutique](https://github.com/GoogleCloudPlatform/microservices-demo) demo application — a set of ~10 microservices (frontend, cart, checkout, payment, etc.) that will serve as the workload to monitor:

```sh
kubectl apply -f config-microservices.yaml
```

The manifest creates a `Deployment` and a `Service` for each microservice in the `default` namespace. Verify all pods are running:

```sh
kubectl get pods
```

![Deploying the microservices application](./images/deploy-app.png)

## Deploy Prometheus Stack Using Helm

Docs: https://github.com/prometheus-community/helm-charts

The [kube-prometheus-stack](https://github.com/prometheus-community/helm-charts/tree/main/charts/kube-prometheus-stack) chart installs a complete, pre-configured monitoring stack:

| Component | Purpose |
|---|---|
| **Prometheus Operator** | Manages Prometheus/Alertmanager instances via custom resources |
| **Prometheus** | Scrapes and stores metrics (time-series database) |
| **Alertmanager** | Deduplicates, groups and routes alerts to receivers (email, Slack, ...) |
| **Grafana** | Visualization layer with a set of pre-built Kubernetes dashboards |
| **node-exporter** | DaemonSet that exposes host-level metrics (CPU, memory, disk) from every worker node |
| **kube-state-metrics** | Exposes cluster-state metrics (deployments, pods, resource requests, ...) |

Add the Prometheus community Helm repository:

```sh
helm repo add prometheus-community https://prometheus-community.github.io/helm-charts
helm repo update
```

Create a dedicated namespace to keep monitoring components separate from application workloads:

```sh
kubectl create ns monitoring
```

Install the chart into the `monitoring` namespace with the release name `monitoring`:

```sh
helm install monitoring prometheus-community/kube-prometheus-stack -n monitoring
```

![Installing kube-prometheus-stack with Helm](./images/kube-prometheus-stack.png)

### Verify the Installation

List everything the chart created:

```sh
kubectl get all -n monitoring
```

![Prometheus stack components](./images/get-prometheus-components.png)

Note the different workload types used by the stack:

- **StatefulSets** — Prometheus and Alertmanager (created and managed by the Operator, not directly by Helm)
- **Deployments** — Prometheus Operator, Grafana, kube-state-metrics
- **DaemonSet** — node-exporter (one pod per worker node, so metrics are collected from every node)

ConfigMaps hold the configuration for the different parts of the stack (Grafana dashboards, Prometheus rule files, etc.):

```sh
kubectl get cm -n monitoring
```

![ConfigMaps in the monitoring namespace](./images/config-maps.png)

Secrets hold sensitive data — Grafana credentials, TLS certificates and the Prometheus/Alertmanager configuration files:

```sh
kubectl get secrets -n monitoring
```

![Secrets in the monitoring namespace](./images/secrets.png)

The chart also installs **Custom Resource Definitions (CRDs)** — extensions of the Kubernetes API such as `Prometheus`, `Alertmanager`, `ServiceMonitor` and `PrometheusRule`. The Operator watches these resources and translates them into the actual running configuration, so the stack can be managed declaratively with `kubectl`:

```sh
kubectl get crd -n monitoring
```

![Custom resource definitions](./images/crd.png)

### Inspect the Stack Components

To understand how the components are wired together, export their definitions and look inside:

```sh
# Prometheus StatefulSet
kubectl describe statefulset prometheus-monitoring-kube-prometheus-prometheus -n monitoring > prom.yaml

# Alertmanager StatefulSet
kubectl describe statefulset alertmanager-monitoring-kube-prometheus-alertmanager -n monitoring > alert.yaml

# Prometheus Operator Deployment
kubectl describe deploy monitoring-kube-prometheus-operator -n monitoring > oper.yaml

# All secrets
kubectl get secret -n monitoring -o yaml > secret.yaml

# Decode the actual Prometheus configuration (stored gzipped inside a secret)
kubectl get secret prometheus-monitoring-kube-prometheus-prometheus -n monitoring \
  -o jsonpath='{.data.prometheus\.yaml\.gz}' | base64 -d | gunzip

# Alerting/recording rules mounted into Prometheus
kubectl get cm prometheus-monitoring-kube-prometheus-prometheus-rulefiles-0 -n monitoring -o yaml > config.yaml
```

Key findings inside `prom.yaml`:

- **`config_out` mount** — the rendered Prometheus configuration file: which endpoints to scrape and the addresses of the applications exposing `/metrics`
- **`rulefiles` mounts** — ConfigMaps with the alerting and recording rules
- **`config-reloader` sidecar** — watches the config and rule files and hot-reloads Prometheus whenever they change, so no manual restart is needed after a configuration update

This is the main benefit of the Operator pattern: you never edit these files by hand — you create/update custom resources (e.g. a `ServiceMonitor` to scrape a new application), and the Operator regenerates the configuration automatically.

## Prometheus UI

Find the Prometheus service and forward its port to localhost (the `&` runs the port-forward in the background):

```sh
kubectl get svc -n monitoring

kubectl port-forward service/monitoring-kube-prometheus-prometheus -n monitoring 9090:9090 &
```

Navigate to `http://127.0.0.1:9090/targets` to see all scrape targets — the Kubernetes components and exporters Prometheus is currently monitoring (API server, kubelets, node-exporter, kube-state-metrics, etc.):

![Prometheus UI — targets list](./images/prometheus-ui-targets.png)

The metrics explorer shows every metric currently available for querying:

![Exploring available metrics](./images/explore-metrics.png)

Example PromQL queries — total number of requests to the Kubernetes API server, filtered by label:

```promql
# All API server requests, filtered by the "job" label
apiserver_request_total{job="apiserver"}

# Requests handled by one specific API server instance
apiserver_request_total{instance="192.168.136.74:443"}
```

![PromQL query example](./images/promql-example.png)

## Grafana

Forward the Grafana service port (the service listens on port 80, mapped here to local port 8080):

```sh
kubectl get svc -n monitoring

kubectl port-forward service/monitoring-grafana -n monitoring 8080:80 &
```

Log in with username `admin`. The password is auto-generated by the chart and stored in a secret:

```sh
kubectl get secret -n monitoring monitoring-grafana -o jsonpath="{.data.admin-password}" | base64 --decode
```

Navigate to `http://127.0.0.1:8080/dashboards` — the chart ships with a full set of pre-built dashboards for cluster, node, pod and workload-level metrics:

![Grafana dashboards list](./images/grafana-dashboards.png)

Open the **Kubernetes / Compute Resources / Cluster** dashboard to see CPU and memory usage across the whole cluster, broken down by namespace and pod:

http://127.0.0.1:8080/d/efa86fd1d0c121a26444b636a3f509a8/kubernetes-compute-resources-cluster

![Kubernetes cluster resources dashboard](./images/kubernetes-cluster-dashboard.png)

## Generate Load for Testing

To see the monitoring stack react to real traffic, generate load against the application. Get the external URL of the frontend service (the `LoadBalancer` DNS name):

```sh
kubectl get svc
```

![Application external URL](./images/app-url.png)

Create a `test.sh` script that curls the frontend in a loop:

```sh
for i in $(seq 1 10000)
do
  curl <app-loadbalancer-url> > test.txt
done
```

Make it executable and run it:

```sh
chmod +x test.sh
./test.sh
```

While the script is running, watch the Grafana dashboards — the CPU usage of the frontend pods spikes visibly:

![CPU spike under load](./images/cpu-spike.png)

## Data Sources

Grafana comes pre-configured with two data sources, so the dashboards work out of the box with no manual setup:

- **Prometheus** — the default source for all metric dashboards
- **Alertmanager** — for viewing and managing alerts

![Grafana data sources](./images/data-sources.png)

## Cleanup

EKS clusters incur costs while running (control plane + EC2 worker nodes + load balancers). When done, tear everything down:

```sh
# Delete the app first so its LoadBalancer is removed cleanly
kubectl delete -f config-microservices.yaml

# Uninstall the monitoring stack
helm uninstall monitoring -n monitoring

# Delete the cluster (removes both CloudFormation stacks)
eksctl delete cluster
```

---
Reference: https://www.techworld-with-nana.com/devops-bootcamp
