{{/*
The configMap volume entry, byte-identical across every pod spec in this
repo (deployment, statefulset, cronjobs, migrations, other-prehooks).
Split from the gcpsecrets volume entry below (rather than one combined
define) specifically so deployment.yaml can interleave its own optional
pvc-backed "storage" volume between the two, matching the original
per-file ordering (configMap, storage, gcpsecrets) exactly — a combined
define would put gcpsecrets before storage instead.
Every define in this file returns a string with no leading/trailing
newline, so a caller's `{{- with include "X" . }}{{ . | nindent N }}{{- end }}`
wrapper never emits a stray blank line whether the value is empty or not.
Takes the plain root context — no dict needed, nothing else varies.
*/}}
{{- define "charts-common.volumes.appConfig" -}}
{{- if .Values.global.configMap.enabled -}}
- name: app-config
  configMap:
    name: {{ .Values.global.configMap.name | quote }}
    items:
      - key: {{ .Values.global.configMap.fileName | quote }}
        path: {{ .Values.global.configMap.fileName | quote }}
    defaultMode: 420
{{- end -}}
{{- end -}}

{{/*
The gcpsecrets CSI volume entry — see charts-common.volumes.appConfig above
for why this is a separate define rather than combined with it.
*/}}
{{- define "charts-common.volumes.gcpSecrets" -}}
{{- if include "charts-common.gcpSecretsEnabled" . -}}
- name: gcpsecrets
  csi:
    driver: secrets-store-gke.csi.k8s.io
    readOnly: true
    volumeAttributes:
      secretProviderClass: {{ include "charts-common.name" . }}
{{- end -}}
{{- end -}}

{{/*
The matching volumeMounts entry for charts-common.volumes.appConfig — same
scope, same byte-for-byte duplication this collapses, and split for the
same ordering reason (see above). The deployment chart's optional
pvc-backed "storage" mount, and the statefulset chart's unconditional one,
are each still written locally by their own template (their positions
relative to this block genuinely differ and neither is worth forcing into
one shape).
*/}}
{{- define "charts-common.volumeMounts.appConfig" -}}
{{- if .Values.global.configMap.enabled -}}
- name: app-config
  readOnly: true
  mountPath: {{ .Values.global.configMap.mountPath | quote }}
  {{- if ne (toString .Values.global.configMap.useSubPath) "false" }}
  subPath: {{ .Values.global.configMap.fileName | quote }}
  {{- end }}
{{- end -}}
{{- end -}}

{{/*
The matching volumeMounts entries for charts-common.volumes.gcpSecrets —
one per file in global.secrets.data. Built via printf+join (not a plain
`{{- range }}...{{- end }}` body) so the returned string has no
leading/trailing newline regardless of item count, matching every other
define in this file's with-wrapper contract.
*/}}
{{- define "charts-common.volumeMounts.gcpSecrets" -}}
{{- if include "charts-common.gcpSecretsEnabled" . -}}
{{- $items := list -}}
{{- range .Values.global.secrets.data -}}
{{- $items = append $items (printf "- name: gcpsecrets\n  mountPath: %s/%s\n  subPath: %s\n  readOnly: true" $.Values.global.secrets.mountPath .fileName .fileName) -}}
{{- end -}}
{{- join "\n" $items -}}
{{- end -}}
{{- end -}}

{{/*
The env vars injected from plain Kubernetes Secrets (k8sSecrets.common +
.service). Identical across every pod spec that reads
global.deployment.env. Callers `{{- include "charts-common.env.k8sSecrets" . }}`
right after their own `{{- toYaml .Values.global.deployment.env | nindent N }}`.
Built via printf+join for the same no-leading/trailing-newline reason as
charts-common.volumeMounts.gcpSecrets above.
*/}}
{{- define "charts-common.env.k8sSecrets" -}}
{{- $items := list -}}
{{- if .Values.global.k8sSecrets.common.enabled -}}
{{- range .Values.global.k8sSecrets.common.keys -}}
{{- $items = append $items (printf "- name: %s\n  valueFrom:\n    secretKeyRef:\n      name: %s\n      key: %s" .envName $.Values.global.k8sSecrets.common.secretName .key) -}}
{{- end -}}
{{- end -}}
{{- if .Values.global.k8sSecrets.service.enabled -}}
{{- range .Values.global.k8sSecrets.service.keys -}}
{{- $items = append $items (printf "- name: %s\n  valueFrom:\n    secretKeyRef:\n      name: %s\n      key: %s" .envName $.Values.global.k8sSecrets.service.secretName .key) -}}
{{- end -}}
{{- end -}}
{{- join "\n" $items -}}
{{- end -}}

