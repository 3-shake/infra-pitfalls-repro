# 05 ACM の検証用レコードの重複

## Problem

- 起きたこと
  - オンボーディング研修で、証明書をワイルドカードのものに差し替えるとき、`plan` に検証用レコードの作成が 1 件出ました。同じ名前のレコードは、前の証明書のために手で作ったものがすでにゾーンにありました
  - 研修では `apply` は失敗しませんでした。使っていた ACM のモジュールが既定でレコードの上書きを許すためです。レコードは Terraform の管理下に入り、TTL が 300 から 60 に変わりました
  - モジュールを使わずに `aws_route53_record` を書くと、同じ状況で `apply` が失敗します。このケースではその失敗を起こします
- 原因
  - ACM はワイルドカード（`*.example.com`）の検証用 CNAME に、頂点（`example.com`）と同じものを出します
  - すでにあるレコードは Terraform の管理の外にあるので、Terraform は同じ名前のレコードを新しく作ろうとします
  - `aws_route53_record` は、レコードを新しく作るとき、既定では `CREATE` で送ります。同じ名前と型のレコードがあると失敗します
- このケースの構成
  - ホストゾーンと、頂点の証明書の検証用レコード（TTL 300）を AWS CLI で作り、研修と同じ状態にします
  - Terraform はワイルドカードの証明書とその検証用レコード（TTL 60）を作ります

```console
Error: creating Route53 Record: operation error Route 53: ChangeResourceRecordSets, https response error StatusCode: 400, RequestID: 8babbd5f-8040-48d8-92ac-486a3e224de4, InvalidChangeBatch: Tried to create resource record set [name='_6c512e66e2393b614476437dfa377a21.example.test.', type='CNAME'] but it already exists.
```

- Floci で起こしたときの違い
  - Floci は、検証用のレコードがゾーンに無くても、証明書をすぐ `ISSUED` にします。そのため `aws_acm_certificate_validation` は待たずに終わります

## Solution

- 上書きを許します
  - `fixed/` は、`aws_route53_record` に `allow_overwrite = true` を足した構成です。Terraform は `UPSERT` で送り、すでにあるレコードを自分の管理下に置きます
  - 研修で使ったモジュールの既定と同じ動きになります
- 確かめます
  - `apply` は通り、次の `plan` は `No changes` になります。レコードの TTL は 300 から 60 に変わります
- 上書きを許したくないとき
  - provider のドキュメントは `allow_overwrite` をほとんどの環境では勧めないと書いています
  - 同じドキュメントに、すでにあるレコードを `import` ブロックで取り込む書き方が載っています

## How to Try

```bash
make verify CASE=05-acm-validation-record
```

## References

- AWS
  - [AWS Certificate Manager User Guide: DNS validation（ワイルドカードと頂点の CNAME が同じになる記述）](https://docs.aws.amazon.com/acm/latest/userguide/dns-validation.html)
  - [Amazon Route 53 API Reference: ChangeResourceRecordSets（`CREATE` と `UPSERT`）](https://docs.aws.amazon.com/Route53/latest/APIReference/API_ChangeResourceRecordSets.html)
- AWS provider
  - [aws_route53_record のドキュメント（`allow_overwrite`）](https://github.com/hashicorp/terraform-provider-aws/blob/v6.64.0/website/docs/r/route53_record.html.markdown?plain=1#L181)
  - [aws_route53_record のドキュメント（`import` ブロック）](https://github.com/hashicorp/terraform-provider-aws/blob/v6.64.0/website/docs/r/route53_record.html.markdown?plain=1#L249-L266)
  - [`CREATE` と `UPSERT` を選ぶ処理（`record.go`）](https://github.com/hashicorp/terraform-provider-aws/blob/v6.64.0/internal/service/route53/record.go#L369-L377)
- モジュール
  - [terraform-aws-modules/acm: `validation_allow_overwrite_records` の既定（`variables.tf`）](https://github.com/terraform-aws-modules/terraform-aws-acm/blob/v6.3.1/variables.tf#L19-L23)
  - [terraform-aws-modules/acm: `dns_ttl` の既定（`variables.tf`）](https://github.com/terraform-aws-modules/terraform-aws-acm/blob/v6.3.1/variables.tf#L108-L112)
