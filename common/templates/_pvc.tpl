{{/*
PersistentVolumeClaim for global.pvc (Deployment/Rollout umbrella only; the
statefulset chart uses volumeClaimTemplates instead).

Rendered as a regular release resource, NOT a Helm hook. Up to 2.7.0 this was
a pre-install,pre-upgrade hook with no hook-delete-policy, so Helm applied its
default before-hook-creation policy: every upgrade deleted the claim and
recreated it. While pods still mount it, pvc-protection keeps the old claim
Terminating, the recreate fails ("object is being deleted ... already
exists"), the release goes failed, and the claim is actually removed the next
time its pods move — new pods then sit Pending on a missing PVC.

  - "helm.sh/resource-policy: keep": uninstalling the release or turning
    pvc.enabled off never deletes the claim (or, with a Delete reclaim policy,
    the data behind it).
  - A claim with this name that already exists but is NOT owned by this
    release (created by the old hook, or by hand) is left alone: nothing is
    rendered for it, so Helm neither deletes it nor fails trying to import it,
    and the pod keeps mounting it by name. To hand such a claim over to Helm,
    add meta.helm.sh/release-name + meta.helm.sh/release-namespace annotations
    and the app.kubernetes.io/managed-by=Helm label, then upgrade.
    `lookup` returns nothing under `helm template` / client-side dry-run, so
    those always show the claim.
*/}}
{{- define "charts-common.pvc" -}}
{{- if .Values.global.pvc.enabled }}
{{- $name := printf "%s-pvc" (include "charts-common.name" .) }}
{{- $existing := lookup "v1" "PersistentVolumeClaim" .Release.Namespace $name }}
{{- $owner := "" }}
{{- if $existing }}
{{- $owner = index (default (dict) $existing.metadata.annotations) "meta.helm.sh/release-name" | default "" }}
{{- end }}
{{- if or (not $existing) (eq $owner .Release.Name) }}
apiVersion: v1
kind: PersistentVolumeClaim
metadata:
  name: {{ $name }}
  namespace: "{{ .Release.Namespace }}"
  labels:
    {{- include "charts-common.labels" . | nindent 4 }}
  annotations:
    "helm.sh/resource-policy": keep
spec:
  accessModes:
    {{- toYaml .Values.global.pvc.accessModes | nindent 4 }}
  storageClassName: {{ .Values.global.pvc.storageClass | quote }}
  resources:
    requests:
      storage: {{ required "pvc.size is required" .Values.global.pvc.size | quote }}
{{- end }}
{{- end }}
{{- end -}}
