# Lightpanda Browser Helm Chart

A Helm chart to deploy [Lightpanda Browser](https://lightpanda.io) — an
AI-native, headless browser written in Zig — on Kubernetes, either as a
CDP/WebDriver Bidi server for web automation and scraping with Puppeteer,
Playwright, or any CDP-compatible client, or as an MCP (Model Context
Protocol) HTTP server for MCP clients such as Open WebUI.

- **Upstream project:** https://github.com/lightpanda-io/browser

## Introduction

By default this chart deploys Lightpanda's `serve` mode, which exposes a
CDP (Chrome DevTools Protocol) and/or WebDriver Bidi endpoint over a
WebSocket connection. Set `server.mode: mcp` to run the `mcp` subcommand
instead, which serves JSON-RPC over HTTP on `POST /mcp` (no CDP listener in
that process). Both modes keep the same production-ready defaults: a
restricted security context, liveness/readiness/startup probes, optional
autoscaling, `PodDisruptionBudget`, `NetworkPolicy`, and Prometheus
monitoring support (serve only).

## Prerequisites

- Kubernetes 1.23+
- Helm 3.8+
- (Optional) [Prometheus Operator](https://github.com/prometheus-operator/prometheus-operator)
  CRDs installed, if you enable `metrics.serviceMonitor.enabled`
- (Optional) An Ingress controller (e.g. ingress-nginx), if you enable `ingress.enabled`

## Installing the chart

From the published Helm repository (see the [repository root README](../../README.md)
for one-time setup):

```console
helm repo add lightpanda-charts https://laghoule.github.io/lightpanda_browser/
helm repo update
helm install my-lightpanda lightpanda-charts/lightpanda
```

Or directly from a local checkout of this repository:

```console
helm install my-lightpanda ./charts/lightpanda
```

Both commands deploy Lightpanda on the Kubernetes cluster with the default
configuration. See [Configuration](#configuration) below for the parameters
that can be configured during installation.

## Uninstalling the chart

```console
helm uninstall my-lightpanda
```

## Values validation

This chart ships a [`values.schema.json`](./values.schema.json). Helm
automatically validates your overrides against it on `install`, `upgrade`,
`template`, and `lint`, catching mistakes early (wrong types, invalid enum
values such as an unsupported `service.type`, out-of-range ports, etc.).

```console
helm lint ./charts/lightpanda
helm template ./charts/lightpanda --set service.type=Bogus
# Error: values don't meet the specifications of the schema(s)...
```

## Connecting to the browser

Once deployed, port-forward the service and point your CDP client at it:

```console
kubectl port-forward svc/my-lightpanda-lightpanda 9222:9222
```

```js
import puppeteer from 'puppeteer-core';

const browser = await puppeteer.connect({
  browserWSEndpoint: 'ws://127.0.0.1:9222',
});
```

See the [Notes](#post-install-notes) printed after `helm install` for
connection instructions tailored to your `service.type`/`ingress` settings.
With `server.mode: mcp`, point the client at `http://<service>:<port>/mcp`
instead (JSON-RPC over `POST`, with the `Mcp-Session-Id` header returned by
`initialize`).

## Configuration

The following table lists the main configurable parameters and their
defaults. See [`values.yaml`](./values.yaml) for the full, authoritative
list and inline comments.

### Global / deployment

| Parameter | Description | Default |
| --- | --- | --- |
| `replicaCount` | Number of pod replicas (ignored if `autoscaling.enabled`) | `1` |
| `image.repository` | Container image repository | `lightpanda/browser` |
| `image.tag` | Image tag (defaults to `.Chart.AppVersion` if empty) | `"1.0.12"` |
| `image.digest` | Image digest, takes precedence over `tag` if set | `""` |
| `image.pullPolicy` | Image pull policy | `IfNotPresent` |
| `imagePullSecrets` | Image pull secrets | `[]` |
| `nameOverride` | Override the chart name | `""` |
| `fullnameOverride` | Override the full release name | `""` |

### Server (`lightpanda serve` / `lightpanda mcp`)

| Parameter | Description | Default |
| --- | --- | --- |
| `server.mode` | Subcommand to run: `serve` (CDP/WebDriver) or `mcp` (MCP over HTTP). The default is unchanged from previous chart versions | `serve` |
| `server.host` | Bind address inside the container. In MCP mode, the upstream default is loopback, so keep this all-interfaces value to make the server reachable from another pod | `0.0.0.0` |
| `server.port` | CDP/WebDriver listening port (serve) or MCP HTTP port (mcp) | `9222` |
| `server.protocols` | Protocols to enable: `cdp` and/or `webdriver` (serve only; not passed in mcp mode) | `[cdp]` |
| `server.advertiseHost` | Host advertised to clients behind a proxy/ingress (serve only) | `""` |
| `server.unixSocket` | Listen on a Unix domain socket (`--unix-socket`, absolute path without `:`) instead of TCP. Mutually exclusive with `host`/`port`/`advertiseHost`: the container port, Service and probes are omitted, and `ingress`, `httpRoute` and `metrics.serviceMonitor` cannot be enabled. Not supported with `server.mode=mcp` | `""` |
| `server.remoteAllowOrigins` | Origins allowed to open CDP connections that send an `Origin` header (`--remote-allow-origins`); rejected by default (serve only) | `[]` |
| `server.cdpAllowTimezoneOverride` | Allow CDP `Emulation.setTimezoneOverride` to change the process-wide time zone (`--cdp-allow-timezone-override`). Off by default: the override affects every connection, not only the one that asked; without the flag the command is ignored with a warning (serve only) | `false` |
| `server.maxConnections` | Max concurrent CDP connections (serve only) | `16` |
| `server.maxPendingConnections` | Max pending CDP connections (serve only) | `128` |
| `server.maxMessageSize` | Max CDP message size, in bytes (serve only) | `1048576` |
| `server.maxHttpMessageSize` | Max HTTP message size, in bytes (serve only) | `4096` |
| `server.httpSessionTimeout` | HTTP session timeout, in seconds (`0` disables it). In MCP mode this closes an idle MCP session; a later request gets `404` and the client starts a new session | `60` |

> **Note:** In `serve` mode the bundled
> `livenessProbe`/`readinessProbe`/`startupProbe` use an HTTP
> `GET /json/version` on the `cdp` port, which requires `cdp` to be present
> in `server.protocols`. Probes are automatically omitted from the rendered
> manifests if you only enable `webdriver`; provide your own probes via a
> values override in that case if needed. In `mcp` mode, all three probes are
> rendered as a `tcpSocket` check on the `mcp` port instead, because the MCP
> server answers `405` to every `GET` regardless of the route (so an HTTP
> probe could never pass).

### MCP server (`lightpanda mcp`)

MCP mode exposes JSON-RPC 2.0 over HTTP: clients `POST /mcp`, with a
`Mcp-Session-Id` header returned by `initialize`. There is no CDP/WebDriver
listener and no `/metrics` endpoint in this mode. Since Lightpanda 1.0.9,
tool failures — including invalid arguments, and `goto` landing on a 4xx/5xx
page (`http_error`) or a bot challenge (`blocked`) — are returned as
`isError` tool results with a stable code in `_meta["io.lightpanda/errorCode"]`
rather than as JSON-RPC errors. Since Lightpanda 1.0.10, agent tools no
longer leak `LP_*` values: the env tool answers `Set.` or `Not set.` instead
of the value, and tool output that echoes an argument puts the `$LP_*`
placeholder back in place of the substituted value. Since Lightpanda 1.0.11,
`getCookies` answers in JSON (the format `setCookies` accepts), the new
`setCookies` tool adds cookies to the session including HttpOnly ones (a
value may be a `$LP_*` placeholder), `extract` accepts `url`/`timeout`, and
`goto` resolves relative URLs against the current page. Since Lightpanda
1.0.12, `getClipboard` reads what the page copied, `goto` accepts a
`waitSelector` and returns as soon as the element exists, `detectForms`
output is capped at 64KB by default (`maxBytes` raises it, and truncation is
reported in `_meta` as `io.lightpanda/truncated`), and `goto`/`markdown`
omit the page's WebMCP tools when `callPageTool` is disabled.

| Parameter | Description | Default |
| --- | --- | --- |
| `mcp.tools` | Tools exposed by the server (`--tools`, repeatable). Accepts a comma-separated string (`goto,markdown,tree`) or a YAML list. Empty exposes every upstream tool; an unknown name makes Lightpanda exit at startup. Common config keys (log, network, robots, timeouts, cache, V8, ...) remain honoured | `[]` |

### Browser configuration

| Parameter | Description | Default |
| --- | --- | --- |
| `config.logLevel` | Log level: `debug`, `info`, `warn`, `error`, `fatal` | `info` |
| `config.logFormat` | Log format: `logfmt`, `json`, `pretty` | `logfmt` |
| `config.obeyRobots` | Respect `robots.txt` | `true` |
| `config.blockPrivateNetworks` | Block requests to private/internal networks (`--block-private-networks`). Off by default, since scraping an intranet is a legitimate use; turn it on when the URLs reaching the browser are not under your control, so it can't be pointed at cluster-internal services, RFC1918 ranges or the cloud metadata endpoint | `false` |
| `config.cors` | Enforce CORS checks on cross-origin fetch/XHR (`false` passes `--disable-features cors`) | `true` |
| `config.corsStoreEntryLimit` | Max entries in the CORS store (`0` = engine default) | `1000` |
| `config.experimentalFeatures` | Experimental upstream features (`--experimental-features`, e.g. `animation`, `serviceworker`, `privatecache`, `webgl`, `sharedbrowser`). `privatecache` makes the HTTP cache (requires `config.httpCacheDir`) act as a private cache: it also stores responses with `Set-Cookie` (header stripped), `Cache-Control: private`, and responses to requests with `Authorization`; `sharedbrowser` (serve only) makes every CDP connection join one shared browser instead of getting its own, and closing the first connection closes the others; `webgl` returns a no-op WebGL context instead of `null` so renderers without a fallback start; `computedstyle` is obsolete since 1.0.10 — `getComputedStyle` reads every property from the style sheets (inheritance, `var()`) by default and the flag is ignored; see the upstream caveat below | `[]` |
| `config.cookieJar` | Cookie jar file (`--cookie-jar`), saved when a connection closes; mount a volume to persist it | `""` |
| `config.loadResources` | Sub-resources to load: `image`, `iframe`, `worker`, `stylesheet`, `beacon`, `media`, `none` (the list replaces the upstream default; `media` requests `<audio>`/`<video>` sources, for their status and duration) | `[]` |
| `config.watchdogMs` | Watchdog timeout, in milliseconds | `30000` |
| `config.httpTimeout` | HTTP request timeout, in milliseconds | `15000` |
| `config.httpConnectTimeout` | HTTP connect timeout, in milliseconds | `8000` |
| `config.httpMaxConcurrent` | Max concurrent outbound HTTP requests (`0` = upstream default: 8 × `server.maxConnections`, clamped to 40–256) | `0` |
| `config.httpCacheDir` | HTTP cache directory (`--http-cache-dir`); empty disables caching. Mount a writable volume to persist it | `""` |
| `config.httpCacheEntryLimit` | Max entries in the HTTP cache (`0` = no limit) | `1000` |
| `config.httpCurves` | TLS key exchange groups, colon-separated (e.g. `X25519MLKEM768:X25519:P-256`); empty = engine default | `""` |
| `config.httpDebug` | Enable libcurl verbose output (`--http-debug`) | `false` |
| `config.renderFonts` | Extra font files for characters missing from the bundled fonts, e.g. CJK (mount them via `extraVolumes`) | `[]` |
| `config.timezone` | Timezone reported to pages | `UTC` |
| `config.locale` | Locale reported to pages | `en-US` |
| `config.userAgent` | Override the default User-Agent | `""` |
| `config.userAgentSuffix` | Suffix appended to the default User-Agent | `""` |
| `config.v8GcRequestMinMb` | Fixed floor for V8 GC hints, in MiB (`--v8-gc-request-min-mb`, `0` = engine default) | `0` |
| `config.v8GcHintFloorMb` | Deprecated alias of `config.v8GcRequestMinMb` — the flag was renamed from `--v8-gc-hint-floor-mb` in Lightpanda 1.0.5. Honored only while `config.v8GcRequestMinMb` is `0`, and always passed under the new flag name | `0` |
| `config.v8GcAutoMinMb` | Heap size below which V8 doesn't start a full GC on its own, in MiB (`--v8-gc-auto-min-mb`, `0` = upstream default) | `0` |
| `config.v8MaxHeapMb` | V8 max heap size, in MB (`0` = engine default) | `0` |
| `config.v8MaglevInvocationCount` | Roughly the number of calls after which V8 compiles a function with Maglev (`--v8-maglev-invocation-count`, 1–16000). Lower values compile sooner at the cost of more CPU; `0` = upstream default (`2000`) | `0` |
| `config.blockUrls` | URL patterns to block | `[]` |
| `config.blockCidrs` | CIDR ranges to block | `[]` |
| `config.adblockLists` | Adblock list URLs/paths to load | `[]` |
| `config.proxy.enabled` | Route outbound traffic through an HTTP proxy | `false` |
| `config.proxy.httpProxy` | Proxy URL | `""` |
| `config.proxy.proxyBearerToken` | Bearer token for the proxy, rendered as a plain env var `value` — readable by anyone who can read the Deployment. Prefer `config.proxy.existingSecret` for a real credential | `""` |
| `config.proxy.existingSecret` | Existing Secret name holding the proxy bearer token | `""` |
| `config.proxy.existingSecretKey` | Key within `existingSecret` (default `token`) | `""` |

### Environment, extra args/env

| Parameter | Description | Default |
| --- | --- | --- |
| `env.disableTelemetry` | Set `LIGHTPANDA_DISABLE_TELEMETRY=true` | `true` |
| `env.disableCoreDump` | Set `LIGHTPANDA_DISABLE_CORE_DUMP=true` | `true` |
| `extraArgs` | Extra CLI arguments appended to the container command | `[]` |
| `extraEnv` | Extra environment variables (list of `name`/`value(From)`) | `[]` |
| `extraEnvFrom` | Extra `envFrom` sources (ConfigMaps/Secrets) | `[]` |
| `extraVolumes` | Extra pod volumes | `[]` |
| `extraVolumeMounts` | Extra container volume mounts | `[]` |

### Security

| Parameter | Description | Default |
| --- | --- | --- |
| `podSecurityContext` | Pod-level `securityContext` | non-root, uid/gid `1000` |
| `securityContext` | Container-level `securityContext` | read-only rootfs, all capabilities dropped |
| `tmpVolume.enabled` | Mount an `emptyDir` at `/tmp` (required since the root filesystem is read-only) | `true` |
| `tmpVolume.sizeLimit` | Optional size limit for the `/tmp` `emptyDir` | `""` (unbounded) |
| `serviceAccount.create` | Create a dedicated `ServiceAccount` | `true` |
| `serviceAccount.automount` | Mount the ServiceAccount token in the pod. The chart itself needs no Kubernetes API access, so this is off by default | `false` |
| `serviceAccount.name` | Existing/override `ServiceAccount` name | `""` |
| `networkPolicy.enabled` | Create a `NetworkPolicy` | `false` |
| `networkPolicy.ingress` | Ingress rules (defaults to allow-all from any source on the server port) | `[]` |
| `networkPolicy.egress` | Egress rules (defaults to allow-all — the browser needs outbound internet access) | `[]` |

Two security-relevant defaults are deliberately the permissive one, because
the restricted choice breaks legitimate uses:

- The ServiceAccount token is **not** mounted (`serviceAccount.automount:
  false`): nothing in the chart calls the API server. Set it to `true` if a
  sidecar or a script in the pod needs the API.
- Requests to private/internal networks are **allowed**
  (`config.blockPrivateNetworks: false`), since scraping an intranet is a
  valid use. When the URLs are not under your control, turn it on, and/or add
  `config.blockCidrs`; otherwise the browser can reach cluster-internal
  services and cloud metadata endpoints.

Also prefer `config.proxy.existingSecret` over
`config.proxy.proxyBearerToken`: the latter is rendered as a plain env var
value, visible to anyone who can read the Deployment.

### Networking

| Parameter | Description | Default |
| --- | --- | --- |
| `service.type` | Kubernetes Service type | `ClusterIP` |
| `service.port` | Service port, targeting the active mode's port (`cdp` in serve, `mcp` in mcp) | `9222` |
| `service.nodePort` | Fixed `NodePort` (only used when `service.type=NodePort`) | `null` |
| `service.annotations` | Extra Service annotations | `{}` |
| `service.extraPorts` | Additional Service ports (`name`, `port`, `targetPort`, optional `protocol`), published alongside the main port | `[]` |
| `ingress.enabled` | Create an `Ingress` | `false` |
| `ingress.className` | `IngressClass` name | `""` |
| `ingress.hosts` | Ingress hosts/paths | see `values.yaml` |
| `ingress.tls` | Ingress TLS configuration | `[]` |

> CDP/WebDriver are long-lived WebSocket connections. No `ingress.annotations`
> are set by default, since the required tuning is provider-specific — see
> [Ingress & WebSockets](#ingress--websockets) below.

### Scaling & availability

| Parameter | Description | Default |
| --- | --- | --- |
| `resources` | Container resource requests/limits | `100m`/`128Mi` requests, `1000m`/`512Mi` limits |
| `autoscaling.enabled` | Create a `HorizontalPodAutoscaler` | `false` |
| `autoscaling.minReplicas` / `maxReplicas` | HPA replica bounds | `1` / `5` |
| `autoscaling.targetCPUUtilizationPercentage` | Target CPU utilization | `80` |
| `autoscaling.targetMemoryUtilizationPercentage` | Target memory utilization | `80` |
| `podDisruptionBudget.enabled` | Create a `PodDisruptionBudget` | `false` |
| `podDisruptionBudget.minAvailable` | Minimum available pods | `1` |
| `nodeSelector` / `tolerations` / `affinity` / `topologySpreadConstraints` | Standard scheduling controls | `{}` / `[]` / `{}` / `[]` |

### Observability

| Parameter | Description | Default |
| --- | --- | --- |
| `metrics.enabled` | Expose Prometheus metrics in serve mode (`false` passes `--disable-metrics`). Ignored in mcp mode, where no metrics endpoint exists and the flag is rejected by the binary | `true` |
| `metrics.serviceMonitor.enabled` | Create a Prometheus Operator `ServiceMonitor` | `false` |
| `metrics.serviceMonitor.namespace` | Namespace for the `ServiceMonitor` | release namespace |
| `metrics.serviceMonitor.interval` | Scrape interval | `30s` |
| `metrics.serviceMonitor.scrapeTimeout` | Scrape timeout | `10s` |
| `metrics.serviceMonitor.labels` | Extra labels for the `ServiceMonitor` (for `Prometheus` CR selectors) | `{}` |
| `metrics.prometheusRule.enabled` | Create a Prometheus Operator `PrometheusRule` with built-in alerts | `false` |
| `metrics.prometheusRule.namespace` | Namespace for the `PrometheusRule` | release namespace |
| `metrics.prometheusRule.additionalLabels` | Extra labels on the `PrometheusRule` (for your Prometheus' `ruleSelector`) | `{}` |
| `metrics.prometheusRule.rules` | List of alerting rules — see below | see `values.yaml` |
| `metrics.prometheusRule.additionalGroups` | Extra raw rule groups (standard `PrometheusRule` `groups` schema), appended as-is | `[]` |
| `metrics.grafanaDashboard.enabled` | Create a `ConfigMap` containing the Grafana dashboard, for the Grafana sidecar | `false` |
| `metrics.grafanaDashboard.namespace` | Namespace for the dashboard `ConfigMap` | release namespace |
| `metrics.grafanaDashboard.labels` | Labels on the `ConfigMap`; must match the sidecar's label selector | `grafana_dashboard: "1"` |
| `metrics.grafanaDashboard.annotations` | Annotations on the `ConfigMap` (e.g. `grafana_folder: Lightpanda`) | `{}` |

> **MCP mode:** the MCP server exposes no `/metrics` endpoint, and
> `--disable-metrics` is not a valid `mcp` flag. With `server.mode=mcp` the
> chart therefore never emits that flag and automatically skips the
> `ServiceMonitor`, `PrometheusRule` and Grafana dashboard objects, even if
> their `enabled` keys are `true`. Set `metrics.enabled: false` in your values
> to make the intent explicit.

#### Grafana dashboard

The chart bundles a Grafana dashboard built from the metrics exposed by
Lightpanda (see
[`src/Metrics.zig`](https://github.com/lightpanda-io/browser/blob/main/src/Metrics.zig)).
It is available as [`dashboards/lightpanda.json`](./dashboards/lightpanda.json)
(import it manually in Grafana), or can be provisioned automatically:

```yaml
metrics:
  serviceMonitor:
    enabled: true
  grafanaDashboard:
    enabled: true
    annotations:
      grafana_folder: Lightpanda   # optional
```

This renders a `ConfigMap` labelled `grafana_dashboard: "1"`, which is what the
Grafana dashboard sidecar (kube-prometheus-stack, the `grafana` chart, ...)
looks for by default. The dashboard has `Data source`, `Job` and `Instance`
variables, and covers server connections/commands, outbound HTTP
(rate, errors, latency, size, cache), V8 heap and JS errors, arena memory,
and robots.txt / CORS / adblock activity.

#### Built-in alerting rules

Enabling `metrics.prometheusRule.enabled` ships a `PrometheusRule` with alerts
based on Lightpanda's own metrics (see
[`src/Metrics.zig`](https://github.com/lightpanda-io/browser/blob/main/src/Metrics.zig)
upstream). `metrics.prometheusRule.rules` is a plain list, and the template
just `range`s over it — each item maps almost 1:1 to a native
[Prometheus alerting rule](https://prometheus.io/docs/prometheus/latest/configuration/alerting_rules/)
(`alert`/`expr`/`for`/`labels`/`annotations`), plus an `enabled` flag:

| Alert | Fires when |
| --- | --- |
| `LightpandaTargetDown` | Prometheus can't scrape the instance for 5m |
| `LightpandaJSHeapLimitHit` | Any page was killed for hitting the V8 heap limit within 15m |
| `LightpandaHighJSErrorRate` | Uncaught JS error rate exceeds 0.1/sec over 10m |
| `LightpandaHighHTTPErrorRate` | Ratio of failed outbound HTTP requests exceeds 10% over 10m |
| `LightpandaConnectionLimitReached` | New connections were deferred because `server.maxConnections` was hit within 5m |
| `LightpandaSessionTimeoutSpike` | Any WebDriver/CDP session timed out within 15m |
| `LightpandaInboxBacklogDrops` | Any websocket connection was dropped for backlog overload within 5m |

**Templating note:** `expr` is rendered through Helm's `tpl`, so it can
reference chart helpers, e.g. `{{ include "lightpanda.fullname" . }}` to
scope the `job` label to this release. `labels`/`annotations` are **not**
processed by Helm and are emitted as-is, so Prometheus' own alert templating
(`{{ $value }}`, `{{ $labels.xxx }}`) works there with zero escaping.

**Important — lists replace, they don't merge:** Helm replaces list values
wholesale on override, it doesn't merge them item-by-item like it does for
maps. So `--set metrics.prometheusRule.rules[0].enabled=false` or a values
file that only sets a couple of fields will **drop every other built-in
rule**, not just tweak one (see the example below, where only the two
listed rules survive). To tweak, disable, or remove individual rules while
keeping the rest, copy the full `rules` list from `values.yaml` into your
own values file and edit it there.

Example: disable the target-down alert and tighten the JS error threshold,
keeping every other built-in rule (copied from `values.yaml`, then edited):

```yaml
metrics:
  prometheusRule:
    enabled: true
    rules:
      - alert: LightpandaTargetDown
        enabled: false           # <- disabled, rest unchanged
        expr: 'up{job="{{ include "lightpanda.fullname" . }}"} == 0'
        for: 5m
        labels:
          severity: critical
        annotations:
          summary: Lightpanda target down
          description: 'Prometheus has not been able to scrape this instance for over 5m (instance {{ $labels.instance }}).'
      - alert: LightpandaHighJSErrorRate
        enabled: true
        expr: 'rate(js_errors_total{job="{{ include "lightpanda.fullname" . }}"}[10m]) > 0.05'  # <- tightened from 0.1
        for: 10m
        labels:
          severity: warning
        annotations:
          summary: High rate of uncaught JS errors
          description: '{{ $value | printf "%.2f" }} uncaught JS errors/sec ({{ $labels.kind }}) over the last 10m (threshold 0.05/sec).'
      # ... plus the other built-in rules, unchanged, copied from values.yaml
```

To add a brand new rule without touching the built-ins, append to the copied
list:

```yaml
      - alert: MyCustomExtraRule
        enabled: true
        expr: 'rate(http_redirects_total{job="{{ include "lightpanda.fullname" . }}"}[5m]) > 10'
        for: 5m
        labels:
          severity: info
        annotations:
          summary: Lots of redirects
          description: '{{ $value }} redirects/sec'
```

For alerts that don't fit the single-group model at all (e.g. a separate
rule group with its own name), use `additionalGroups`, appended as sibling
groups — this one is untouched by list-replacement concerns since it's
additive, not merged with `rules`:

```yaml
metrics:
  prometheusRule:
    enabled: true
    additionalGroups:
      - name: lightpanda-custom
        rules:
          - alert: MyCustomAlert
            expr: up{job="my-lightpanda"} == 0
            for: 2m
            labels:
              severity: page
            annotations:
              summary: Custom alert
```

## Ingress & WebSockets

CDP and WebDriver Bidi are both served over long-lived WebSocket
connections. Depending on your ingress controller, you may need to raise
proxy timeouts and/or explicitly enable WebSocket upgrades so the
connection isn't cut after a short idle period. This chart doesn't ship
default `ingress.annotations` because they are controller-specific — add
the ones matching your setup via `ingress.annotations`.

> **Note on `ingress-nginx`:** the community [`kubernetes/ingress-nginx`](https://github.com/kubernetes/ingress-nginx)
> project entered maintenance mode in 2025 with a planned retirement, in
> favor of the [Gateway API](https://gateway-api.sigs.k8s.io/). If you're
> starting a new deployment, consider a controller with a longer runway
> (Traefik, HAProxy, the Gateway API, or a cloud-managed ingress) instead of
> `ingress-nginx`.

**`ingress-nginx`** (community controller, in maintenance mode):
```yaml
ingress:
  className: nginx
  annotations:
    nginx.ingress.kubernetes.io/proxy-read-timeout: "3600"
    nginx.ingress.kubernetes.io/proxy-send-timeout: "3600"
```
WebSocket upgrades are auto-detected by `ingress-nginx` from the `Upgrade`
header, so no dedicated annotation is required for that part.

**Traefik**: WebSockets are supported natively, with no annotations
required — a plain `Ingress` with `className: traefik` is enough:
```yaml
ingress:
  className: traefik
  hosts:
    - host: lightpanda.example.com
      paths:
        - path: /
          pathType: Prefix
```
Unlike `ingress-nginx`, Traefik doesn't expose per-`Ingress` timeout
annotations — connection idle/read timeouts are set once, per entrypoint,
in Traefik's own static configuration (not in this chart), e.g.:
```yaml
# traefik static config (traefik.yml / Helm values of the Traefik chart itself)
entryPoints:
  websecure:
    address: ":443"
    transport:
      respondingTimeouts:
        readTimeout: 3600s
        idleTimeout: 3600s
```
If you need per-route control instead, use a Traefik `IngressRoute` CRD in
place of `ingress.enabled` (set `ingress.enabled: false` and create the
`IngressRoute` yourself, pointing at the `{{ include "lightpanda.fullname" . }}`
Service) combined with a `ServersTransport` resource for backend-side
timeouts.

**HAProxy Ingress**:
```yaml
ingress:
  className: haproxy
  annotations:
    haproxy-ingress.github.io/timeout-tunnel: "3600s"
```

**Gateway API** (recommended for new deployments): the chart can render an
`HTTPRoute` (`gateway.networking.k8s.io/v1`) attached to an existing `Gateway`.
The Gateway API CRDs and the Gateway must already exist. The route backs onto
the chart's Service, which supports WebSockets without special annotations.

```yaml
httpRoute:
  enabled: true
  parentRefs:
    - name: my-gateway
      namespace: gateway-system
  hostnames:
    - lightpanda.example.com
  path: /
  pathType: PathPrefix
```

Set `ingress.enabled: false` if you do not also want the classic `Ingress`.

## Examples

### Expose via Ingress

```yaml
ingress:
  enabled: true
  className: nginx
  hosts:
    - host: lightpanda.example.com
      paths:
        - path: /
          pathType: Prefix
  tls:
    - hosts:
        - lightpanda.example.com
      secretName: lightpanda-tls
```

See [Ingress & WebSockets](#ingress--websockets) below for the
controller-specific annotations you'll typically need alongside this.

### Route outbound traffic through an authenticated proxy

```yaml
config:
  proxy:
    enabled: true
    httpProxy: "http://proxy.internal:3128"
    existingSecret: lightpanda-proxy-token
    existingSecretKey: token
```

### Enable the HTTP cache

The cache directory must be writable; with the default read-only root
filesystem, mount a volume there (or use `/tmp`). `privatecache` is
experimental upstream: it caches responses that carry `Set-Cookie` after
stripping the header, responses marked `Cache-Control: private`, and
responses to requests with an `Authorization` header. Caching a response
without its `Set-Cookie` can make later requests fail when the cookie store
and the cache disagree.

```yaml
config:
  httpCacheDir: /var/cache/lightpanda
  experimentalFeatures:
    - privatecache
extraVolumes:
  - name: http-cache
    emptyDir: {}
extraVolumeMounts:
  - name: http-cache
    mountPath: /var/cache/lightpanda
```

### Serve Lightpanda as an MCP HTTP server

This replaces the CDP server in the same Deployment (one subcommand per
process) and exposes the MCP port through the Service. `server.host` must be
an all-interfaces address: `lightpanda mcp` binds only loopback by default.

```yaml
server:
  mode: mcp
  host: "[IP_ADDRESS]"
  port: 9222
mcp:
  tools: goto,markdown,links,tree,interactiveElements,findElement,click,fill,press,selectOption,setChecked,waitForSelector,waitForState,extract,getUrl
metrics:
  enabled: false
```

Point the MCP client at `http://<service>:9222/mcp`. Health checks use
`tcpSocket` on the `mcp` port because every `GET` returns `405`. To add a
second published port (for example a sidecar injected separately), use
`service.extraPorts` instead of changing `service.port`.

### Enable autoscaling

```yaml
autoscaling:
  enabled: true
  minReplicas: 2
  maxReplicas: 10
  targetCPUUtilizationPercentage: 70
```

### Pin the image by digest

```yaml
image:
  digest: "sha256:REPLACE_WITH_DIGEST"
```

## Post-install notes

After installation, run:

```console
helm status my-lightpanda
```

to see connection instructions for your specific `service.type`/`ingress`
configuration (also shown automatically at the end of `helm install`/
`helm upgrade`), see [`templates/NOTES.txt`](./templates/NOTES.txt).

## Chart structure

```
charts/lightpanda/
├── Chart.yaml
├── values.yaml
├── values.schema.json
├── .helmignore
├── README.md
├── ci/
│   └── mcp-values.yaml
├── dashboards/
│   └── lightpanda.json
└── templates/
    ├── _helpers.tpl
    ├── deployment.yaml
    ├── service.yaml
    ├── serviceaccount.yaml
    ├── ingress.yaml
    ├── hpa.yaml
    ├── pdb.yaml
    ├── networkpolicy.yaml
    ├── servicemonitor.yaml
    ├── prometheusrule.yaml
    ├── grafana-dashboard.yaml
    └── NOTES.txt
```

## AI-assisted development

This chart and its documentation were created with the help of an AI
coding agent (Zed's agent, using Anthropic Claude models), under human
review and direction. See the [repository root README](../../README.md#ai-assisted-development)
for details.

## License

This chart is licensed under the [GNU General Public License v3.0](../../LICENSE)
(GPLv3). It is maintained independently and is not an official Lightpanda
project artifact — see [lightpanda-io/browser](https://github.com/lightpanda-io/browser)
for the upstream project's own license.
