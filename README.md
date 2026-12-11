# infra-pitfalls-repro

インフラの構築や運用で実際に起きた問題を、手元で再現して直すためのサンプル集です。AWS 側の問題も Kubernetes 側の問題も、手元で動く AWS のエミュレーター [Floci](https://github.com/floci-io/floci) の上で再現します。

## Features

- 1 つの問題を 1 つのケースにまとめています
  - `broken/` に問題が起きる構成、`fixed/` に解決した構成があります
- `make verify` でケースを確かめられます
  - `broken/` で決まったエラーや状態になること、`fixed/` で直ることを確認します
- 実物の AWS や手元のほかのクラスターには接続しません
  - AWS CLI、Terraform、kubectl、Helm の接続先を Floci とそのクラスターに固定しています
  - リポジトリに出てくるアクセスキーとアカウント ID はすべてダミーで、実物の AWS では使えません

## Requirements

- Docker
  - Floci が Docker のソケットを使い、EKS のクラスターごとに k3s のコンテナを起動します
- [mise](https://mise.jdx.dev/)
  - Terraform、AWS CLI、kubectl、Helm などのバージョンをそろえ、環境変数を設定します
- make、bash、curl

## Quick Start

```bash
git clone https://github.com/3-shake/infra-pitfalls-repro.git
cd infra-pitfalls-repro
mise trust
mise install

make up
make verify CASE=01-interrupted-apply
make down
```

## Cases

どこで起きた問題かは各ケースの README で説明しています。

- [01-interrupted-apply](cases/01-interrupted-apply/)
  - `apply` を途中で強制終了するとロックが残り、作ったリソースが state に残りません
- [02-pod-identity-duplicate](cases/02-pod-identity-duplicate/)
  - 同じ ServiceAccount に、別のロールを指す Pod Identity の関連付けを作れません
- [03-gp2-not-default](cases/03-gp2-not-default/)
  - 既定の StorageClass が無く、WordPress の PVC が `Pending` のまま進みません
- [04-helm4-ssa-strategy](cases/04-helm4-ssa-strategy/)
  - Helm 4 で、Deployment の strategy を `Recreate` に変える `upgrade` が拒否されます
- [05-acm-validation-record](cases/05-acm-validation-record/)
  - ACM の検証用レコードを、同じ名前のレコードがすでにあるゾーンに作れません

## Usage

```bash
make up                       # Floci と EKS のクラスターを起動する
make list                     # ケースの名前を並べる
make verify CASE=<CASE_NAME>  # 1 つのケースを確かめる
make verify-all               # 起動し直して全ケースを確かめる
make reset                    # 止めてから起動し直す
make down                     # 両方を止める
```

- `make verify`
  - 出力は `.logs/<CASE_NAME>/` に残ります。手順はケースごとの `verify.sh` にあります
- 手で試すとき
  - コマンドの前に `mise exec --` を付けると、Floci とそのクラスターに向ける環境変数が入ります。例は `mise exec -- kubectl get nodes` です

## How It Works

- ケース
  - `broken/` と `fixed/` は、Terraform のケースでは同じ state を、Kubernetes のケースでは同じクラスターを使います。`broken/` で問題を起こしたあと、`fixed/` に切り替えて直します
  - Terraform のケースでは、`apply` が通り、次の `plan` が `No changes` になるところまで確認します
- クラスター
  - Floci が EKS の API を受けて、k3s のコンテナとして起動します

`make up` の処理、接続先を固定する設定、Floci の細かい動作は [docs/floci.md](docs/floci.md) で説明しています。

## Limitations

- 実物の AWS と同じ動作とは限りません
  - 各ケースの結果は Floci で得たものです。実物の AWS や、問題が実際に起きたときとの違いは、ケースの README に記載しています
- Floci に Docker のソケットを渡します
  - Floci は Docker の上で特権コンテナ（k3s）を起動できます。信頼できない環境では動かさないでください
- k3s の API サーバーのポートはすべてのアドレスで開きます
  - 認証の無い要求は `401` で拒否されることを確認しています
- ほかの Floci と同時に動かさないでください
  - Floci が起動するコンテナとボリュームの名前は固定で、`make down` はそれらを名前で削除します
- Docker のディスクの空きを 10% 以上に保ってください
  - 10% を切ると k3s のノードに `disk-pressure` の taint が付き、03 の Pod が配置されなくなります

## Tested Environment

次の環境で動作を確認しています。

- バージョン
  - Floci 2.6.0（EKS 1.36, k3s v1.36.0+k3s1）
  - Terraform 1.15.8
  - AWS provider 6.64.0
  - AWS CLI 2.43.3
  - kubectl 1.36.3
  - Helm 4.2.4（04 では比較のために Helm 3.22.1 も使います）
- マシン
  - macOS (Apple Silicon)
  - Docker is Colima

## Project Status

3-shake の Sreake 事業部がベストエフォートで管理しています。

- Floci とツールのバージョンは動作を確認した時点のものに固定しています
- 更新をやめるときは、リポジトリを archive にします

## Contributing

Issue と Pull Request は受け付けています。ただし、返信と対応はお約束できません。

- 変更を送る前の確認は [CONTRIBUTING.md](CONTRIBUTING.md) にあります
- 脆弱性の報告の手順は [SECURITY.md](SECURITY.md) にあります

## License

[MIT License](LICENSE)