{{/*
Validates the pod-spec keys under global.deployment that the chart passes
through: extraVolumes / extraVolumeMounts (pod volumes the chart has no
dedicated key for), containers (the app containers as a list; see
_containers.tpl) and extraInitContainers (raw core/v1 init containers,
including native sidecars via `restartPolicy: Always`). Fails at render time
with the offending key named, instead of letting a typo surface as an
API-server rejection after the rollout has started:
  - every volume needs a unique `name` that is not a chart-managed name
    (app-config, storage, gcpsecrets);
  - every mount (primary, other containers, init containers) needs `name` +
    `mountPath`, and `name` must refer to an extra volume or to a chart-managed
    volume that is actually ENABLED. On the statefulset chart `storage` is
    always present (volumeClaimTemplates), so it is always mountable there;
  - containers[i] needs image.uri (containers[0] may leave it empty and use
    global.deployment.image.uri; setting both fails); containers[1..] need a name; the primary
    may not set the keys the chart wires from global.* (env, probes,
    resources, lifecycle, securityContext, ports); Kubernetes-style
    duplicates of chart keys are rejected; container names are unique across
    the whole pod (main + other + init containers).
All keys default to [] (or are absent in older values files), in which case
this renders nothing and the pod template is byte-identical to before.
Takes a dict: "ctx" (the plain root context) and "statefulset" (bool).
*/}}
{{- define "charts-common.validatePodExtras" -}}
{{- $ctx := .ctx -}}
{{- $d := $ctx.Values.global.deployment -}}
{{- $reserved := list "app-config" "storage" "gcpsecrets" -}}
{{- /* The subset of the reserved volumes this release actually renders. */ -}}
{{- $managed := list -}}
{{- if $ctx.Values.global.configMap.enabled -}}{{- $managed = append $managed "app-config" -}}{{- end -}}
{{- if or .statefulset $ctx.Values.global.pvc.enabled -}}{{- $managed = append $managed "storage" -}}{{- end -}}
{{- if include "charts-common.gcpSecretsEnabled" $ctx -}}{{- $managed = append $managed "gcpsecrets" -}}{{- end -}}
{{- $needs := dict "app-config" "global.configMap.enabled" "storage" "global.pvc.enabled" "gcpsecrets" "global.secrets.enabled (destination: gcp)" -}}
{{- $names := list -}}
{{- range $i, $v := (default (list) $d.extraVolumes) -}}
{{- if not $v.name -}}
{{- fail (printf "global.deployment.extraVolumes[%d].name is required" $i) -}}
{{- end -}}
{{- if has $v.name $reserved -}}
{{- fail (printf "global.deployment.extraVolumes[%d].name %q collides with a chart-managed volume name (%s)" $i $v.name (join ", " $reserved)) -}}
{{- end -}}
{{- if has $v.name $names -}}
{{- fail (printf "global.deployment.extraVolumes[%d].name %q is duplicated" $i $v.name) -}}
{{- end -}}
{{- $names = append $names $v.name -}}
{{- end -}}
{{- range $i, $m := (default (list) $d.extraVolumeMounts) -}}
{{- if not $m.name -}}
{{- fail (printf "global.deployment.extraVolumeMounts[%d].name is required" $i) -}}
{{- end -}}
{{- if not $m.mountPath -}}
{{- fail (printf "global.deployment.extraVolumeMounts[%d].mountPath is required" $i) -}}
{{- end -}}
{{- if not (or (has $m.name $names) (has $m.name $managed)) -}}
{{- if has $m.name $reserved -}}
{{- fail (printf "global.deployment.extraVolumeMounts[%d].name %q refers to a chart-managed volume that is not enabled (set %s, or mount an extraVolumes entry instead)" $i $m.name (get $needs $m.name)) -}}
{{- end -}}
{{- fail (printf "global.deployment.extraVolumeMounts[%d].name %q does not match any global.deployment.extraVolumes entry" $i $m.name) -}}
{{- end -}}
{{- end -}}
{{- $cs := default (list) $d.containers -}}
{{- $globalUri := "" -}}
{{- if $d.image -}}{{- $globalUri = $d.image.uri -}}{{- end -}}
{{- if and $cs $globalUri (kindIs "map" (index $cs 0).image) (index $cs 0).image.uri -}}
{{- fail "global.deployment.image.uri and global.deployment.containers[0].image.uri are both set: keep one (an empty containers[0].image.uri uses global.deployment.image.uri, e.g. from a CI --set)" -}}
{{- end -}}
{{- $primary := include "charts-common.name" $ctx -}}
{{- if $cs -}}{{- with (index $cs 0).name -}}{{- $primary = . -}}{{- end -}}{{- end -}}
{{- $containers := list $primary -}}
{{- $native := dict "imagePullPolicy" "image.pullPolicy" "command" "image.command" "args" "image.args" "readinessProbe" "readiness" "livenessProbe" "liveness" "startupProbe" "startup" -}}
{{- $fromGlobal := dict "env" "global.deployment.env" "resources" "global.deployment.resources" "readiness" "global.deployment.readiness" "liveness" "global.deployment.liveness" "startup" "global.deployment.startup" "lifecycle" "global.deployment.lifecycle" "securityContext" "global.security.securityContext" "ports" "global.service.ports" -}}
{{- range $i, $c := $cs -}}
{{- if not (kindIs "map" $c) -}}
{{- fail (printf "global.deployment.containers[%d] must be a map" $i) -}}
{{- end -}}
{{- if and $i (not $c.name) -}}
{{- fail (printf "global.deployment.containers[%d].name is required (only containers[0] defaults to the release name)" $i) -}}
{{- end -}}
{{- if and $c.image (not (kindIs "map" $c.image)) -}}
{{- fail (printf "global.deployment.containers[%d].image must be a map (uri, pullPolicy, command, args — same shape as global.deployment.image)" $i) -}}
{{- end -}}
{{- $cUri := "" -}}
{{- if kindIs "map" $c.image -}}{{- $cUri = $c.image.uri -}}{{- end -}}
{{- if not (or $cUri (and (eq $i 0) $globalUri)) -}}
{{- fail (printf "global.deployment.containers[%d].image.uri is required%s" $i (ternary " (or set global.deployment.image.uri, which containers[0] falls back to)" "" (eq $i 0))) -}}
{{- end -}}
{{- range $k := keys $native | sortAlpha -}}
{{- if hasKey $c $k -}}
{{- fail (printf "global.deployment.containers[%d].%s is not a containers[] key: use %s" $i $k (get $native $k)) -}}
{{- end -}}
{{- end -}}
{{- if eq $i 0 -}}
{{- range $k := keys $fromGlobal | sortAlpha -}}
{{- if hasKey $c $k -}}
{{- fail (printf "global.deployment.containers[0].%s cannot be set: the primary container takes it from %s (the load-balancer health checks and service wiring are derived from those keys)" $k (get $fromGlobal $k)) -}}
{{- end -}}
{{- end -}}
{{- else -}}
{{- if has $c.name $containers -}}
{{- fail (printf "global.deployment.containers[%d].name %q is already used by another container in the pod (the primary container is %q)" $i $c.name $primary) -}}
{{- end -}}
{{- $containers = append $containers $c.name -}}
{{- end -}}
{{- range $j, $m := (default (list) $c.volumeMounts) -}}
{{- if not $m.name -}}
{{- fail (printf "global.deployment.containers[%d].volumeMounts[%d].name is required" $i $j) -}}
{{- end -}}
{{- if not $m.mountPath -}}
{{- fail (printf "global.deployment.containers[%d].volumeMounts[%d].mountPath is required" $i $j) -}}
{{- end -}}
{{- if not (or (has $m.name $names) (has $m.name $managed)) -}}
{{- if has $m.name $reserved -}}
{{- fail (printf "global.deployment.containers[%d].volumeMounts[%d].name %q refers to a chart-managed volume that is not enabled (set %s, or mount an extraVolumes entry instead)" $i $j $m.name (get $needs $m.name)) -}}
{{- end -}}
{{- fail (printf "global.deployment.containers[%d].volumeMounts[%d].name %q does not match any global.deployment.extraVolumes entry or chart-managed volume" $i $j $m.name) -}}
{{- end -}}
{{- end -}}
{{- end -}}
{{- range $i, $c := (default (list) $d.extraInitContainers) -}}
{{- if not $c.name -}}
{{- fail (printf "global.deployment.extraInitContainers[%d].name is required" $i) -}}
{{- end -}}
{{- if not $c.image -}}
{{- fail (printf "global.deployment.extraInitContainers[%d].image is required" $i) -}}
{{- end -}}
{{- if has $c.name $containers -}}
{{- fail (printf "global.deployment.extraInitContainers[%d].name %q is already used by another container in the pod (the primary container is %q)" $i $c.name $primary) -}}
{{- end -}}
{{- $containers = append $containers $c.name -}}
{{- range $j, $m := (default (list) $c.volumeMounts) -}}
{{- if not $m.name -}}
{{- fail (printf "global.deployment.extraInitContainers[%d].volumeMounts[%d].name is required" $i $j) -}}
{{- end -}}
{{- if not $m.mountPath -}}
{{- fail (printf "global.deployment.extraInitContainers[%d].volumeMounts[%d].mountPath is required" $i $j) -}}
{{- end -}}
{{- if not (or (has $m.name $names) (has $m.name $managed)) -}}
{{- if has $m.name $reserved -}}
{{- fail (printf "global.deployment.extraInitContainers[%d].volumeMounts[%d].name %q refers to a chart-managed volume that is not enabled (set %s, or mount an extraVolumes entry instead)" $i $j $m.name (get $needs $m.name)) -}}
{{- end -}}
{{- fail (printf "global.deployment.extraInitContainers[%d].volumeMounts[%d].name %q does not match any global.deployment.extraVolumes entry or chart-managed volume" $i $j $m.name) -}}
{{- end -}}
{{- end -}}
{{- end -}}
{{- end -}}

{{/*
Backwards-compatible entry point for the Deployment/Rollout pod template.
Takes the plain root context.
*/}}
{{- define "charts-common.validateExtraVolumes" -}}
{{- include "charts-common.validatePodExtras" (dict "ctx" . "statefulset" false) -}}
{{- end -}}
