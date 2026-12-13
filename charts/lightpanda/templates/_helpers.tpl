{{/*
Expand the name of the chart.
*/}}
{{- define "lightpanda.name" -}}
{{- default .Chart.Name .Values.nameOverride | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Create a default fully qualified app name.
*/}}
{{- define "lightpanda.fullname" -}}
{{- if .Values.fullnameOverride }}
{{- .Values.fullnameOverride | trunc 63 | trimSuffix "-" }}
{{- else }}
{{- $name := default .Chart.Name .Values.nameOverride }}
{{- if contains $name .Release.Name }}
{{- .Release.Name | trunc 63 | trimSuffix "-" }}
{{- else }}
{{- printf "%s-%s" .Release.Name $name | trunc 63 | trimSuffix "-" }}
{{- end }}
{{- end }}
{{- end }}

{{/*
Create chart name and version as used by the chart label.
*/}}
{{- define "lightpanda.chart" -}}
{{- printf "%s-%s" .Chart.Name .Chart.Version | replace "+" "_" | trunc 63 | trimSuffix "-" }}
{{- end }}

{{/*
Common labels
*/}}
{{- define "lightpanda.labels" -}}
helm.sh/chart: {{ include "lightpanda.chart" . }}
{{ include "lightpanda.selectorLabels" . }}
{{- if .Chart.AppVersion }}
app.kubernetes.io/version: {{ .Chart.AppVersion | quote }}
{{- end }}
app.kubernetes.io/managed-by: {{ .Release.Service }}
{{- end }}

{{/*
Selector labels
*/}}
{{- define "lightpanda.selectorLabels" -}}
app.kubernetes.io/name: {{ include "lightpanda.name" . }}
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end }}

{{/*
Name of the container/Service port for the active server mode: `mcp` in MCP
mode, `cdp` otherwise (the historical name, kept for backward compatibility).
*/}}
{{- define "lightpanda.portName" -}}
{{- if eq (.Values.server.mode | default "serve") "mcp" }}mcp{{ else }}cdp{{ end }}
{{- end }}

{{/*
Render a liveness/readiness/startup probe for the active server mode. MCP
answers 405 to every GET, so HTTP probes can never succeed there: keep the
timings but replace the check with a TCP connect on the served port.
Arguments: probe (map), mode (string), portName (string).
*/}}
{{- define "lightpanda.probe" -}}
{{- $probe := .probe -}}
{{- if eq .mode "mcp" }}
{{- $probe = omit $probe "httpGet" "exec" "grpc" }}
{{- $_ := set $probe "tcpSocket" (dict "port" .portName) }}
{{- end }}
{{- toYaml $probe -}}
{{- end }}

{{/*
Create the name of the service account to use
*/}}
{{- define "lightpanda.serviceAccountName" -}}
{{- if .Values.serviceAccount.create }}
{{- default (include "lightpanda.fullname" .) .Values.serviceAccount.name }}
{{- else }}
{{- default "default" .Values.serviceAccount.name }}
{{- end }}
{{- end }}
