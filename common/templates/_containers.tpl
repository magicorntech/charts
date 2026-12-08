{{/*
Container rendering shared by the Deployment/Rollout pod template and the
StatefulSet (2.8.0).

global.deployment.containers (opt-in, [] by default) moves the image part of
global.deployment into a list, one entry per app container:

  - containers[0] is the PRIMARY container. It replaces global.deployment.image
    (same shape: image.uri / pullPolicy / command / args; an empty
    containers[0].image.uri falls back to global.deployment.image.uri, so a
    CI `--set global.deployment.image.uri=...` keeps working -- `--set` on a
    list index would replace the whole list) and is the container
    the chart wires: service ports, chart-managed volume mounts
    (app-config, storage, gcpsecrets) + extraVolumeMounts, env + k8sSecrets,
    probes, resources, lifecycle and securityContext all still come from
    global.deployment.* / global.security.*, exactly as before, because the
    load-balancer health checks are derived from global.deployment.liveness.
  - containers[1..] are additional containers in the same pod. Each sets its own
    env / resources / readiness / liveness / startup / lifecycle /
    securityContext (securityContext falls back to global.security.securityContext).

Any other core/v1 Container field on an entry (workingDir, envFrom, ports on a
non-primary container, ...) is passed through verbatim. With containers empty
the chart renders the single legacy container from global.deployment.image,
byte-for-byte as before.

charts-common.containers takes a dict: "ctx" (root context), "statefulset" (bool).
Output starts at column 0 with "- name:"; callers nindent it.
*/}}
{{- define "charts-common.containers" -}}
{{- $ctx := .ctx -}}
{{- $list := default (list) $ctx.Values.global.deployment.containers -}}
{{- if not $list -}}
{{- include "charts-common.containerItem" (dict "ctx" $ctx "c" (dict "image" $ctx.Values.global.deployment.image) "primary" true "statefulset" .statefulset) -}}
{{- else -}}
{{- range $i, $c := $list -}}
{{- if $i }}
{{ end -}}
{{- include "charts-common.containerItem" (dict "ctx" $ctx "c" $c "primary" (eq $i 0) "statefulset" $.statefulset) -}}
{{- end -}}
{{- end -}}
{{- end -}}

