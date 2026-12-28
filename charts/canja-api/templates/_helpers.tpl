{{- define "canja-api.labels" -}}
app.kubernetes.io/name: canja-api
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end }}

{{- define "canja-api.selector" -}}
app.kubernetes.io/name: canja-api
{{- end }}
