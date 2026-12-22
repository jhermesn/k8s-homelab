{{/* Read a dotted key ("aws.spotWorkers.enabled") from .Values. */}}
{{- define "root.lookup" -}}
{{- $cur := .root -}}
{{- range $k := splitList "." .path -}}
{{- if kindIs "map" $cur -}}{{- $cur = index $cur $k -}}{{- else -}}{{- $cur = "" -}}{{- end -}}
{{- end -}}
{{- $cur -}}
{{- end -}}

{{/* Active component: enabled, and its requires key (if any) is true. */}}
{{- define "root.active" -}}
{{- $c := .c -}}
{{- if and $c.enabled (or (not $c.requires) (eq (include "root.lookup" (dict "root" .root "path" $c.requires)) "true")) -}}true{{- end -}}
{{- end -}}

{{/* Repos an AppProject accepts: the template, the site and its components' chart repos. */}}
{{- define "root.sourceRepos" -}}
{{- $repos := list .root.template.repoURL .root.site.repoURL -}}
{{- range $c := .root.components -}}
{{- if and $c.chart (eq ($c.project | default "platform") $.project) -}}
{{- $repos = append $repos $c.chart.repo -}}
{{- end -}}
{{- end -}}
{{- toYaml (uniq $repos) -}}
{{- end -}}

{{/* IRSA role ARN for a component (created by the aws-hybrid Terraform module). */}}
{{- define "root.roleArn" -}}
arn:aws:iam::{{ .root.aws.accountId }}:role/{{ .root.cluster.name }}-{{ .name }}
{{- end -}}

{{/* Site context passed to the local config/ charts. */}}
{{- define "root.siteValues" -}}
cluster: {{ toYaml .Values.cluster | nindent 2 }}
aws: {{ toYaml .Values.aws | nindent 2 }}
grafanaCloud: {{ toYaml .Values.grafanaCloud | nindent 2 }}
privateHostnames: {{ (.Values.cloudflare | default dict).privateHostnames | default list | toJson }}
roles:
  externalSecrets: {{ include "root.roleArn" (dict "root" .Values "name" "external-secrets") }}
  clusterAutoscaler: {{ include "root.roleArn" (dict "root" .Values "name" "cluster-autoscaler") }}
  etcdBackup: {{ include "root.roleArn" (dict "root" .Values "name" "etcd-backup") }}
  volumeBackup: {{ include "root.roleArn" (dict "root" .Values "name" "volume-backup") }}
  joinTokenPublisher: {{ include "root.roleArn" (dict "root" .Values "name" "join-token-publisher") }}
components:
{{- range $name, $c := .Values.components }}
  {{ $name }}: {{ include "root.active" (dict "root" $.Values "c" $c) | eq "true" }}
{{- end }}
{{- end -}}

{{/* Namespace labels: PSA and tier (Kyverno ignores tier=platform). */}}
{{- define "root.nsLabels" -}}
{{- $lvl := .psa | default "baseline" -}}
pod-security.kubernetes.io/enforce: {{ $lvl }}
pod-security.kubernetes.io/enforce-version: latest
pod-security.kubernetes.io/warn: restricted
pod-security.kubernetes.io/warn-version: latest
pod-security.kubernetes.io/audit: restricted
pod-security.kubernetes.io/audit-version: latest
homelab.dev/tier: {{ .tier }}
{{- end -}}
