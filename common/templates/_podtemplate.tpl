{{/*
The pod template spec shared verbatim between charts-common.deployment
and charts-common.rollout (P7) -- from `metadata:` through the shared
podSpecTail, i.e. everything under `spec.template`. Extracted specifically
for the Argo Rollouts port: a Rollout's pod template is functionally
identical to a Deployment's (same containers/volumes/env/probes), and
duplicating it a second time would double the maintenance surface for
every future fix to this block. Callers write their own `template:` key
and `{{- include "charts-common.podTemplateSpec" . | nindent 4 }}` right
under it -- same indentation-via-nindent convention as every other
multi-line helper in this chart. Takes the plain root context.
*/}}
{{- define "charts-common.podTemplateSpec" -}}
{{- include "charts-common.validateExtraVolumes" . -}}
metadata:
  {{- with .Values.global.deployment.podAnnotations }}
  annotations:
    {{- toYaml . | nindent 4 }}
  {{- end }}
  labels:
    {{- include "charts-common.selectorLabels" . | nindent 4 }}
spec:
  {{- with .Values.global.deployment.image.imagePullSecrets }}
  imagePullSecrets:
    {{- toYaml . | nindent 4 }}
  {{- end }}
  {{- with include "charts-common.serviceAccountName" . }}
  serviceAccountName: {{ . }}
  {{- end }}
  securityContext:
    {{- toYaml .Values.global.security.podSecurityContext | nindent 4 }}
  {{- if or .Values.global.configMap.enabled .Values.global.pvc.enabled (include "charts-common.gcpSecretsEnabled" .) .Values.global.deployment.extraVolumes }}
  volumes:
    {{- with include "charts-common.volumes.appConfig" . -}}
    {{ . | nindent 4 }}
    {{- end }}
    {{- if .Values.global.pvc.enabled }}
    - name: storage
      persistentVolumeClaim:
        claimName: {{ include "charts-common.name" . }}-pvc
    {{- end }}
    {{- with include "charts-common.volumes.gcpSecrets" . -}}
    {{ . | nindent 4 }}
    {{- end }}
    {{- with .Values.global.deployment.extraVolumes }}
    {{- toYaml . | nindent 4 }}
    {{- end }}
  {{- end }}
  {{- with .Values.global.deployment.extraInitContainers }}
  initContainers:
    {{- toYaml . | nindent 4 }}
  {{- end }}
  containers:
    {{- include "charts-common.containers" (dict "ctx" . "statefulset" false) | nindent 4 }}
  {{- include "charts-common.podSpecTail" . | nindent 2 }}
{{- end -}}
