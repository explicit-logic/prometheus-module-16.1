# Module 16 -  Monitoring with Prometheus

This repository contains a demo project created as part of my **DevOps studies** in the [TechWorld with Nana – DevOps Bootcamp](https://www.techworld-with-nana.com/devops-bootcamp).

**Demo Project:** Install Prometheus Stack in Kubernetes

**Technologies used:** Prometheus, Kubernetes, Helm, AWS EKS, eksctl, Grafana, Linux

**Project Description:**

- Setup EKS cluster using eksctl
- Deploy Prometheus, Alert Manager and Grafana in cluster as part of the Prometheus Operator using Helm chart

---

### Setup EKS cluster using eksctl

Run
```sh
eksctl create cluster
```

- Default region
- Default AWS credentials
- 2 Worker Nodes


![](./images/create-cluster.png)


### Deploy Microservices Application

```sh
kubectl apply -f config-microservices.yaml
```

![](./images/deploy-app.png)

### Deploy Prometheus Stack using Helm

Docs: https://github.com/prometheus-community/helm-charts

Add prometheus repo
```sh
helm repo add prometheus-community https://prometheus-community.github.io/helm-charts
```

Create a monitoring namespace
```sh
kubectl create ns monitoring
```

Install monitoring chart

```sh
helm install monitoring prometheus-community/kube-prometheus-stack -n monitoring
```

![](images/kube-prometheus-stack.png)


```sh
kubectl get all -n monitoring
```
![](images/get-prometheus-components.png)

Configurations for different parts
```sh
kubectl get cm -n monitoring
```
![](images/config-maps.png)

Secrets

```sh
kubectl get secrets -n monitoring
```

![](images/secrets.png)

Custom resource definitions

![](images/crd.png)

```sh
# Prometheus
kubectl describe statefulset prometheus-monitoring-kube-prometheus-prometheus -n monitoring > prom.yaml

# Alert manager
kubectl describe statefulset alertmanager-monitoring-kube-prometheus-alertmanager  -n monitoring > alert.yaml

# Operator
kubectl describe deploy monitoring-kube-prometheus-operator -n monitoring > oper.yaml

# Secret
kubectl get secret -n monitoring -o yaml > secret.yaml

# to decode secret value
kubectl get secret prometheus-monitoring-kube-prometheus-prometheus -n monitoring \
  -o jsonpath='{.data.prometheus\.yaml\.gz}' | base64 -d | gunzip

# Rules Config
kubectl get cm prometheus-monitoring-kube-prometheus-prometheus-rulefiles-0 -n monitoring -o yaml > config.yaml
```

`config_out` (inside of `prom.yaml`) - Configration file, what endpoints to scrape?, Addresses of applications => expose/metrics,
`rules` (inside of `prom.yaml`) - Rules configuration file => alerting rules, etc.


### Prometheus UI

```sh
kubectl get svc -n monitoring

kubectl port-forward service/monitoring-kube-prometheus-prometheus -n monitoring 9090:9090 &
```

Navigate to `http://127.0.0.1:9090/targets` to see the monitoring objects list

![](images/prometheus-ui-targets.png)


![](images/explore-metrics.png)

Queries examples:

```promql
apiserver_request_total{job="apiserver"}
apiserver_request_total{instance="192.168.136.74:443"}
```

![](images/promql-example.png)


### Grafava

```sh
kubectl get svc -n monitoring

kubectl port-forward service/monitoring-grafana -n monitoring 8080:80 &
```

To get `admin` password

```sh
kubectl get secret -n monitoring monitoring-grafana -o jsonpath="{.data.admin-password}" | base64 --decode
```

Navigate to dashboards: `http://127.0.0.1:8080/dashboards`

![](images/grafana-dashboards.png)

Go to kubernetes cluster dashboard:

http://127.0.0.1:8080/d/efa86fd1d0c121a26444b636a3f509a8/kubernetes-compute-resources-cluster

![](images/kubernetes-cluster-dashboard.png)

### Generate load for test

Get app url:
```sh
kubectl get svc
```
![](images/app-url.png)

Create `test.sh` script and execute it:

```sh
chmod +x test.sh
./test.sh
```
Check CPU spikes
![](images/cpu-spike.png)

### Data sources

Default data sources:
Alertmanager, Prometheus

![](images/data-sources.png)
