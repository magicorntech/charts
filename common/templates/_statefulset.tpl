{{- define "charts-common.statefulset" -}}
{{- include "charts-common.rolloutUnsupported" . }}
{{- include "charts-common.validatePodExtras" (dict "ctx" . "statefulset" true) }}
apiVersion: apps/v1
kind: StatefulSet
metadata:
  name: {{ include "charts-common.name" . }}
  namespace: "{{ .Release.Namespace }}"
  labels:
    {{- include "charts-common.labels" . | nindent 4 }}
spec:
  {{- if not .Values.global.autoscaling.enabled }}
  replicas: {{ .Values.global.deployment.replicaCount }}
  {{- end }}
  # StatefulSet specific: serviceName is required for stable network identity
  serviceName: {{ include "charts-common.name" . }}-headless
  # StatefulSet specific: podManagementPolicy controls how pods are created/deleted
  # Default is OrderedReady, which ensures pods are created/deleted in order
  podManagementPolicy: {{ .Values.global.deployment.podManagementPolicy | default "OrderedReady" }}
  # StatefulSet specific: updateStrategy for rolling updates
  # Default RollingUpdate with partition: 0 for immediate updates
  updateStrategy:
    type: RollingUpdate
    rollingUpdate:
      partition: {{ .Values.global.deployment.updateStrategyPartition | default 0 }}
  selector:
    matchLabels:
      {{- include "charts-common.selectorLabels" . | nindent 6 }}
  template:
    metadata:
      {{- with .Values.global.deployment.podAnnotations }}
      annotations:
        {{- toYaml . | nindent 8 }}
      {{- end }}
      labels:
        {{- include "charts-common.selectorLabels" . | nindent 8 }}
    spec:
      {{- with .Values.global.deployment.image.imagePullSecrets }}
      imagePullSecrets:
        {{- toYaml . | nindent 8 }}
      {{- end }}
      {{- with include "charts-common.serviceAccountName" . }}
      serviceAccountName: {{ . }}
      {{- end }}
      securityContext:
        {{- toYaml .Values.global.security.podSecurityContext | nindent 8 }}
      {{- if or .Values.global.configMap.enabled (include "charts-common.gcpSecretsEnabled" .) .Values.global.deployment.extraVolumes }}
      volumes:
        {{- with include "charts-common.volumes.appConfig" . -}}
        {{ . | nindent 8 }}
        {{- end }}
        {{- with include "charts-common.volumes.gcpSecrets" . -}}
        {{ . | nindent 8 }}
        {{- end }}
        {{- with .Values.global.deployment.extraVolumes }}
        {{- toYaml . | nindent 8 }}
        {{- end }}
      {{- end }}
      {{- with .Values.global.deployment.extraInitContainers }}
      initContainers:
        {{- toYaml . | nindent 8 }}
      {{- end }}

      containers:
        {{- include "charts-common.containers" (dict "ctx" . "statefulset" true) | nindent 8 }}
      {{- include "charts-common.podSpecTail" . | nindent 6 }}

  # StatefulSet specific: volumeClaimTemplates for persistent storage
  # Each pod will get its own PVC: <statefulset-name>-<pod-ordinal>-<template-name>
  volumeClaimTemplates:
  - metadata:
      name: storage
      labels:
        {{- include "charts-common.labels" . | nindent 8 }}
    spec:
      accessModes:
        {{- toYaml (default (list "ReadWriteOnce") .Values.global.pvc.accessModes) | nindent 8 }}
      resources:
        requests:
          storage: {{ .Values.global.pvc.size }}
      {{- if .Values.global.pvc.storageClass }}
      storageClassName: {{ .Values.global.pvc.storageClass | quote }}
      {{- end }}
{{- end -}}
