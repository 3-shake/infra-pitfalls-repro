# 04 Helm 4 で Deployment を Recreate に変えられない

## Problem

- 起きたこと
  - オンボーディング研修で、Helm で入れた Deployment の strategy を `Recreate` に変えて `helm upgrade` すると失敗した
- 原因
  - Helm 4 は `install` で Server-Side Apply（SSA）を既定で使い、そのリリースの `upgrade` も SSA で送る
  - strategy を書かずに入れると、API サーバーが `type: RollingUpdate` と `rollingUpdate` の既定値を埋める。この `rollingUpdate` を持つ field manager はいない
  - SSA はどの field manager も持たないフィールドを消さない。`type: Recreate` だけを送ると `rollingUpdate` が残り、API サーバーの検証で拒否される
  - Helm 3 は three-way strategic merge patch で更新する。Deployment の strategy には `retainKeys` が付いていて、`rollingUpdate` を消す指示が patch に入るので通る
- このケースの構成
  - 研修で使った chart ではなく、Deployment が 1 つだけの chart（`chart/`）で同じ状態を作る
  - 比べるため、Helm 3.22.1 でも同じ手順を流す

console log:

```console
Error: UPGRADE FAILED: server-side apply failed for object strategy/demo apps/v1, Kind=Deployment: Deployment.apps "demo" is invalid: spec.strategy.rollingUpdate: Forbidden: may not be specified when strategy `type` is 'Recreate'
```

## Solution

- `type` の変更と `rollingUpdate` の削除を 1 回の patch にまとめる
  - `kubectl patch` に `fixed/strategy-patch.json` を渡す。strategy は Pod テンプレートの外なので、Pod は作り直されない
  - そのあとの Helm 4 の `helm upgrade` は通る
- 別の方法
  - `helm upgrade --server-side=false` でも、Helm 3 と同じ three-way strategic merge patch で送るので通る
  - 最初から `Recreate` で入れた Deployment には `rollingUpdate` の既定値が付かないので、この手当ては要らない

`fixed/strategy-patch.json`:

```json
[
  {"op": "replace", "path": "/spec/strategy/type", "value": "Recreate"},
  {"op": "remove", "path": "/spec/strategy/rollingUpdate"}
]
```

command:

```bash
mise exec -- kubectl patch deployment demo -n strategy --type=json \
  --patch-file cases/04-helm4-ssa-strategy/fixed/strategy-patch.json
mise exec -- helm upgrade demo cases/04-helm4-ssa-strategy/chart -n strategy \
  -f cases/04-helm4-ssa-strategy/fixed/values.yaml
```

## How to Try

command:

```bash
make verify CASE=04-helm4-ssa-strategy
```

## References

- Helm
  - [HIP-0023: Utilize Server-Side Apply for Helm 4（`--server-side` の既定値）](https://github.com/helm/community/blob/e0681c7e7cb4715b0b05a7e98e6594ddef26e7ac/hips/hip-0023.md?plain=1#L54-L58)
  - [`install` の `--server-side` の既定値（v4.2.4）](https://github.com/helm/helm/blob/v4.2.4/pkg/cmd/install.go#L192)
  - [`upgrade` の `--server-side` の既定値（v4.2.4）](https://github.com/helm/helm/blob/v4.2.4/pkg/cmd/upgrade.go#L282)
- Kubernetes
  - [Server-Side Apply](https://kubernetes.io/docs/reference/using-api/server-side-apply/)
  - [Deployments（Strategy）](https://kubernetes.io/docs/concepts/workloads/controllers/deployment/)
  - [`rollingUpdate` の既定値を入れる処理（`defaults.go`）](https://github.com/kubernetes/kubernetes/blob/v1.36.7/pkg/apis/apps/v1/defaults.go#L44-L52)
  - [`Recreate` のときに `rollingUpdate` を拒否する検証（`validation.go`）](https://github.com/kubernetes/kubernetes/blob/v1.36.7/pkg/apis/apps/validation/validation.go#L611-L614)
  - [strategy に付いた `retainKeys`（`apps/v1/types.go`）](https://github.com/kubernetes/kubernetes/blob/v1.36.7/staging/src/k8s.io/api/apps/v1/types.go#L396-L397)
  - [kubernetes/kubernetes#70436](https://github.com/kubernetes/kubernetes/pull/70436)
  - [Update API Objects in Place Using kubectl patch](https://kubernetes.io/docs/tasks/manage-kubernetes-objects/update-api-object-kubectl-patch/)
