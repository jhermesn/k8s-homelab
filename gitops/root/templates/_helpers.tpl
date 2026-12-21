{{/* Lê uma chave pontilhada ("aws.spotWorkers.enabled") de .Values. */}}
{{- define "root.lookup" -}}
{{- $cur := .root -}}
{{- range $k := splitList "." .path -}}
{{- if kindIs "map" $cur -}}{{- $cur = index $cur $k -}}{{- else -}}{{- $cur = "" -}}{{- end -}}
{{- end -}}
{{- $cur -}}
{{- end -}}

{{/* Componente ativo: enabled e (sem requires ou requires == true). */}}
{{- define "root.active" -}}
{{- $c := .c -}}
{{- if and $c.enabled (or (not $c.requires) (eq (include "root.lookup" (dict "root" .root "path" $c.requires)) "true")) -}}true{{- end -}}
{{- end -}}

{{/* Repos que um AppProject aceita: template, site e os charts dos seus componentes. */}}
{{- define "root.sourceRepos" -}}
{{- $repos := list .root.template.repoURL .root.site.repoURL -}}
{{- range $c := .root.components -}}
{{- if and $c.chart (eq ($c.project | default "platform") $.project) -}}
{{- $repos = append $repos $c.chart.repo -}}
{{- end -}}
{{- end -}}
{{- toYaml (uniq $repos) -}}
{{- end -}}

{{/* ARN da role IRSA de um componente (criada pelo módulo terraform aws-hybrid). */}}
{{- define "root.roleArn" -}}
arn:aws:iam::{{ .root.aws.accountId }}:role/{{ .root.cluster.name }}-{{ .name }}
{{- end -}}

{{/* Contexto do site passado aos charts locais (config/). */}}
{{- define "root.siteValues" -}}
cluster: {{ toYaml .Values.cluster | nindent 2 }}
aws: {{ toYaml .Values.aws | nindent 2 }}
grafanaCloud: {{ toYaml .Values.grafanaCloud | nindent 2 }}
roles:
  externalSecrets: {{ include "root.roleArn" (dict "root" .Values "name" "external-secrets") }}
  clusterAutoscaler: {{ include "root.roleArn" (dict "root" .Values "name" "cluster-autoscaler") }}
  etcdBackup: {{ include "root.roleArn" (dict "root" .Values "name" "etcd-backup") }}
  joinTokenPublisher: {{ include "root.roleArn" (dict "root" .Values "name" "join-token-publisher") }}
components:
{{- range $name, $c := .Values.components }}
  {{ $name }}: {{ include "root.active" (dict "root" $.Values "c" $c) | eq "true" }}
{{- end }}
{{- end -}}

{{/* Labels de namespace: PSA + tier (Kyverno ignora tier=platform). */}}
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
