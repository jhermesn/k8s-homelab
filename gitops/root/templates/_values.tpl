{{/*
Site values are injected as helm.valuesObject into each upstream chart.
Static defaults are in gitops/platform/<dir>/values.yaml; this file contains
only values that depend on cluster-config.yaml.
*/}}

{{- define "root.values.cilium" -}}
k8sServiceHost: {{ .Values.cluster.apiEndpoint | quote }}
cluster:
  name: {{ .Values.cluster.name }}
ipv6:
  enabled: {{ .Values.cluster.dualStack }}
{{- end -}}

{{- define "root.values.argocd" -}}
global:
  domain: argocd.{{ .Values.cluster.domain }}
{{- end -}}

{{- define "root.values.clusterAutoscaler" -}}
awsRegion: {{ .Values.aws.region }}
autoDiscovery:
  clusterName: {{ .Values.cluster.name }}
rbac:
  serviceAccount:
    annotations:
      eks.amazonaws.com/role-arn: {{ include "root.roleArn" (dict "root" .Values "name" "cluster-autoscaler") }}
# The chart sets AWS_REGION from awsRegion.
extraEnv:
  AWS_ROLE_ARN: {{ include "root.roleArn" (dict "root" .Values "name" "cluster-autoscaler") }}
{{- end -}}

{{- define "root.values.awsNodeTerminationHandler" -}}
awsRegion: {{ .Values.aws.region }}
{{- end -}}

{{- define "root.values.grafanaK8sMonitoring" -}}
{{- $g := .Values.grafanaCloud -}}
cluster:
  name: {{ .Values.cluster.name }}
destinations:
  grafana-cloud-metrics:
    type: prometheus
    url: {{ $g.metrics.url }}
    auth:
      type: basic
      usernameKey: metrics-username
      passwordKey: token
    secret:
      create: false
      name: grafana-cloud
  grafana-cloud-logs:
    type: loki
    url: {{ $g.logs.url }}
    auth:
      type: basic
      usernameKey: logs-username
      passwordKey: token
    secret:
      create: false
      name: grafana-cloud
{{- with $g.fleetManagement }}
collectorCommon:
  alloy:
    remoteConfig:
      enabled: true
      url: {{ .url }}
      auth:
        type: basic
        usernameKey: fleet-username
        passwordKey: token
      secret:
        create: false
        name: grafana-cloud
{{- end }}
{{- end -}}

{{- define "root.values.kubePrometheusStack" -}}
{{/* When Grafana Cloud is enabled, k8s-monitoring provides kube-state-metrics and
     node-exporter (both use hostPort 9100, which conflicts). */}}
nodeExporter:
  enabled: {{ not .Values.grafanaCloud.enabled }}
kubeStateMetrics:
  enabled: {{ not .Values.grafanaCloud.enabled }}
{{- end -}}

{{- define "root.values.opentelemetryCollector" -}}
{{- if .Values.grafanaCloud.enabled }}
{{- $o := .Values.grafanaCloud.otlp }}
extraEnvs:
  - name: GRAFANA_CLOUD_TOKEN
    valueFrom:
      secretKeyRef:
        name: grafana-cloud
        key: token
config:
  extensions:
    basicauth/grafana:
      client_auth:
        username: {{ $o.username | quote }}
        password: ${env:GRAFANA_CLOUD_TOKEN}
  exporters:
    otlphttp/grafana:
      endpoint: {{ $o.url }}
      auth:
        authenticator: basicauth/grafana
  service:
    extensions: [health_check, basicauth/grafana]
    pipelines:
      traces:
        exporters: [otlphttp/grafana]
      metrics:
        exporters: [otlphttp/prometheus, otlphttp/grafana]
      logs:
        exporters: [otlphttp/grafana]
{{- end }}
{{- end -}}

{{- define "root.values.backstage" -}}
backstage:
  appConfig:
    app:
      baseUrl: https://backstage.{{ .Values.cluster.domain }}
    backend:
      baseUrl: https://backstage.{{ .Values.cluster.domain }}
{{- end -}}

{{/* Dispatch to root.values.<name> when defined (Helm has no "template exists"). */}}
{{- define "root.values" -}}
{{- $known := list "cilium" "argocd" "clusterAutoscaler" "awsNodeTerminationHandler" "grafanaK8sMonitoring" "kubePrometheusStack" "opentelemetryCollector" "backstage" -}}
{{- if has .name $known -}}
{{- include (printf "root.values.%s" .name) .root -}}
{{- end -}}
{{- end -}}
