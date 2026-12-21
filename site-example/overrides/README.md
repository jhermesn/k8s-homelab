# overrides/

Override component values **without forking the template**: `overrides/<dir>.yaml`
is the last valueFile for the component's Application (`<dir>` is the Application name,
for example, `cilium` or `kube-prometheus-stack`). Missing files are ignored.

Example `overrides/kube-prometheus-stack.yaml`:

```yaml
prometheus:
  prometheusSpec:
    retention: 7d
```