{{- define "charts-common.containerItem" -}}
{{- $ctx := .ctx -}}
{{- $c := .c -}}
{{- $d := $ctx.Values.global.deployment -}}
{{- $img := default (dict) $c.image -}}
{{- $uri := $img.uri -}}
{{- if and .primary (not $uri) $d.image -}}{{- $uri = $d.image.uri -}}{{- end -}}
{{- $pp := $img.pullPolicy -}}
{{- if and (not $pp) $d.image -}}{{- $pp = $d.image.pullPolicy -}}{{- end -}}
{{- $passthrough := omit $c "name" "image" "volumeMounts" "env" "resources" "readiness" "liveness" "startup" "lifecycle" "securityContext" -}}
{{- if .primary -}}
- name: {{ default (include "charts-common.name" $ctx) $c.name }}
  image: "{{ $uri }}"
  imagePullPolicy: {{ $pp | quote }}
  {{- if $img.command }}
  command: {{- toYaml $img.command | nindent 4 }}
  {{- end }}
  {{- if $img.args }}
  args: {{- toYaml $img.args | nindent 4 }}
  {{- end }}
  {{- if $ctx.Values.global.service.enabled }}
  ports:
    {{- range $key, $val := $ctx.Values.global.service.ports }}
    - name: {{ $key }}
      containerPort: {{ $val.inner }}
      protocol: TCP
    {{- end }}
  {{- end }}
  {{- if .statefulset }}
  volumeMounts:
    # StatefulSet specific: volumeMounts for persistent storage
    # Each pod will get its own PVC based on volumeClaimTemplates
    - name: storage
      mountPath: {{ $ctx.Values.global.pvc.mountPath | quote }}
      subPath: {{ $ctx.Values.global.pvc.subPath | quote }}
      readOnly: false
    {{- with include "charts-common.volumeMounts.appConfig" $ctx -}}
    {{ . | nindent 4 }}
    {{- end }}
    {{- with include "charts-common.volumeMounts.gcpSecrets" $ctx -}}
    {{ . | nindent 4 }}
    {{- end }}
    {{- with $d.extraVolumeMounts }}
    {{- toYaml . | nindent 4 }}
    {{- end }}
    {{- with $c.volumeMounts }}
    {{- toYaml . | nindent 4 }}
    {{- end }}
  {{- else if or $ctx.Values.global.configMap.enabled $ctx.Values.global.pvc.enabled (include "charts-common.gcpSecretsEnabled" $ctx) $d.extraVolumeMounts $c.volumeMounts }}
  volumeMounts:
    {{- with include "charts-common.volumeMounts.appConfig" $ctx -}}
    {{ . | nindent 4 }}
    {{- end }}
    {{- if $ctx.Values.global.pvc.enabled }}
    - name: storage
      mountPath: {{ $ctx.Values.global.pvc.mountPath | quote }}
      subPath: {{ $ctx.Values.global.pvc.subPath | quote }}
      readOnly: false
    {{- end }}
    {{- with include "charts-common.volumeMounts.gcpSecrets" $ctx -}}
    {{ . | nindent 4 }}
    {{- end }}
    {{- with $d.extraVolumeMounts }}
    {{- toYaml . | nindent 4 }}
    {{- end }}
    {{- with $c.volumeMounts }}
    {{- toYaml . | nindent 4 }}
    {{- end }}
  {{- end }}
  {{- if $d.readiness }}
  readinessProbe:
    {{- toYaml $d.readiness | nindent 4 }}
  {{- end }}
  {{- if $d.liveness }}
  livenessProbe:
    {{- toYaml $d.liveness | nindent 4 }}
  {{- end }}
  {{- if $d.startup }}
  startupProbe:
    {{- toYaml $d.startup | nindent 4 }}
  {{- end }}
  env:
    {{- toYaml $d.env | nindent 4 }}
    {{- with include "charts-common.env.k8sSecrets" $ctx -}}
    {{ . | nindent 4 }}
    {{- end }}
  resources:
    {{- toYaml $d.resources | nindent 4 }}
  {{- if $d.lifecycle }}
  lifecycle:
    {{- toYaml $d.lifecycle | nindent 4 }}
  {{- end }}
  securityContext:
    {{- toYaml $ctx.Values.global.security.securityContext | nindent 4 }}
  terminationMessagePath: /dev/termination-log
  terminationMessagePolicy: File
  {{- with $passthrough }}
  {{- toYaml . | nindent 2 }}
  {{- end }}
{{- else -}}
- name: {{ $c.name }}
  image: "{{ $uri }}"
  imagePullPolicy: {{ $pp | quote }}
  {{- if $img.command }}
  command: {{- toYaml $img.command | nindent 4 }}
  {{- end }}
  {{- if $img.args }}
  args: {{- toYaml $img.args | nindent 4 }}
  {{- end }}
  {{- with $c.volumeMounts }}
  volumeMounts:
    {{- toYaml . | nindent 4 }}
  {{- end }}
  {{- with $c.readiness }}
  readinessProbe:
    {{- toYaml . | nindent 4 }}
  {{- end }}
  {{- with $c.liveness }}
  livenessProbe:
    {{- toYaml . | nindent 4 }}
  {{- end }}
  {{- with $c.startup }}
  startupProbe:
    {{- toYaml . | nindent 4 }}
  {{- end }}
  {{- with $c.env }}
  env:
    {{- toYaml . | nindent 4 }}
  {{- end }}
  {{- with $c.resources }}
  resources:
    {{- toYaml . | nindent 4 }}
  {{- end }}
  {{- with $c.lifecycle }}
  lifecycle:
    {{- toYaml . | nindent 4 }}
  {{- end }}
  securityContext:
    {{- toYaml (default $ctx.Values.global.security.securityContext $c.securityContext) | nindent 4 }}
  terminationMessagePath: /dev/termination-log
  terminationMessagePolicy: File
  {{- with $passthrough }}
  {{- toYaml . | nindent 2 }}
  {{- end }}
{{- end -}}
{{- end -}}

{{/*
The primary container's image, for the hook/cronjob pods that run "the app
image": global.deployment.image, or containers[0].image when containers is
set (its pullPolicy falling back to global.deployment.image.pullPolicy). Takes
a dict: "ctx" (root context) and "out" (a dict this define fills with "uri"
and "pullPolicy" -- values kept as-is, nil included, so the legacy render is
byte-identical).
*/}}
{{- define "charts-common.primaryImage" -}}
{{- $d := .ctx.Values.global.deployment -}}
{{- $img := default (dict) $d.image -}}
{{- $_ := set .out "uri" $img.uri -}}
{{- $_ := set .out "pullPolicy" $img.pullPolicy -}}
{{- with $d.containers -}}
{{- $c := default (dict) (index . 0).image -}}
{{- if $c.uri -}}{{- $_ := set $.out "uri" $c.uri -}}{{- end -}}
{{- if $c.pullPolicy -}}{{- $_ := set $.out "pullPolicy" $c.pullPolicy -}}{{- end -}}
{{- end -}}
{{- end -}}
