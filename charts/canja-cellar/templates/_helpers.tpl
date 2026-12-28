{{- define "canja-cellar.labels" -}}
app.kubernetes.io/name: canja-cellar
app.kubernetes.io/instance: {{ .Release.Name }}
{{- end }}

{{- define "canja-cellar.selector" -}}
app.kubernetes.io/name: canja-cellar
{{- end }}
