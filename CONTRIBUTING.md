# Contributing

Issue と Pull Request は受け付けています。ただし、返信と対応はお約束できません。

脆弱性は Issue に書かず、[SECURITY.md](SECURITY.md) の手順で知らせてください。

## Before You Commit

コミットの前に、機密情報が入っていないことを確認してください。

```bash
make check-secrets  # 全コミットと未コミットの変更を gitleaks で調べる
make hooks          # コミットのたびに、ステージした変更を自動で調べる
```

調べる内容は [.gitleaks.toml](.gitleaks.toml) にあります。キーやトークンに加えて、AWS のアカウント ID らしい 12 桁の数字、メールアドレス、ホームディレクトリのパス、state や kubeconfig のファイルを検出します。

gitleaks で検出できない情報にも注意してください。業務で得た非公開の情報（顧客や案件が分かる名前、社内のホスト名など）と個人名は入れないでください。

## Before You Open a Pull Request

変更したケースが通ることを確かめてください。

```bash
make up
make verify CASE=<CASE_NAME>
make down
```

## Adding a Case

ケースは `cases/` の下に、番号と名前のディレクトリで置きます。既存のケースと同じ構成にしてください。

- `README.md`
  - 問題、解決方法、試し方、参考資料を書きます
- `broken/`
  - 問題が起きる構成を置きます
- `fixed/`
  - 解決した構成を置きます
- `verify.sh`
  - `broken/` で決まったエラーや状態になることと、`fixed/` で直ることを確かめます

参考資料には公開されている一次情報を挙げてください。
