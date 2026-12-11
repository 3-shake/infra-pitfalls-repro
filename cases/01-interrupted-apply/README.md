# 01 `apply` の中断と state の復旧

## Problem

- 起きたこと
  - オンボーディング研修で、28 分を超える `apply` が終わる前に落ちました
  - 次の `plan` はロックを取れずに止まりました
  - ロックを外して `apply` し直すと、すでにあるリソースを作ろうとして失敗しました
- 原因
  - S3 backend の `use_lockfile` は S3 に `.tflock` を置いてロックします。強制終了されると、ロックを外す処理が走りません
  - Terraform は `apply` の途中の state を 20 秒以上の間隔で backend に保存します。保存の前に止まると、AWS に作られたリソースが state に残りません
  - Terraform は state に無いリソースを次の `apply` でもう一度作ろうとします。WAF の IP セットは同じ名前で作れないので断られます
- このケースの構成
  - WAF の IP セットと、30 秒眠るだけの `terraform_data` を同時に作ります。`terraform_data` は研修の長い `apply` の代わりです
  - IP セットができた時点で、`apply` を `kill -9` で止めます

```console
Error: Error acquiring the state lock

Error: creating WAFv2 IPSet (pitfalls-allowlist): operation error WAFV2: CreateIPSet, https response error StatusCode: 400, RequestID: ..., WAFDuplicateItemException:
```

- Floci で起こしたときの違い
  - Terraform のエラーでは `WAFDuplicateItemException` の後ろのメッセージが空になります。AWS CLI で同じ要求を送ると `Duplicate IPSet name: pitfalls-allowlist` が返ります

## Solution

- ロックを外します
  - ほかに `apply` が動いていないことを確かめてから、ロックの ID を指定して `terraform force-unlock` を打ちます
  - ID は `plan` のエラーにも、S3 の `.tflock` の中身にも出ています
- state から漏れたリソースを取り込みます
  - `fixed/` は、`broken/` に `import.tf` を足した構成です。`import` ブロックで IP セットを state に取り込みます
  - IP セットの ID は実行のたびに変わるので、変数 `ip_set_id` で渡します
- 確かめます
  - `apply` は `1 imported, 0 added, 0 changed` で終わり、次の `plan` は `No changes` になります

```bash
cd cases/01-interrupted-apply
mise exec -- terraform -chdir=broken force-unlock -force <LOCK_ID>
ID=$(mise exec -- aws wafv2 list-ip-sets --scope REGIONAL \
  --query "IPSets[?Name=='pitfalls-allowlist'].Id" --output text)
mise exec -- terraform -chdir=fixed apply -var "ip_set_id=$ID"
```

## How to Try

```bash
make verify CASE=01-interrupted-apply
```

## References

- Terraform
  - [Backend Type: s3（`use_lockfile`）](https://developer.hashicorp.com/terraform/language/backend/s3)
  - [Command: force-unlock](https://developer.hashicorp.com/terraform/cli/commands/force-unlock)
  - [Import existing resources（`import` ブロック）](https://developer.hashicorp.com/terraform/language/import)
  - [途中の state の保存間隔の既定値は 20 秒（`internal/command/meta.go`）](https://github.com/hashicorp/terraform/blob/v1.15.8/internal/command/meta.go#L734-L753)
  - [途中の state を保存する処理（`internal/backend/local/hook_state.go`）](https://github.com/hashicorp/terraform/blob/v1.15.8/internal/backend/local/hook_state.go#L42-L72)
- AWS
  - [AWS WAF API Reference: CreateIPSet（`WAFDuplicateItemException`）](https://docs.aws.amazon.com/waf/latest/APIReference/API_CreateIPSet.html)
- AWS provider
  - [aws_wafv2_ip_set（import の ID の形）](https://registry.terraform.io/providers/hashicorp/aws/6.64.0/docs/resources/wafv2_ip_set)
