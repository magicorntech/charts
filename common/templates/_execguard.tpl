{{/*
Exec guard: deny `kubectl exec`, `kubectl attach` and `kubectl debug`
(ephemeral containers) into the release's own workload pods, for every user
(cluster admins included: admission policies are not bypassed by RBAC).
Opt-in (global.execGuard.enabled, default false), so every existing values
file renders byte-for-byte as before. Takes the plain root context, shared by
both umbrellas.

Uses the built-in ValidatingAdmissionPolicy (admissionregistration.k8s.io/v1,
Kubernetes >= 1.30); nothing to install in the cluster. Both objects are
CLUSTER-scoped, so the identity deploying the release needs create/update/
delete on validatingadmissionpolicies and validatingadmissionpolicybindings.

Scoping: a CONNECT request (exec/attach) carries the pod NAME, not its labels,
so the policy matches pod names instead of selector labels:
  Deployment / Argo Rollout pods: <name>-<pod-template-hash>-<5 chars>
  StatefulSet pods:               <name>-<ordinal>
  Prehook pods:                   <name>-migrations|prehooks-<5 chars>
                                  (already matched by the Deployment pattern)
  CronJob pods:                   <name>-<cron>-<scheduled minute>-<5 chars>
  Posthook pods:                  <name>-<posthook>-<5 chars>
and the binding is limited to the release namespace. Every enabled cronjob and
posthook adds one validation of its own (validations are ANDed). Anchored
patterns keep a sibling release such as <name>-job out of scope.

Kubernetes cuts a pod's generated name to 58 chars before adding the 5 random
ones. A CronJob name is at most 52 chars, so its prefix always survives and
only the minute and its dash can be cut (hence `[0-9]+-?`); a posthook prefix
can be cut itself, hence the trunc 58. A Job started by hand under another
name (`kubectl create job --from=...`) cannot be recognised and stays reachable.

exemptUsers: exact usernames that may still exec (for example a CI service
account `system:serviceaccount:<ns>:<sa>`). actions: validationActions of the
binding; [Deny] blocks, [Warn] / [Audit] only report (useful for a dry run).
*/}}
{{- define "charts-common.execGuard" -}}
{{- $g := .Values.global.execGuard -}}
{{- if and $g $g.enabled -}}
{{- $name := include "charts-common.name" . -}}
{{- if not (regexMatch "^[a-z0-9]([-a-z0-9.]*[a-z0-9])?$" $name) -}}
{{- fail (printf "global.execGuard: release name %q is not a valid DNS name" $name) -}}
{{- end -}}
{{- $ns := .Release.Namespace -}}
{{- $objName := printf "exec-guard.%s.%s" $ns $name -}}
{{- $actions := $g.actions | default (list "Deny") -}}
{{- if not (kindIs "slice" $actions) -}}
{{- fail "global.execGuard.actions must be a list (Deny, Warn, Audit)" -}}
{{- end -}}
{{- range $actions -}}
{{- if not (has . (list "Deny" "Warn" "Audit")) -}}
{{- fail (printf "global.execGuard.actions: %q is not one of Deny, Warn, Audit" .) -}}
{{- end -}}
{{- end -}}
{{- $users := $g.exemptUsers | default list -}}
{{- if not (kindIs "slice" $users) -}}
{{- fail "global.execGuard.exemptUsers must be a list of usernames" -}}
{{- end -}}
{{- $patterns := list (printf "^%s-([a-z0-9]{1,10}-[a-z0-9]{5}|[0-9]+)$" (replace "." "[.]" $name)) -}}
{{- range $job := .Values.global.cronjobs -}}
{{- if $job.enabled -}}
{{- $patterns = append $patterns (printf "^%s[0-9]+-?[a-z0-9]{5}$" (include "charts-common.execGuardPrefix" (dict "name" $name "job" $job.name))) -}}
{{- end -}}
{{- end -}}
{{- range $job := .Values.global.posthooks -}}
{{- if $job.enabled -}}
{{- $patterns = append $patterns (printf "^%s[a-z0-9]{5}$" (include "charts-common.execGuardPrefix" (dict "name" $name "job" $job.name))) -}}
{{- end -}}
{{- end -}}
apiVersion: admissionregistration.k8s.io/v1
kind: ValidatingAdmissionPolicy
metadata:
  name: {{ $objName }}
  labels:
    {{- include "charts-common.labels" . | nindent 4 }}
spec:
  failurePolicy: Fail
  matchConstraints:
    resourceRules:
      - apiGroups: [""]
        apiVersions: ["v1"]
        operations: ["CONNECT"]
        resources: ["pods/exec", "pods/attach"]
      - apiGroups: [""]
        apiVersions: ["v1"]
        operations: ["UPDATE"]
        resources: ["pods/ephemeralcontainers"]
  {{- if $users }}
  matchConditions:
    - name: not-exempt-user
      expression: {{ printf "!(request.userInfo.username in %s)" (toJson $users) | quote }}
  {{- end }}
  validations:
    {{- range $patterns }}
    - expression: {{ printf "!request.name.matches('%s')" . | quote }}
      message: {{ printf "exec/attach/debug into %s pods is disabled (global.execGuard)" $name | quote }}
    {{- end }}
---
apiVersion: admissionregistration.k8s.io/v1
kind: ValidatingAdmissionPolicyBinding
metadata:
  name: {{ $objName }}
  labels:
    {{- include "charts-common.labels" . | nindent 4 }}
spec:
  policyName: {{ $objName }}
  validationActions:
    {{- toYaml $actions | nindent 4 }}
  matchResources:
    namespaceSelector:
      matchLabels:
        kubernetes.io/metadata.name: {{ $ns | quote }}
{{- end -}}
{{- end -}}

{{/*
Escaped pod-name prefix of a job's pods. The name ends up inside a CEL string
literal, so anything but a DNS name is rejected here.
Call with (dict "name" <release name> "job" <job name>).
*/}}
{{- define "charts-common.execGuardPrefix" -}}
{{- $full := printf "%s-%s" .name .job -}}
{{- if not (regexMatch "^[a-z0-9]([-a-z0-9.]*[a-z0-9])?$" $full) -}}
{{- fail (printf "global.execGuard: job name %q is not a valid DNS name" $full) -}}
{{- end -}}
{{- printf "%s-" $full | trunc 58 | replace "." "[.]" -}}
{{- end -}}
