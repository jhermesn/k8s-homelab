# overrides/

Ajustes de values por componente **sem fork do template**: `overrides/<dir>.yaml`
é o último valueFile do Application do componente (o `<dir>` é o nome do Application,
ex.: `cilium`, `kube-prometheus-stack`). Arquivo ausente é ignorado.

Exemplo `overrides/kube-prometheus-stack.yaml`:

```yaml
prometheus:
  prometheusSpec:
    retention: 7d
```
